using System.Reflection;
using System.Reflection.PortableExecutable;
using System.Runtime.InteropServices;

namespace SmokeTool;

/// <summary>
/// report &lt;hits-map&gt; &lt;map&gt; [&lt;map&gt; ...]
/// Leest het [SmokeInventory]-attribuut uit geweven DLL's (zonder code uit te voeren), trekt alle
/// .hits-bestanden eraf en schrijft wat nooit geraakt is naar smoke-rapport.txt en smoke-dood.csv.
/// Een map mag een bin-, publish- of hele solutionmap zijn; dezelfde DLL op meerdere plekken telt één keer.
/// </summary>
internal static class Report
{
    private const string InventoryAttribute = "SmokeLog.SmokeInventoryAttribute";

    private static readonly HashSet<string> SkipDirectories = new(StringComparer.OrdinalIgnoreCase)
    {
        "packages", "node_modules", ".vs", ".git", ".smokelog", "ref", "refint",
    };

    public static int Run(string[] args)
    {
        if (args.Length < 2 || !Directory.Exists(args[0]) || args[1..].Any(d => !Directory.Exists(d)))
        {
            Console.WriteLine("Gebruik: SmokeLog report <hits-map> <map> [<map> ...]");
            Console.WriteLine("Voorbeeld: SmokeLog report C:\\smokelog C:\\Repos\\MijnSolution");
            foreach (var missing in args.Where(d => !Directory.Exists(d)))
            {
                Console.WriteLine($"Map niet gevonden: {missing}");
            }

            return 1;
        }

        // 1. Alles wat geraakt is, over alle processen, VM's en testrondes heen.
        var hit = new HashSet<string>(StringComparer.Ordinal);
        var hitFiles = Directory.GetFiles(args[0], "*.hits", SearchOption.AllDirectories);
        foreach (var file in hitFiles)
        {
            hit.UnionWith(File.ReadLines(file).Select(l => l.Trim()).Where(l => l.Length > 0));
        }

        // 2. Alles wat geïnstrumenteerd is. Eerst snel filteren: alleen DLL's die naar SmokeLog.Runtime
        //    verwijzen, en elke assembly één keer (bin, obj en publish bevatten dezelfde, met dezelfde MVID).
        var dlls = args[1..].SelectMany(Enumerate).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
        var seenMvids = new HashSet<Guid>();
        var woven = dlls.Where(d => WovenMvid(d) is Guid mvid && seenMvids.Add(mvid)).ToList();
        var resolverPaths = Directory.GetFiles(RuntimeEnvironment.GetRuntimeDirectory(), "*.dll")
            .Concat(dlls.GroupBy(Path.GetFileName, StringComparer.OrdinalIgnoreCase).Select(g => g.First()))
            .ToList();
        var all = new HashSet<(string Assembly, string Type, string Member)>();

        foreach (var dll in woven)
        {
            // Eén context per DLL: dezelfde assembly kan in bin, obj en publish staan.
            using var context = new MetadataLoadContext(new PathAssemblyResolver(resolverPaths));
            Assembly assembly;
            Type[] types;
            try
            {
                assembly = context.LoadFromAssemblyPath(dll);
                types = assembly.GetTypes();
            }
            catch (ReflectionTypeLoadException e)
            {
                assembly = e.Types.FirstOrDefault(t => t != null)?.Assembly!;
                types = e.Types.Where(t => t != null).ToArray()!;
                if (assembly == null)
                {
                    continue;
                }
            }
            catch
            {
                continue; // native DLL of geen .NET-assembly
            }

            foreach (var type in types)
            {
                IList<CustomAttributeData> attributes;
                try
                {
                    attributes = type.GetCustomAttributesData();
                }
                catch
                {
                    continue;
                }

                var inventory = attributes.FirstOrDefault(a => a.AttributeType.FullName == InventoryAttribute);
                if (inventory == null)
                {
                    continue;
                }

                var members = (IEnumerable<CustomAttributeTypedArgument>)inventory.ConstructorArguments[0].Value!;
                foreach (var member in members)
                {
                    all.Add((assembly.GetName().Name!, type.FullName!, (string)member.Value!));
                }
            }
        }

        if (all.Count == 0)
        {
            Console.WriteLine("Geen geïnstrumenteerde DLL's gevonden. Is er gebouwd met SmokeLog=true?");
            return 2;
        }

        // 3. Rapport.
        var dead = all.Where(x => !hit.Contains(x.Member)).ToList();
        var deadTypes = all.GroupBy(x => (x.Assembly, x.Type))
            .Where(g => g.All(x => !hit.Contains(x.Member)))
            .Select(g => g.Key)
            .ToHashSet();
        var assemblies = all.Select(x => x.Assembly).Distinct().Count();

        var reportPath = Path.GetFullPath("smoke-rapport.txt");
        using (var report = new StreamWriter(reportPath))
        {
            report.WriteLine($"Hits gelezen uit {hitFiles.Length} bestanden in {Path.GetFullPath(args[0])}");
            report.WriteLine($"Geïnstrumenteerd: {all.Count} members in {all.Select(x => x.Type).Distinct().Count()} types, {assemblies} assemblies");
            report.WriteLine($"Geraakt:          {all.Count - dead.Count}");
            report.WriteLine($"Nooit geraakt:    {dead.Count} members, waarvan {deadTypes.Count} types volledig");
            report.WriteLine();
            report.WriteLine("Let op: nooit geraakt betekent kandidaat, niet zeker dood (reflectie, zeldzame paden, jaarafsluiting).");
            report.WriteLine();
            report.WriteLine("== Types waarvan geen enkele member geraakt is ==");
            foreach (var t in deadTypes.OrderBy(t => t.Assembly).ThenBy(t => t.Type))
            {
                report.WriteLine($"{t.Assembly}\t{t.Type}");
            }

            report.WriteLine();
            report.WriteLine("== Losse members die nooit geraakt zijn (in types die wel gebruikt worden) ==");
            foreach (var m in dead.Where(x => !deadTypes.Contains((x.Assembly, x.Type))).OrderBy(x => x.Assembly).ThenBy(x => x.Member))
            {
                report.WriteLine($"{m.Assembly}\t{m.Member}");
            }
        }

        var csvPath = Path.GetFullPath("smoke-dood.csv");
        File.WriteAllLines(csvPath,
            new[] { "Assembly;Type;Member;HeleTypeDood" }
                .Concat(dead.OrderBy(x => x.Assembly).ThenBy(x => x.Member)
                    .Select(x => $"{x.Assembly};{x.Type};{x.Member};{(deadTypes.Contains((x.Assembly, x.Type)) ? "ja" : "nee")}")));

        Console.WriteLine($"{dead.Count} van {all.Count} members nooit geraakt ({deadTypes.Count} hele types), {hitFiles.Length} hit-bestanden.");
        Console.WriteLine($"  {reportPath}");
        Console.WriteLine($"  {csvPath}");
        return 0;
    }

    private static Guid? WovenMvid(string path)
    {
        try
        {
            using var stream = File.OpenRead(path);
            using var pe = new PEReader(stream);
            if (!pe.HasMetadata)
            {
                return null;
            }

            var md = System.Reflection.Metadata.PEReaderExtensions.GetMetadataReader(pe);
            var referencesRuntime = md.AssemblyReferences
                .Any(h => md.GetString(md.GetAssemblyReference(h).Name) == "SmokeLog.Runtime");
            return referencesRuntime ? md.GetGuid(md.GetModuleDefinition().Mvid) : null;
        }
        catch
        {
            return null;
        }
    }

    private static IEnumerable<string> Enumerate(string root)
    {
        var pending = new Stack<string>();
        pending.Push(Path.GetFullPath(root));
        while (pending.Count > 0)
        {
            var dir = pending.Pop();
            foreach (var file in Directory.GetFiles(dir, "*.dll").Concat(Directory.GetFiles(dir, "*.exe")))
            {
                yield return file;
            }

            foreach (var sub in Directory.GetDirectories(dir).Where(d => !SkipDirectories.Contains(Path.GetFileName(d))))
            {
                pending.Push(sub);
            }
        }
    }
}
