using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Web.Script.Serialization;

namespace VaultWallpaper
{
    /// <summary>A program of the owner's own that runs every minute with the rest (app.json, "extraJobs").</summary>
    public class ExtraJob { public string name { get; set; } public string file { get; set; } public string args { get; set; } }

    /// <summary>What the app remembers: %LOCALAPPDATA%\VaultWallpaper\app.json.</summary>
    public class Config
    {
        public string vault { get; set; } = "";
        public bool showOnDesktop { get; set; } = true;
        public bool pauseFullscreen { get; set; } = true;
        public bool startWithWindows { get; set; } = true;
        /// <summary>The vault's _wallpaper folder has changes of its own: Update never writes over it.</summary>
        public bool ownFiles { get; set; }
        /// <summary>Where the Telegram window was (left, top, width, height) and its open tab, "mine" or "bot".</summary>
        public string telegramWindow { get; set; } = "";
        public string telegramTab { get; set; } = "mine";
        public List<string> disabledTasks { get; set; } = new List<string>();
        public List<ExtraJob> extraJobs { get; set; } = new List<ExtraJob>();

        public static readonly string Dir = Environment.GetEnvironmentVariable("VAULT_APP_DIR") ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "VaultWallpaper");
        static string FilePath => Path.Combine(Dir, "app.json");
        public string Folder => vault == "" ? "" : Path.Combine(vault, "_wallpaper");
        public string Page => vault == "" ? "" : Path.Combine(Folder, "index.html");
        public bool Ready => vault != "" && File.Exists(Page);

        public static Config Load()
        {
            try { return new JavaScriptSerializer().Deserialize<Config>(File.ReadAllText(FilePath, Encoding.UTF8)) ?? new Config(); }
            catch (Exception e) { if (File.Exists(FilePath)) Log.Write("app.json could not be read: " + e.Message); return new Config(); }
        }
        public void Save()
        {
            Directory.CreateDirectory(Dir); string tmp = FilePath + ".tmp";
            File.WriteAllText(tmp, new JavaScriptSerializer().Serialize(this), new UTF8Encoding(false));
            if (File.Exists(FilePath)) File.Replace(tmp, FilePath, null); else File.Move(tmp, FilePath);
        }
    }

    public static class Log
    {
        static readonly object gate = new object();
        public static readonly string FilePath = Path.Combine(Config.Dir, "app.log");
        public static void Write(string s)
        {
            lock (gate) try
            {
                Directory.CreateDirectory(Config.Dir); var f = new FileInfo(FilePath);
                if (f.Exists && f.Length > 300000) { File.Copy(FilePath, FilePath + ".old", true); File.Delete(FilePath); }
                File.AppendAllText(FilePath, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss ") + s + Environment.NewLine);
            }
            catch { }
        }
    }
}
