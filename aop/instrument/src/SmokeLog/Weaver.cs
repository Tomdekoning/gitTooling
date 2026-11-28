using System.Text.Json;
using System.Text.Json.Nodes;
using Mono.Cecil;
using Mono.Cecil.Cil;
using Mono.Cecil.Rocks;

namespace SmokeTool;

/// <summary>
/// Weeft een assembly: per methode/constructor één static bool, en bij de eerste aanroep
///     if (!__SmokeFlags.fN) __SmokeFlags.fN = SmokeHits.Hit("Namespace.Type.Methode(Int32)");
/// Taal-onafhankelijk: werkt op wat de C#-, VB.NET- of F#-compiler heeft gemaakt.
/// </summary>
internal sealed class Weaver : IDisposable
{
    public const string RuntimeName = "SmokeLog.Runtime";

    private readonly ModuleDefinition runtime;
    private readonly MethodDefinition hitDef;
    private readonly MethodDefinition inventoryCtorDef;

    public Weaver(string runtimePath)
    {
        runtime = ModuleDefinition.ReadModule(runtimePath);
        hitDef = runtime.GetType("SmokeLog.SmokeHits").Methods.Single(m => m.Name == "Hit");
        inventoryCtorDef = runtime.GetType("SmokeLog.SmokeInventoryAttribute").Methods.Single(m => m.IsConstructor);
    }

    public static string RuntimeNextToTool => Path.Combine(AppContext.BaseDirectory, RuntimeName + ".dll");

    public Version RuntimeVersion => runtime.Assembly.Name.Version;

    public void Dispose() => runtime.Dispose();

    /// <summary>Geeft het aantal geweven members terug (0 = niets gedaan) en een korte melding.</summary>
    public int Weave(string file, IEnumerable<string> searchDirectories, string? keyFile, out string message)
    {
        byte[]? key = null;
        if (!string.IsNullOrEmpty(keyFile))
        {
            if (keyFile.EndsWith(".snk", StringComparison.OrdinalIgnoreCase) && File.Exists(keyFile))
            {
                key = File.ReadAllBytes(keyFile);
            }
            else
            {
                Console.WriteLine($"SmokeLog : warning SMOKE002: {Path.GetFileName(file)}: sleutel '{keyFile}' is geen .snk; " +
                                  "de strong-name-handtekening wordt ongeldig (zie README).");
            }
        }

        var tempDir = Path.Combine(Path.GetTempPath(), "smokelog-" + Guid.NewGuid().ToString("N"));
        var tempFile = Path.Combine(tempDir, Path.GetFileName(file));
        int count;

        using (var resolver = new DefaultAssemblyResolver())
        {
            foreach (var dir in searchDirectories.Append(Path.GetDirectoryName(Path.GetFullPath(file))!)
                         .Where(Directory.Exists)
                         .Distinct(StringComparer.OrdinalIgnoreCase))
            {
                resolver.AddSearchDirectory(dir);
            }

            ModuleDefinition module;
            try
            {
                module = ModuleDefinition.ReadModule(file, new ReaderParameters
                {
                    InMemory = true,
                    AssemblyResolver = resolver,
                    ReadSymbols = File.Exists(Path.ChangeExtension(file, ".pdb")),
                    ThrowIfSymbolsAreNotMatching = false,
                });
            }
            catch (BadImageFormatException)
            {
                message = "overgeslagen (geen .NET-assembly)";
                return 0;
            }

            using (module)
            {
                if ((module.Attributes & ModuleAttributes.ILOnly) == 0)
                {
                    message = "overgeslagen (mixed-mode C++/CLI)";
                    return 0;
                }

                if (module.GetType("__SmokeFlags") != null)
                {
                    message = "al geïnstrumenteerd";
                    return 0;
                }

                count = Instrument(module);
                if (count == 0)
                {
                    message = "geen methodes om te meten";
                    return 0;
                }

                Directory.CreateDirectory(tempDir);
                var parameters = new WriterParameters { WriteSymbols = module.HasSymbols };
                if (key != null)
                {
                    parameters.StrongNameKeyBlob = key;
                }

                module.Write(tempFile, parameters);
            }
        }

        // Pas na het sluiten van de module (en van de pdb) overschrijven, en alleen als het schrijven gelukt is.
        try
        {
            File.Copy(tempFile, file, overwrite: true);
            var tempPdb = Path.ChangeExtension(tempFile, ".pdb");
            if (File.Exists(tempPdb))
            {
                File.Copy(tempPdb, Path.ChangeExtension(file, ".pdb"), overwrite: true);
            }
        }
        finally
        {
            Directory.Delete(tempDir, recursive: true);
        }

        message = $"{count} members";
        return count;
    }

    private int Instrument(ModuleDefinition module)
    {
        var hit = module.ImportReference(hitDef);
        var inventoryCtor = module.ImportReference(inventoryCtorDef);
        var stringType = module.TypeSystem.String;

        // Alle vlaggen in één niet-generiek type: geen gedoe met generics of readonly structs.
        var flags = new TypeDefinition("", "__SmokeFlags",
            TypeAttributes.NotPublic | TypeAttributes.Abstract | TypeAttributes.Sealed | TypeAttributes.BeforeFieldInit,
            module.TypeSystem.Object);

        var count = 0;
        foreach (var type in module.GetTypes().Where(IsCandidateType).ToList())
        {
            var ids = new List<string>();
            foreach (var method in type.Methods.Where(IsCandidateMethod))
            {
                var id = Describe(method);
                var flag = new FieldDefinition($"f{count++}", FieldAttributes.Assembly | FieldAttributes.Static, module.TypeSystem.Boolean);
                flags.Fields.Add(flag);
                Inject(method, flag, id, hit);
                ids.Add(id);
            }

            if (ids.Count > 0)
            {
                // Alle gemeten members van dit type, zodat het rapport ziet wat níet geraakt is.
                var attribute = new CustomAttribute(inventoryCtor);
                attribute.ConstructorArguments.Add(new CustomAttributeArgument(
                    new ArrayType(stringType),
                    ids.Select(id => new CustomAttributeArgument(stringType, id)).ToArray()));
                type.CustomAttributes.Add(attribute);
            }
        }

        if (count > 0)
        {
            module.Types.Add(flags);
        }

        return count;
    }

    private static bool IsCandidateType(TypeDefinition t)
    {
        if (t.IsInterface || t.IsEnum || t.Name == "<Module>" || t.BaseType?.FullName == "System.MulticastDelegate")
        {
            return false;
        }

        for (var current = t; current != null; current = current.DeclaringType)
        {
            if (IsGenerated(current.Name, current))
            {
                return false;
            }
        }

        return true;
    }

    private static bool IsCandidateMethod(MethodDefinition m) =>
        m.HasBody
        && !(m.IsConstructor && m.IsStatic)                                        // static constructors
        && !m.IsGetter && !m.IsSetter && !m.IsAddOn && !m.IsRemoveOn && !m.IsFire // properties en events
        && !IsGenerated(m.Name, m);

    // C#: <Main>$, <Foo>b__0_0 (lambda), <Foo>g__Bar|0_0 (local function), records met [CompilerGenerated].
    // VB: _Lambda$__1-0, _Closure$__1-0, de My-namespace met [GeneratedCode] of [Embedded].
    private static bool IsGenerated(string name, ICustomAttributeProvider p) =>
        name.StartsWith('<') || name.Contains('$')
        || p.CustomAttributes.Any(a => a.AttributeType.FullName is
            "System.Runtime.CompilerServices.CompilerGeneratedAttribute"
            or "System.CodeDom.Compiler.GeneratedCodeAttribute"
            or "Microsoft.CodeAnalysis.EmbeddedAttribute");

    private static string Describe(MethodDefinition m)
    {
        var name = m.HasGenericParameters ? $"{m.Name}`{m.GenericParameters.Count}" : m.Name;
        var parameters = string.Join(", ", m.Parameters.Select(p => p.ParameterType.Name));
        return $"{m.DeclaringType.FullName.Replace('/', '.')}.{name}({parameters})";
    }

    // Vóór de eerste instructie. Sprongen en try-blokken blijven naar de oorspronkelijke eerste
    // instructie wijzen, dus dit draait alleen bij binnenkomst. Kan ook in een constructor (vóór de
    // base-aanroep mag statische code) en in async/iterator-methodes (de stub die de state machine start).
    private static void Inject(MethodDefinition method, FieldDefinition flag, string id, MethodReference hit)
    {
        var body = method.Body;
        body.SimplifyMacros(); // korte sprongen worden lang, zodat ze niet buiten bereik raken
        var il = body.GetILProcessor();
        var first = body.Instructions[0];
        il.InsertBefore(first, il.Create(OpCodes.Ldsfld, flag));
        il.InsertBefore(first, il.Create(OpCodes.Brtrue, first));
        il.InsertBefore(first, il.Create(OpCodes.Ldstr, id));
        il.InsertBefore(first, il.Create(OpCodes.Call, hit));
        il.InsertBefore(first, il.Create(OpCodes.Stsfld, flag));
        body.OptimizeMacros();
    }

    /// <summary>.NET (Core) laadt alleen assemblies uit deps.json. Nodig bij weave-dir, niet bij de build.</summary>
    public static bool AddToDepsJson(string path, Version version)
    {
        var root = JsonNode.Parse(File.ReadAllText(path))!.AsObject();
        var targetName = root["runtimeTarget"]?["name"]?.GetValue<string>();
        if (targetName == null || root["targets"]?[targetName] is not JsonObject target || root["libraries"] is not JsonObject libraries)
        {
            return false;
        }

        if (target.Any(kv => kv.Key.StartsWith(RuntimeName + "/", StringComparison.OrdinalIgnoreCase)))
        {
            return false;
        }

        var key = $"{RuntimeName}/{version.ToString(3)}";
        target[key] = new JsonObject { ["runtime"] = new JsonObject { [RuntimeName + ".dll"] = new JsonObject() } };
        libraries[key] = new JsonObject { ["type"] = "project", ["serviceable"] = false, ["sha512"] = "" };
        File.WriteAllText(path, root.ToJsonString(new JsonSerializerOptions { WriteIndented = true }));
        return true;
    }
}

internal static class WeaveCommands
{
    /// <summary>weave &lt;dll&gt; [--refs bestand] [--key snk]: wordt per project door SmokeLog.targets aangeroepen.</summary>
    public static int WeaveAssembly(string[] args)
    {
        if (args.Length < 1 || !File.Exists(args[0]))
        {
            Console.WriteLine("Gebruik: SmokeLog weave <dll> [--refs <bestand>] [--key <snk>]");
            return 1;
        }

        var file = Path.GetFullPath(args[0]);
        string? refs = Option(args, "--refs");
        string? key = Option(args, "--key");

        var searchDirectories = refs != null && File.Exists(refs)
            ? File.ReadAllLines(refs).Where(l => l.Trim().Length > 0).Select(l => Path.GetDirectoryName(l.Trim())!).Where(d => d != null)
            : Enumerable.Empty<string>();

        // Een fout maakt de build niet kapot: dit project wordt dan alleen niet gemeten.
        try
        {
            using var weaver = new Weaver(Weaver.RuntimeNextToTool);
            weaver.Weave(file, searchDirectories.ToList(), key, out var message);
            Console.WriteLine($"SmokeLog: {Path.GetFileName(file)}: {message}");
        }
        catch (Exception e)
        {
            Console.WriteLine($"SmokeLog : warning SMOKE001: {Path.GetFileName(file)} is niet geïnstrumenteerd: {e.GetType().Name}: {e.Message}");
        }

        return 0;
    }

    /// <summary>weave-dir &lt;map&gt; --include prefix ...: gebouwde DLL's ter plekke weven.</summary>
    public static int WeaveDirectory(string[] args)
    {
        var includes = Options(args, "--include").ToList();
        if (args.Length < 3 || !Directory.Exists(args[0]) || includes.Count == 0)
        {
            Console.WriteLine("Gebruik: SmokeLog weave-dir <map> --include <prefix> [--include <prefix> ...]");
            Console.WriteLine("Voorbeeld: SmokeLog weave-dir C:\\publish\\Portaal --include App_ --include Contoso.");
            return 1;
        }

        var dir = Path.GetFullPath(args[0]);
        File.Copy(Weaver.RuntimeNextToTool, Path.Combine(dir, Weaver.RuntimeName + ".dll"), overwrite: true);

        using var weaver = new Weaver(Weaver.RuntimeNextToTool);
        foreach (var deps in Directory.GetFiles(dir, "*.deps.json"))
        {
            if (Weaver.AddToDepsJson(deps, weaver.RuntimeVersion))
            {
                Console.WriteLine($"  {Path.GetFileName(deps)}: {Weaver.RuntimeName} toegevoegd");
            }
        }

        int members = 0, assemblies = 0;
        foreach (var file in Directory.GetFiles(dir, "*.dll").Concat(Directory.GetFiles(dir, "*.exe")).OrderBy(f => f))
        {
            var name = Path.GetFileNameWithoutExtension(file);
            if (name.Equals(Weaver.RuntimeName, StringComparison.OrdinalIgnoreCase)
                || !includes.Any(p => name.StartsWith(p, StringComparison.OrdinalIgnoreCase)))
            {
                continue;
            }

            try
            {
                var n = weaver.Weave(file, new[] { dir }, null, out var message);
                Console.WriteLine($"  {Path.GetFileName(file)}: {message}");
                if (n > 0)
                {
                    members += n;
                    assemblies++;
                }
            }
            catch (Exception e)
            {
                Console.WriteLine($"  {Path.GetFileName(file)}: NIET geïnstrumenteerd: {e.GetType().Name}: {e.Message}");
            }
        }

        Console.WriteLine($"Klaar: {members} members in {assemblies} assemblies geïnstrumenteerd.");
        return 0;
    }

    private static string? Option(string[] args, string name)
    {
        var i = Array.IndexOf(args, name);
        return i >= 0 && i + 1 < args.Length && args[i + 1].Length > 0 ? args[i + 1] : null;
    }

    private static IEnumerable<string> Options(string[] args, string name)
    {
        for (var i = 0; i < args.Length - 1; i++)
        {
            if (args[i] == name)
            {
                yield return args[++i];
            }
        }
    }
}
