using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Management;

namespace VaultWallpaper
{
    /// <summary>
    /// Runs the scripts behind the page, in place of the scheduled task: the ones that stay open are started again when they
    /// end, the short ones run once a minute. Everything here runs on the app's own thread, from a timer.
    /// </summary>
    public class Engine
    {
        public class Part
        {
            public string Name, File, Args; public bool Stays; public Func<bool> Wanted = () => true;
            public Process Proc; public DateTime Started, Next; public int Code; public bool Ran;
            public bool Running { get { try { return Proc != null && !Proc.HasExited; } catch { return false; } } }
        }
        public readonly List<Part> Parts = new List<Part>();
        public bool On { get; private set; }

        static string PowerShell => Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        static string python; static bool looked;
        static string Python()
        {
            if (looked) return python; looked = true;
            foreach (string d in (Environment.GetEnvironmentVariable("PATH") ?? "").Split(';'))
                try { string f = Path.Combine(d.Trim('"', ' '), "pythonw.exe"); if (File.Exists(f) && new FileInfo(f).Length > 0) return python = f; } catch { }
            return null;
        }

        public void Start(Config c)
        {
            if (On || !c.Ready) return;
            string dir = c.Folder; Parts.Clear(); looked = false;
            void Ps(string name, string file, bool stays) { string p = Path.Combine(dir, file); if (File.Exists(p)) Parts.Add(new Part { Name = name, File = PowerShell, Args = "-NoProfile -ExecutionPolicy Bypass -File \"" + p + "\"", Stays = stays }); }
            void Py(string name, string file, string args, bool stays, Func<bool> wanted = null)
            {
                string p = Path.Combine(dir, file); if (!File.Exists(p) || Python() == null) return;
                Parts.Add(new Part { Name = name, File = Python(), Args = "\"" + p + "\"" + args, Stays = stays, Wanted = wanted ?? (() => true) });
            }
            Ps("Chats and system", "watch-live.ps1", true);
            Ps("Mouse and clicks", "wheel-helper.ps1", true);
            Py("Private copy on GitHub", "vault-sync.py", "", true, () => File.Exists(Path.Combine(dir, "vault-sync.json")) && !File.Exists(Path.Combine(dir, "sync-off.txt")));
            Ps("Notes and links", "update-graph.ps1", false);
            Py("Usage limits", "usage.py", " auto", false);
            Py("Who read what", "reads.py", "", false);
            foreach (ExtraJob j in c.extraJobs)
            {
                string f = Environment.ExpandEnvironmentVariables(j.file ?? "").Replace("{folder}", dir); if (!File.Exists(f)) continue;
                bool py = f.EndsWith(".py", StringComparison.OrdinalIgnoreCase); if (py && Python() == null) continue;
                Parts.Add(new Part { Name = j.name, File = py ? Python() : f, Args = (py ? "\"" + f + "\" " : "") + j.args });
            }
            TakeOver(dir); On = true; Tick();
        }

        /// <summary>Copies of these scripts that something else started (the old scheduled task, a crashed run) would keep ours out.</summary>
        void TakeOver(string dir)
        {
            try
            {
                using (var q = new ManagementObjectSearcher("SELECT ProcessId, CommandLine FROM Win32_Process WHERE Name='powershell.exe' OR Name='pythonw.exe'"))
                    foreach (ManagementObject o in q.Get())
                    {
                        string line = o["CommandLine"] as string ?? "";
                        if (!new[] { "watch-live.ps1", "wheel-helper.ps1", "vault-sync.py" }.Any(s => line.TrimEnd().EndsWith("\"" + Path.Combine(dir, s) + "\"", StringComparison.OrdinalIgnoreCase))) continue;
                        try { using (var p = Process.GetProcessById((int)(uint)o["ProcessId"])) { p.Kill(); p.WaitForExit(3000); } } catch { }
                    }
            }
            catch (Exception e) { Log.Write("Looking for older copies: " + e.Message); }
        }

        public void Tick()
        {
            if (!On) return; DateTime now = DateTime.UtcNow;
            foreach (Part p in Parts)
            {
                if (p.Proc != null && !p.Running)
                {
                    try { p.Code = p.Proc.ExitCode; } catch { }
                    if (p.Code != 0) Log.Write(p.Name + " ended with code " + p.Code);
                    // a helper that ends by itself does so to let its newer version start; one that ends at once waits a minute
                    if (p.Stays) p.Next = now.AddSeconds((now - p.Started).TotalSeconds > 20 ? 1 : 60);
                    p.Proc.Dispose(); p.Proc = null;
                }
                if (p.Proc != null || now < p.Next || !p.Wanted()) continue;
                try
                {
                    p.Started = now; p.Next = now.AddMinutes(1); p.Ran = true;
                    p.Proc = Process.Start(new ProcessStartInfo(p.File, p.Args) { UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = Config.Dir });
                }
                catch (Exception e) { p.Code = -1; Log.Write(p.Name + " did not start: " + e.Message); }
            }
        }

        /// <summary>Ends only what this app started. Open chat windows are programs of their own and stay.</summary>
        public void Stop()
        {
            On = false;
            foreach (Part p in Parts) { try { if (p.Stays && p.Running) { p.Proc.Kill(); p.Proc.WaitForExit(3000); } } catch { } p.Proc?.Dispose(); p.Proc = null; p.Next = DateTime.MinValue; }
        }
    }
}
