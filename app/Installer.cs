using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using Microsoft.Win32;

namespace VaultWallpaper
{
    /// <summary>Puts the app on this PC for this user (no administrator): files, Start menu, "Installed apps", start with Windows.</summary>
    static class Installer
    {
        public static readonly string Target = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Programs\VaultWallpaper");
        static string Exe => Path.Combine(Target, "VaultWallpaper.exe");
        public static string Here => AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
        public static bool Installed => Here.Equals(Target, StringComparison.OrdinalIgnoreCase);
        static string Link => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Vault Wallpaper.lnk");
        const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run", AppKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\VaultWallpaper";

        /// <summary>Copies this folder to its place. The running copy must have ended.</summary>
        public static void Install(Config c)
        {
            if (!Installed) Copy(Here, Target);
            dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell")); dynamic l = shell.CreateShortcut(Link);
            l.TargetPath = Exe; l.WorkingDirectory = Target; l.Description = "Your vault and its AI chats, live on the desktop"; l.Save();
            using (var k = Registry.CurrentUser.CreateSubKey(AppKey))
            {
                k.SetValue("DisplayName", "Vault Wallpaper"); k.SetValue("DisplayVersion", typeof(Installer).Assembly.GetName().Version.ToString(3)); k.SetValue("DisplayIcon", Exe); k.SetValue("Publisher", "Vault Wallpaper");
                k.SetValue("InstallLocation", Target); k.SetValue("UninstallString", "\"" + Exe + "\" --uninstall"); k.SetValue("NoModify", 1); k.SetValue("NoRepair", 1);
            }
            StartWithWindows(c.startWithWindows);
        }
        [System.Runtime.InteropServices.DllImport("kernel32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)] static extern bool DeleteFile(string f);
        static void Copy(string from, string to)
        {
            Directory.CreateDirectory(to);
            foreach (string f in Directory.GetFiles(from)) { string t = Path.Combine(to, Path.GetFileName(f)); File.Copy(f, t, true); DeleteFile(t + ":Zone.Identifier"); }      // the owner chose to install it: no longer "from the internet", or .NET refuses to load its parts
            foreach (string d in Directory.GetDirectories(from)) Copy(d, Path.Combine(to, Path.GetFileName(d)));
        }
        public static void StartWithWindows(bool on)
        {
            using (var k = Registry.CurrentUser.CreateSubKey(RunKey)) if (on && File.Exists(Exe)) k.SetValue("VaultWallpaper", "\"" + Exe + "\" --tray"); else k.DeleteValue("VaultWallpaper", false);
        }
        /// <summary>The scheduled task of the time before the app would start the scripts a second time.</summary>
        public static void TasksOff(Config c)
        {
            string script = "Get-ScheduledTask | Where-Object { $_.State -ne 'Disabled' -and (($_.Actions | ForEach-Object { $_.Arguments }) -join ' ') -like '*" + Path.Combine(c.Folder, "run-hidden.vbs").Replace("'", "''").Replace("[", "`[") + "*' } | ForEach-Object { [void](Disable-ScheduledTask -InputObject $_); $_.TaskPath + $_.TaskName }";
            foreach (string t in PowerShell(script).Split('\n').Select(x => x.Trim()).Where(x => x.StartsWith("\\"))) if (!c.disabledTasks.Contains(t)) { c.disabledTasks.Add(t); Log.Write("Scheduled task switched off: " + t); }
            c.Save();
        }
        public static void TasksOn(Config c)
        {
            foreach (string t in c.disabledTasks) PowerShell("Get-ScheduledTask | Where-Object { ($_.TaskPath + $_.TaskName) -eq '" + t.Replace("'", "''") + "' } | Enable-ScheduledTask");
            c.disabledTasks.Clear(); c.Save();
        }
        /// <summary>Takes the app away; the vault, its _wallpaper folder and the settings stay, and the old task comes back.</summary>
        public static void Uninstall(Config c)
        {
            TasksOn(c); StartWithWindows(false); try { File.Delete(Link); } catch { }
            Registry.CurrentUser.DeleteSubKey(AppKey, false);
            if (Installed) Process.Start(new ProcessStartInfo("cmd.exe", "/c ping -n 4 127.0.0.1 >nul & rmdir /s /q \"" + Target + "\"") { UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = Path.GetTempPath() });
        }
        public static string PowerShell(string script)
        {
            var si = new ProcessStartInfo("powershell.exe", "-NoProfile -EncodedCommand " + Convert.ToBase64String(Encoding.Unicode.GetBytes("$ProgressPreference='SilentlyContinue'; " + script))) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true };
            using (var p = Process.Start(si)) { string s = p.StandardOutput.ReadToEnd(); p.WaitForExit(20000); return s; }
        }

        /// <summary>First start, or Update: the repo's own setup.ps1 puts the page and scripts into the vault. Returns what it said.</summary>
        public static string Setup(string vault, string tool, string project, string outputs)
        {
            string Q(string s) => "\"" + (s ?? "").Replace("\"", "").TrimEnd('\\') + "\"";
            string args = "-NoProfile -ExecutionPolicy Bypass -File " + Q(Path.Combine(Here, @"engine\setup.ps1")) + " -Yes -NoTask -NoLively -Vault " + Q(vault) + " -Tool " + Q(tool) + " -ProjectFolder " + Q(string.IsNullOrWhiteSpace(project) ? "none" : project) + " -OutputsFolder " + Q(string.IsNullOrWhiteSpace(outputs) ? "none" : outputs);
            using (var p = Process.Start(new ProcessStartInfo("powershell.exe", args) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true }))
            {
                var err = p.StandardError.ReadToEndAsync(); string s = p.StandardOutput.ReadToEnd(); p.WaitForExit(); Log.Write("Setup of " + vault + " ended with code " + p.ExitCode);
                return p.ExitCode == 0 ? s : throw new Exception((err.Result + s).Trim());
            }
        }
    }

    /// <summary>Lively showed the page before; two of them over each other would both draw.</summary>
    static class Lively
    {
        static readonly string Exe = new[] { @"C:\Program Files\Lively Wallpaper\Lively.exe", Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Programs\Lively Wallpaper\Lively.exe") }.FirstOrDefault(File.Exists);
        static void Call(string args) { try { Process.Start(new ProcessStartInfo(Exe, args) { UseShellExecute = false, CreateNoWindow = true }); } catch (Exception e) { Log.Write("Lively: " + e.Message); } }
        static List<string> Players()
        {
            var l = new List<string>();
            try { using (var q = new System.Management.ManagementObjectSearcher("SELECT CommandLine FROM Win32_Process WHERE Name LIKE 'Lively.Player%'")) foreach (System.Management.ManagementObject o in q.Get()) l.Add(o["CommandLine"] as string ?? ""); } catch { }
            return l;
        }
        /// <summary>Asks Lively to put this page away, if it is the only thing Lively shows. Lively itself stays open.</summary>
        public static bool PutAway(Config c)
        {
            if (Exe == null) return false; var l = Players(); if (l.Count != 1 || l[0].IndexOf(c.Page, StringComparison.OrdinalIgnoreCase) < 0) return false;
            Call("closewp --monitor -1"); Log.Write("Lively was asked to put its copy of the page away"); return true;
        }
    }
}
