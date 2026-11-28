using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Threading;

namespace SmokeLog;

/// <summary>
/// Run-time deel. De geweven code roept <see cref="Hit"/> alleen bij de eerste aanroep van een
/// methode aan. Elke member komt hooguit één keer per proces in een eigen bestand, los van de
/// applicatielog. Fouten worden ingeslikt: de applicatie mag hier nooit door omvallen.
///
/// Map (de eerste die schrijfbaar is):
///   1. de omgevingsvariabele SMOKELOG_DIR;
///   2. C:\smokelog (eigenlijk %SystemDrive%\smokelog), alleen op Windows;
///   3. %TEMP%\smokelog.
/// </summary>
public static class SmokeHits
{
    private static readonly ConcurrentDictionary<string, byte> Seen = new(StringComparer.Ordinal);
    private static readonly ConcurrentQueue<string> Pending = new();
    private static readonly object FlushLock = new();
    private static readonly Encoding Utf8NoBom = new UTF8Encoding(false);
    private static readonly string? FilePath;
    private static readonly Timer? FlushTimer;

    static SmokeHits()
    {
        try
        {
            string fileName;
            using (var process = Process.GetCurrentProcess())
            {
                fileName = $"{Environment.MachineName}_{process.ProcessName}_{process.Id}_{DateTime.UtcNow:yyyyMMdd-HHmmss}.hits";
            }

            foreach (var dir in CandidateDirectories())
            {
                try
                {
                    Directory.CreateDirectory(dir);
                    var path = Path.Combine(dir, fileName);
                    File.AppendAllText(path, string.Empty); // test of we hier mogen schrijven
                    FilePath = path;
                    break;
                }
                catch
                {
                    // volgende kandidaat
                }
            }

            if (FilePath == null)
            {
                return; // nergens schrijfbaar: uitgeschakeld, Hit() blijft gewoon werken
            }

            FlushTimer = new Timer(_ => Flush(), null, TimeSpan.FromSeconds(5), TimeSpan.FromSeconds(5));
            AppDomain.CurrentDomain.ProcessExit += (_, _) => Flush();
            AppDomain.CurrentDomain.DomainUnload += (_, _) => Flush(); // IIS-recycle op .NET Framework
        }
        catch
        {
            FilePath = null;
        }
    }

    /// <summary>Het bestand waar dit proces naartoe schrijft, of null als dat nergens lukt.</summary>
    public static string? CurrentFile => FilePath;

    /// <summary>Altijd true, zodat de geweven code de vlag in één statement kan zetten.</summary>
    public static bool Hit(string id)
    {
        if (FilePath != null && Seen.TryAdd(id, 0))
        {
            Pending.Enqueue(id);
        }

        return true;
    }

    public static void Flush()
    {
        if (FilePath == null || Pending.IsEmpty)
        {
            return;
        }

        lock (FlushLock)
        {
            var batch = new StringBuilder();
            while (Pending.TryDequeue(out var id))
            {
                batch.Append(id).Append('\n');
            }

            if (batch.Length == 0)
            {
                return;
            }

            try
            {
                File.AppendAllText(FilePath, batch.ToString(), Utf8NoBom);
            }
            catch
            {
                // Volgende keer opnieuw proberen.
                foreach (var id in batch.ToString().Split(new[] { '\n' }, StringSplitOptions.RemoveEmptyEntries))
                {
                    Pending.Enqueue(id);
                }
            }
        }
    }

    private static IEnumerable<string> CandidateDirectories()
    {
        var configured = Environment.GetEnvironmentVariable("SMOKELOG_DIR");
        if (!string.IsNullOrWhiteSpace(configured))
        {
            yield return configured!;
        }

        if (Path.DirectorySeparatorChar == '\\')
        {
            var drive = Environment.GetEnvironmentVariable("SystemDrive");
            yield return (string.IsNullOrEmpty(drive) ? "C:" : drive) + "\\smokelog";
        }

        yield return Path.Combine(Path.GetTempPath(), "smokelog");
    }
}
