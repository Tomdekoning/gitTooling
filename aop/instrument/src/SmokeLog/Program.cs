using SmokeTool;

// Trim: cmd.exe laat soms een aanhalingsteken achter bij een pad dat op \ eindigt.
var a = args.Select(x => x.Trim().Trim('"')).ToArray();

return a.Length == 0 ? Usage() : a[0].ToLowerInvariant() switch
{
    "install" => Installer.Install(a[1..]),
    "uninstall" => Installer.Uninstall(a[1..]),
    "weave" => WeaveCommands.WeaveAssembly(a[1..]),
    "weave-dir" => WeaveCommands.WeaveDirectory(a[1..]),
    "report" => Report.Run(a[1..]),
    _ => Usage(),
};

static int Usage()
{
    Console.WriteLine("""
        SmokeLog: vind dode code door elke methode bij de eerste aanroep te laten melden.

          install   <solutionmap>                   zet .smokelog en de MSBuild-koppeling in de solution
          uninstall <solutionmap>                   haalt alles weer weg
          weave     <dll> [--refs <bestand>] [--key <snk>]
                                                    weeft één assembly (dit roept MSBuild aan)
          weave-dir <map> --include <prefix> ...    weeft gebouwde DLL's in een map, bv. een gepubliceerde Web Site
          report    <hits-map> <map> [<map> ...]    rapport: wat is nooit geraakt

        Zie aop/instrument/README.md in gitTooling.
        """);
    return 1;
}
