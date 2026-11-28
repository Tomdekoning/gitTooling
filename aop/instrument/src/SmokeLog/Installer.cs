using System.Text;
using System.Text.RegularExpressions;
using System.Xml;
using System.Xml.Linq;

namespace SmokeTool;

/// <summary>
/// install: zet de tool in &lt;solution&gt;\.smokelog en koppelt SmokeLog.targets aan elk C#-, VB- en F#-project
/// via Directory.Build.targets. De projectbestanden zelf blijven ongewijzigd.
/// uninstall: draait dat terug.
/// </summary>
internal static class Installer
{
    private const string HomeName = ".smokelog";
    private const string TargetsName = "SmokeLog.targets";
    private const string CreatedMarker = "SmokeLog: aangemaakt door install";
    private const string ImportComment = " SmokeLog (dode-code-meting): doet alleen iets met SmokeLog=true. Zie .smokelog\\LEESMIJ.txt ";
    private const string WebSiteGuid = "{E24C65DC-7377-472B-9ABA-BC803B73C61A}";

    private static readonly HashSet<string> SkipDirectories = new(StringComparer.OrdinalIgnoreCase)
    {
        "bin", "obj", "packages", "node_modules", ".vs", ".git", HomeName,
    };

    private static readonly HashSet<string> CodeExtensions = new(StringComparer.OrdinalIgnoreCase)
    {
        ".csproj", ".vbproj", ".fsproj",
    };

    public static int Install(string[] args)
    {
        if (!TryGetRoot(args, "install", out var root))
        {
            return 1;
        }

        // 1. De tool zelf, de runtime en de MSBuild-koppeling naar .smokelog.
        var home = Path.Combine(root, HomeName);
        Directory.CreateDirectory(home);
        var copied = 0;
        foreach (var file in Directory.GetFiles(AppContext.BaseDirectory))
        {
            var name = Path.GetFileName(file);
            if (name.EndsWith(".dll", StringComparison.OrdinalIgnoreCase)
                || name.EndsWith(".json", StringComparison.OrdinalIgnoreCase)
                || name is TargetsName or "LEESMIJ.txt")
            {
                File.Copy(file, Path.Combine(home, name), overwrite: true);
                copied++;
            }
        }

        // Ook als de repo *.dll negeert: deze map hoort in git, anders mist de build-agent de tool.
        File.WriteAllText(Path.Combine(home, ".gitignore"),
            "# Alles in deze map hoort in git, ook als de repo *.dll of *.json negeert.\n!*\n");

        Console.WriteLine($"SmokeLog geïnstalleerd in {home} ({copied} bestanden).");
        Console.WriteLine();

        // 2. Directory.Build.targets in de hoofdmap.
        var rootTargets = Path.Combine(root, "Directory.Build.targets");
        var rootResult = EnsureImport(rootTargets, $"$(MSBuildThisFileDirectory){HomeName}\\{TargetsName}");
        Console.WriteLine($"Directory.Build.targets in de hoofdmap: {rootResult}");

        // 3. Alle projecten langs: wordt de koppeling ook echt geïmporteerd?
        var viaRoot = 0;
        var viaOwn = new List<string>();
        var notCovered = new List<string>();
        var otherKinds = new List<string>();
        var legacy = 0;
        var projects = EnumerateFiles(root, "*.*proj").OrderBy(p => p, StringComparer.OrdinalIgnoreCase).ToList();

        foreach (var project in projects)
        {
            var relative = Path.GetRelativePath(root, project);
            if (!CodeExtensions.Contains(Path.GetExtension(project)))
            {
                otherKinds.Add(relative);
                continue;
            }

            var text = ReadText(project);
            if (!Regex.IsMatch(text, @"<Project[^>]*\sSdk\s*=", RegexOptions.IgnoreCase))
            {
                legacy++;
            }

            if (Regex.IsMatch(text, @"<ImportDirectoryBuildTargets>\s*false\s*<", RegexOptions.IgnoreCase))
            {
                notCovered.Add($"{relative}  (ImportDirectoryBuildTargets=false)");
                continue;
            }

            var nearest = FindNearestTargets(Path.GetDirectoryName(project)!, root);
            if (nearest == null || string.Equals(nearest, rootTargets, StringComparison.OrdinalIgnoreCase))
            {
                viaRoot++;
                continue;
            }

            // Een eigen Directory.Build.targets dichterbij: MSBuild kijkt dan niet verder omhoog.
            if (ImportsSmokeLogOrParent(nearest))
            {
                viaRoot++;
                continue;
            }

            var importPath = "$(MSBuildThisFileDirectory)"
                + Path.GetRelativePath(Path.GetDirectoryName(nearest)!, Path.Combine(home, TargetsName)).Replace('/', '\\');
            var result = EnsureImport(nearest, importPath);
            viaOwn.Add($"{relative}  (via {Path.GetRelativePath(root, nearest)}: {result})");
        }

        // 4. Web Site-projecten hebben geen projectbestand en worden pas op de server gecompileerd.
        var webSites = EnumerateFiles(root, "*.sln")
            .SelectMany(sln => File.ReadLines(sln)
                .Where(l => l.Contains(WebSiteGuid, StringComparison.OrdinalIgnoreCase))
                .Select(l => Regex.Match(l, "=\\s*\"([^\"]+)\"").Groups[1].Value))
            .Where(n => n.Length > 0)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();

        var code = projects.Count - otherKinds.Count;
        Console.WriteLine();
        Console.WriteLine($"Projecten: {projects.Count}, waarvan {code} C#/VB/F# ({legacy} in de oude projectstijl).");
        Console.WriteLine($"  {viaRoot,4} gekoppeld via Directory.Build.targets in de hoofdmap");
        Print($"  {viaOwn.Count,4} gekoppeld via een eigen Directory.Build.targets:", viaOwn);
        Print($"  {notCovered.Count,4} NIET gekoppeld:", notCovered);
        Print($"  {otherKinds.Count,4} geen C#/VB/F# (niet van toepassing):", otherKinds);
        Print($"  {webSites.Count,4} Web Site-projecten (niet tijdens de build te weven; zie README, weef-map.bat):", webSites);

        Console.WriteLine($"""

            Volgende stappen
              Lokaal:        dotnet build -p:SmokeLog=true   (oude projecten: msbuild MijnSolution.sln /p:SmokeLog=true /t:Rebuild)
                             De app schrijft daarna naar C:\smokelog.
              Repo:          commit {HomeName}\ en de Directory.Build.targets-bestanden.
              Azure DevOps:  zet de pipeline-variabele SmokeLog op true. Zonder die variabele verandert er niets.
            """);
        return 0;
    }

    public static int Uninstall(string[] args)
    {
        if (!TryGetRoot(args, "uninstall", out var root))
        {
            return 1;
        }

        foreach (var targets in EnumerateFiles(root, "Directory.Build.targets"))
        {
            var result = RemoveImport(targets);
            if (result != null)
            {
                Console.WriteLine($"{Path.GetRelativePath(root, targets)}: {result}");
            }
        }

        // Een geweven DLL in obj zou bij een gewone incrementele build blijven staan. Weg ermee,
        // dan compileert de volgende build opnieuw.
        var cleaned = 0;
        foreach (var flag in EnumerateFiles(root, "smokelog.flag", includeObj: true))
        {
            var obj = Path.GetDirectoryName(flag)!;
            if (ReadText(flag).Trim().Equals("true", StringComparison.OrdinalIgnoreCase))
            {
                foreach (var output in Directory.GetFiles(obj, "*.dll").Concat(Directory.GetFiles(obj, "*.exe")))
                {
                    File.Delete(output);
                }

                cleaned++;
            }

            foreach (var marker in Directory.GetFiles(obj, "smokelog.*"))
            {
                File.Delete(marker);
            }
        }

        var home = Path.Combine(root, HomeName);
        if (Directory.Exists(home))
        {
            Directory.Delete(home, recursive: true);
            Console.WriteLine($"{HomeName} verwijderd.");
        }

        Console.WriteLine($"Geweven tussenbestanden opgeruimd in {cleaned} obj-mappen. Bouw de solution opnieuw.");
        return 0;
    }

    private static bool TryGetRoot(string[] args, string command, out string root)
    {
        root = "";
        if (args.Length != 1 || !Directory.Exists(args[0]))
        {
            Console.WriteLine($"Gebruik: SmokeLog {command} <solutionmap>");
            if (args.Length == 1)
            {
                Console.WriteLine($"Map niet gevonden: {args[0]}");
            }

            return false;
        }

        root = Path.GetFullPath(args[0]).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        return true;
    }

    private static void Print(string header, List<string> items)
    {
        if (items.Count == 0)
        {
            return;
        }

        Console.WriteLine(header);
        foreach (var item in items)
        {
            Console.WriteLine($"         {item}");
        }
    }

    private static IEnumerable<string> EnumerateFiles(string root, string pattern, bool includeObj = false)
    {
        var pending = new Stack<string>();
        pending.Push(root);
        while (pending.Count > 0)
        {
            var dir = pending.Pop();
            IEnumerable<string> files, subdirs;
            try
            {
                files = Directory.GetFiles(dir, pattern);
                subdirs = Directory.GetDirectories(dir);
            }
            catch (UnauthorizedAccessException)
            {
                continue;
            }

            foreach (var file in files)
            {
                yield return file;
            }

            foreach (var sub in subdirs)
            {
                var name = Path.GetFileName(sub);
                if (!SkipDirectories.Contains(name) || (includeObj && name.Equals("obj", StringComparison.OrdinalIgnoreCase)))
                {
                    pending.Push(sub);
                }
            }
        }
    }

    private static string? FindNearestTargets(string start, string root)
    {
        for (var dir = new DirectoryInfo(start); dir != null; dir = dir.Parent)
        {
            var candidate = Path.Combine(dir.FullName, "Directory.Build.targets");
            if (File.Exists(candidate))
            {
                return candidate;
            }

            if (string.Equals(dir.FullName.TrimEnd(Path.DirectorySeparatorChar), root, StringComparison.OrdinalIgnoreCase))
            {
                return null;
            }
        }

        return null;
    }

    private static bool ImportsSmokeLogOrParent(string targetsFile)
    {
        var doc = XDocument.Load(targetsFile);
        return doc.Descendants().Where(e => e.Name.LocalName == "Import")
            .Select(e => (string?)e.Attribute("Project") ?? "")
            .Any(p => p.Contains(TargetsName, StringComparison.OrdinalIgnoreCase)
                      || p.Contains("Directory.Build.targets", StringComparison.OrdinalIgnoreCase));
    }

    private static string EnsureImport(string targetsFile, string importPath)
    {
        if (!File.Exists(targetsFile))
        {
            var created = new StringBuilder()
                .Append("<Project>\r\n")
                .Append($"  <!-- {CreatedMarker}; uninstall haalt het weer weg. -->\r\n")
                .Append($"  <!--{ImportComment}-->\r\n")
                .Append($"  <Import Project=\"{importPath}\" Condition=\"Exists('{importPath}')\" />\r\n")
                .Append("</Project>\r\n");
            File.WriteAllText(targetsFile, created.ToString(), new UTF8Encoding(false));
            return "aangemaakt";
        }

        var (doc, format) = Load(targetsFile);
        var root = doc.Root!;
        var ns = root.Name.Namespace;
        if (root.Descendants(ns + "Import").Any(e => ((string?)e.Attribute("Project") ?? "").Contains(TargetsName, StringComparison.OrdinalIgnoreCase)))
        {
            return "koppeling stond er al";
        }

        // Achteraan, zodat de eigen targets van de solution eerst komen.
        var last = root.LastNode;
        var indent = last is XText trailing ? trailing : null;
        var nodes = new List<XNode>
        {
            new XText("\n\n  "),
            new XComment(ImportComment),
            new XText("\n  "),
            new XElement(ns + "Import",
                new XAttribute("Project", importPath),
                new XAttribute("Condition", $"Exists('{importPath}')")),
        };
        if (indent != null)
        {
            indent.AddBeforeSelf(nodes);
        }
        else
        {
            root.Add(nodes);
            root.Add(new XText("\n"));
        }

        Save(doc, targetsFile, format);
        return "koppeling toegevoegd";
    }

    private static string? RemoveImport(string targetsFile)
    {
        var (doc, format) = Load(targetsFile);
        var root = doc.Root!;
        var ours = root.Nodes()
            .Where(n => n is XElement e && e.Name.LocalName == "Import"
                                       && ((string?)e.Attribute("Project") ?? "").Contains(HomeName, StringComparison.OrdinalIgnoreCase)
                     || n is XComment c && c.Value.Contains("SmokeLog", StringComparison.Ordinal))
            .ToList();
        if (ours.Count == 0)
        {
            return null;
        }

        var createdByUs = root.Nodes().OfType<XComment>().Any(c => c.Value.Contains(CreatedMarker, StringComparison.Ordinal));
        foreach (var node in ours)
        {
            if (node.PreviousNode is XText whitespace && string.IsNullOrWhiteSpace(whitespace.Value))
            {
                whitespace.Remove();
            }

            node.Remove();
        }

        if (createdByUs && !root.Elements().Any())
        {
            File.Delete(targetsFile);
            return "verwijderd (was door install aangemaakt)";
        }

        Save(doc, targetsFile, format);
        return "koppeling verwijderd";
    }

    private sealed record FileFormat(Encoding Encoding, bool HasDeclaration, string NewLine);

    private static (XDocument Doc, FileFormat Format) Load(string path)
    {
        var bytes = File.ReadAllBytes(path);
        var text = ReadText(path);
        Encoding encoding = bytes.Length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF
            ? new UTF8Encoding(true)
            : bytes.Length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE
                ? new UnicodeEncoding(false, true)
                : new UTF8Encoding(false);
        var doc = XDocument.Parse(text, LoadOptions.PreserveWhitespace);
        return (doc, new FileFormat(encoding, doc.Declaration != null, text.Contains("\r\n") ? "\r\n" : "\n"));
    }

    private static void Save(XDocument doc, string path, FileFormat format)
    {
        var settings = new XmlWriterSettings
        {
            Encoding = format.Encoding,
            OmitXmlDeclaration = !format.HasDeclaration,
            NewLineChars = format.NewLine,
            NewLineHandling = NewLineHandling.Replace,
        };
        using var stream = File.Create(path);
        using var writer = XmlWriter.Create(stream, settings);
        doc.Save(writer);
    }

    private static string ReadText(string path) => File.ReadAllText(path); // herkent BOM (UTF-8/UTF-16)
}
