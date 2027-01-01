using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace VaultWallpaper
{
    public class BotMessage { public long id { get; set; } public string from { get; set; } public string text { get; set; } public long time { get; set; } /// <summary>The sender's number: a name can be anybody's.</summary>
        public long who { get; set; } public bool mine { get; set; } public bool assistant { get; set; } public bool edited { get; set; }
        /// <summary>Why the guard took it out of the chat, or would have.</summary>
        public string removed { get; set; } public string suspect { get; set; } }
    public class BotChat { public string id { get; set; } public string title { get; set; } public string type { get; set; } public int unread { get; set; } public bool canDelete { get; set; } public List<BotMessage> messages { get; set; } = new List<BotMessage>(); }
    public class BotStore { public long next { get; set; } public bool readsAll { get; set; } public List<BotChat> chats { get; set; } = new List<BotChat>(); }

    /// <summary>
    /// The owner's own Telegram bot. Its key (token) is kept encrypted for this Windows account and never logged or shown.
    /// It reads by asking Telegram for news; it writes from Send, which only the owner's press in the window calls, and from
    /// TelegramGuard.cs and TelegramAnswers.cs: the guard and the assistant, each only in the chats where the owner switched it on.
    /// Everything here runs on the app's own thread, so nothing needs a lock.
    /// </summary>
    public partial class TelegramBot
    {
        const int Keep = 200, MaxChats = 100;
        public static readonly string Dir = Path.Combine(Config.Dir, "telegram");
        static string KeyFile => Path.Combine(Dir, "bot.dat");
        static string StoreFile => Path.Combine(Dir, "bot-messages.json");
        static string DraftFile => Path.Combine(Dir, "drafts.json");
        static readonly byte[] Salt = Encoding.UTF8.GetBytes("VaultWallpaper.Telegram");
        // only a test copy may talk to another address
        static readonly string Api = Environment.GetEnvironmentVariable("VAULT_APP_DIR") != null && Environment.GetEnvironmentVariable("VAULT_TELEGRAM_API") is string t && t != "" ? t : "https://api.telegram.org";
        readonly HttpClient http = new HttpClient { Timeout = TimeSpan.FromSeconds(70) }; readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength = int.MaxValue };
        string token; CancellationTokenSource stop; BotStore store = new BotStore(); DateTime draftTime; Dictionary<string, string> drafts = new Dictionary<string, string>();

        public bool Set => token != null;
        public string Name { get; private set; } = ""; public string User { get; private set; } = ""; public string Status { get; private set; } = ""; public bool Ok { get; private set; } public bool ReadsAll { get; private set; } = true;
        public IEnumerable<BotChat> Chats => store.chats.OrderByDescending(c => c.messages.Count == 0 ? 0 : c.messages[c.messages.Count - 1].time);
        public BotChat Chat(string id) => store.chats.FirstOrDefault(c => c.id == id);
        public int Unread => store.chats.Sum(c => c.unread);
        public event Action Changed;
        /// <summary>A chat got another number: the old one, then the new one.</summary>
        public event Action<string, string> Moved;
        /// <summary>Trouble in a window never ends the reading.</summary>
        void Tell() { try { Changed?.Invoke(); } catch (Exception e) { Log.Write("Telegram: the panel could not be refreshed (" + e.GetType().Name + ")"); } }

        class Refused : Exception { public int Code, Wait; public Refused(int code, string what, int wait) : base(what) { Code = code; Wait = wait; } }

        public void Start()
        {
            try { if (File.Exists(KeyFile)) token = Encoding.UTF8.GetString(ProtectedData.Unprotect(File.ReadAllBytes(KeyFile), Salt, DataProtectionScope.CurrentUser)); }
            catch (Exception) { Log.Write("Telegram: the bot's key could not be read"); Status = "The saved key could not be read. Paste it again."; }
            try { if (File.Exists(StoreFile)) store = json.Deserialize<BotStore>(File.ReadAllText(StoreFile, Encoding.UTF8)) ?? new BotStore(); } catch (Exception) { Log.Write("Telegram: the saved messages could not be read"); }
            if (token != null) Listen();
        }
        public void Stop() { stop?.Cancel(); stop = null; }

        /// <summary>Takes the key the owner pasted, after Telegram said it is right.</summary>
        public async Task Connect(string key)
        {
            key = (key ?? "").Trim(); if (!Regex.IsMatch(key, @"^\d{5,}:[A-Za-z0-9_-]{30,}$")) throw new Exception("That does not look like a bot key. BotFather sends it as numbers, a colon, then letters.");
            try { Who(await Call(key, "getMe", null, CancellationToken.None)); }
            catch (Refused e) when (e.Code == 401 || e.Code == 404) { throw new Exception("Telegram does not know this key. Copy it from BotFather again."); }
            catch (Exception e) when (!(e is Refused)) { throw new Exception("Telegram could not be reached. Try again in a moment."); }
            Stop(); string before = token?.Split(':')[0]; Directory.CreateDirectory(Dir); File.WriteAllBytes(KeyFile, ProtectedData.Protect(Encoding.UTF8.GetBytes(key), Salt, DataProtectionScope.CurrentUser));
            if (before != key.Split(':')[0]) store.next = 0; token = key; Log.Write("Telegram: a bot was connected"); Listen(); Tell();
        }
        /// <summary>Forgets the key and the messages kept on this PC. The bot itself stays in Telegram.</summary>
        public void Forget()
        {
            Stop(); GuardsOff(); rights.Clear(); token = null; store = new BotStore(); drafts.Clear(); Name = User = Status = ""; Ok = false;
            foreach (string f in new[] { KeyFile, StoreFile, DraftFile }) if (File.Exists(f)) File.Delete(f); Log.Write("Telegram: the bot was removed from this PC"); Tell();
        }
        public async Task Send(string chat, string text)
        {
            text = (text ?? "").Trim(); var c = Chat(chat); if (token == null || c == null || text == "") return; if (text.Length > 4096) throw new Exception("Telegram takes at most 4,096 characters in one message.");
            try { var m = await Call(token, "sendMessage", new Dictionary<string, object> { ["chat_id"] = chat, ["text"] = text }, CancellationToken.None, 20); Add(m as Dictionary<string, object>, false, true); Save(); Tell(); }
            catch (Refused e) { throw new Exception(e.Code == 403 ? "Not sent: the bot may not write in this chat." : e.Code == 429 ? "Not sent: too many messages. Wait " + e.Wait + " seconds." : "Not sent: " + e.Message); }
            catch (Exception) { throw new Exception("Telegram did not answer, so it is not certain that this was sent. Look in Telegram itself before you send it again: this tab cannot show it."); }
        }
        public void Read(string chat) { var c = Chat(chat); if (c == null || c.unread == 0) return; c.unread = 0; Save(); Tell(); }

        // ---- drafts: an assistant may write {"chat id": "text"} into drafts.json. They are only shown; the owner takes, changes and sends them.
        public string Draft(string chat)
        {
            try
            {
                DateTime t = File.Exists(DraftFile) ? File.GetLastWriteTimeUtc(DraftFile) : DateTime.MinValue;
                if (t != draftTime) { drafts = t == DateTime.MinValue ? new Dictionary<string, string>() : json.Deserialize<Dictionary<string, string>>(File.ReadAllText(DraftFile, Encoding.UTF8)) ?? new Dictionary<string, string>(); draftTime = t; }
            }
            catch (Exception) { }      // half written: the next look gets it
            return chat != null && drafts.TryGetValue(chat, out string s) ? s ?? "" : "";
        }
        public void DropDraft(string chat) { Draft(chat); if (drafts.Remove(chat)) { Write(DraftFile, json.Serialize(drafts)); draftTime = File.GetLastWriteTimeUtc(DraftFile); } }

        // ---- talking to Telegram
        async Task<object> Call(string key, string method, Dictionary<string, object> args, CancellationToken cancel, int seconds = 65)
        {
            using (var limit = CancellationTokenSource.CreateLinkedTokenSource(cancel))
            {
                limit.CancelAfter(seconds * 1000);
                using (var body = new StringContent(json.Serialize(args ?? new Dictionary<string, object>()), Encoding.UTF8, "application/json"))
                using (var r = await http.PostAsync(Api + "/bot" + key + "/" + method, body, limit.Token))
                {
                    Dictionary<string, object> d = null; string s = await r.Content.ReadAsStringAsync(); try { d = json.Deserialize<Dictionary<string, object>>(s); } catch (Exception) { }
                    if (d != null && d.TryGetValue("ok", out object ok) && ok is bool b && b) return d["result"];
                    int wait = d != null && d.TryGetValue("parameters", out object p) && p is Dictionary<string, object> pd && pd.TryGetValue("retry_after", out object ra) ? Convert.ToInt32(ra) : 0;
                    throw new Refused((int)r.StatusCode, (S(d, "description") ?? "error " + (int)r.StatusCode).Replace(key, "(key)"), wait);
                }
            }
        }
        void Who(object o) { var d = o as Dictionary<string, object>; Name = S(d, "first_name") ?? ""; User = S(d, "username") ?? ""; ReadsAll = d != null && d.TryGetValue("can_read_all_group_messages", out object v) && v is bool b && b; if (store.readsAll != ReadsAll) { store.readsAll = ReadsAll; Save(); } }

        async void Listen()
        {
            Stop(); var mine = stop = new CancellationTokenSource(); string key = token; int fails = 0; bool known = false; DateTime asked = DateTime.MinValue;
            while (!mine.IsCancellationRequested)
            {
                int wait = 0;
                try
                {
                    // asked again now and then: the owner may have changed what the bot may read
                    if (!known || DateTime.UtcNow - asked > TimeSpan.FromMinutes(ReadsAll ? 60 : 2)) { Who(await Call(key, "getMe", null, mine.Token, 20)); known = true; asked = DateTime.UtcNow; Say(true, "Connected"); }
                    var got = await Call(key, "getUpdates", new Dictionary<string, object> { ["offset"] = store.next, ["timeout"] = 50, ["allowed_updates"] = new[] { "message", "edited_message", "channel_post", "edited_channel_post", "my_chat_member", "chat_member" } }, mine.Token) as System.Collections.IEnumerable;
                    if (mine.IsCancellationRequested) return; bool any = false;
                    foreach (var u in got.OfType<Dictionary<string, object>>())
                    {
                        any = true; try { Take(u); } catch (Exception e) { Log.Write("Telegram: a message could not be read (" + e.GetType().Name + ")"); }
                        store.next = Math.Max(store.next, Convert.ToInt64(u["update_id"]) + 1);
                    }
                    fails = 0; Say(true, "Connected"); if (any) { Save(); Tell(); }
                    foreach (var u in got.OfType<Dictionary<string, object>>())
                    {
                        if (mine.IsCancellationRequested) return; try { await Guard(u, mine.Token); } catch (Exception e) when (!mine.IsCancellationRequested) { Log.Write("Telegram guard: " + e.GetType().Name); }
                    }
                    try { await SweepUp(mine.Token); } catch (Exception e) when (!mine.IsCancellationRequested) { Log.Write("Telegram guard: " + e.GetType().Name); }
                    foreach (var u in got.OfType<Dictionary<string, object>>()) try { Consider(u); } catch (Exception e) { Log.Write("Telegram answers: " + e.GetType().Name); }
                }
                catch (Exception e)
                {
                    if (mine.IsCancellationRequested) return; var r = e as Refused; wait = Math.Min(60, 3 << Math.Min(5, fails++));
                    if (r?.Code == 401 || r?.Code == 404) { Say(false, "Telegram no longer accepts this key. Remove the bot here and paste a new key."); return; }
                    if (r?.Code == 409) { wait = 30; Say(false, "Another program is reading this bot's messages. Only one can at a time; make a second bot for this window."); }
                    else if (r?.Code == 429) { wait = Math.Max(wait, r.Wait); Say(false, "Telegram asked for a short pause."); }
                    else Say(false, "No connection to Telegram. Trying again.");
                }
                if (wait > 0) try { await Task.Delay(wait * 1000, mine.Token); } catch (OperationCanceledException) { return; }
            }
        }
        void Say(bool ok, string what) { if (Ok == ok && Status == what) return; Ok = ok; Status = what; Log.Write("Telegram: " + what); Tell(); }

        static string S(Dictionary<string, object> d, string k) => d != null && d.TryGetValue(k, out object v) ? v as string : null;
        static Dictionary<string, object> D(Dictionary<string, object> d, string k) => d != null && d.TryGetValue(k, out object v) ? v as Dictionary<string, object> : null;
        static string Person(Dictionary<string, object> d) => d == null ? null : S(d, "title") ?? (S(d, "first_name") + " " + S(d, "last_name")).Trim();
        void Take(Dictionary<string, object> u)
        {
            foreach (string k in new[] { "message", "channel_post" }) if (D(u, k) is Dictionary<string, object> m) Add(m, false, false);
            foreach (string k in new[] { "edited_message", "edited_channel_post" }) if (D(u, k) is Dictionary<string, object> m) Add(m, true, false);
            if (D(u, "my_chat_member") is Dictionary<string, object> me) Room(D(me, "chat"));      // the bot was added somewhere: the chat shows before its first message
        }
        BotChat Room(Dictionary<string, object> d)
        {
            if (d == null) return null; string id = Convert.ToInt64(d["id"]).ToString(); var c = Chat(id);
            if (c == null)
            {
                store.chats.Add(c = new BotChat { id = id });
                if (store.chats.Count > MaxChats) store.chats.Remove(store.chats.Where(x => x != c).OrderBy(x => x.messages.Count == 0 ? 0 : x.messages[x.messages.Count - 1].time).First());
            }
            c.title = Person(d) ?? ""; if (c.title == "") c.title = S(d, "username") ?? "Chat"; c.type = S(d, "type"); return c;
        }
        static readonly string[] Kinds = { "photo", "video", "animation", "sticker", "voice", "audio", "video_note", "document", "poll", "location", "contact", "dice", "story" };
        void Add(Dictionary<string, object> m, bool edited, bool mine)
        {
            var c = Room(D(m, "chat")); if (c == null) return; long id = Convert.ToInt64(m["message_id"]);
            if (m.TryGetValue("migrate_to_chat_id", out object to))      // a group that grew gets a new number: its messages go along
            {
                string was = c.id, now = Convert.ToInt64(to).ToString(); if (was == now) return; var other = Chat(now);
                foreach (var x in c.messages) if (x.id > 0) x.id -= 1000000000000;      // the new chat counts from 1 again, so the old numbers must never match
                if (other != null) { other.messages.InsertRange(0, c.messages); other.unread += c.unread; store.chats.Remove(c); } else c.id = now;
                GuardMoved(was, now); string draft = Draft(was); if (draft != "") { DropDraft(was); drafts[now] = draft; Write(DraftFile, json.Serialize(drafts)); draftTime = File.GetLastWriteTimeUtc(DraftFile); }
                try { Moved?.Invoke(was, now); } catch (Exception e) { Log.Write("Telegram: the panel could not follow a chat (" + e.GetType().Name + ")"); } return;
            }
            string text = S(m, "text") ?? S(m, "caption") ?? "", kind = Kinds.FirstOrDefault(m.ContainsKey);
            if (kind != null) text = ("[" + kind.Replace('_', ' ') + "] " + (kind == "sticker" ? S(D(m, "sticker"), "emoji") : kind == "poll" ? S(D(m, "poll"), "question") : text)).Trim();
            else if (text == "")
            {
                if (m.TryGetValue("new_chat_members", out object n) && n is System.Collections.IEnumerable l) text = "[joined] " + string.Join(", ", l.OfType<Dictionary<string, object>>().Select(Person));
                else if (D(m, "left_chat_member") is Dictionary<string, object> left) text = "[left] " + Person(left); else return;
            }
            var old = c.messages.FirstOrDefault(x => x.id == id); if (old != null) { if (edited) { old.text = text; old.edited = true; } return; }
            c.messages.Add(new BotMessage { id = id, from = mine ? Name : Person(D(m, "sender_chat")) ?? Person(D(m, "from")) ?? c.title, text = text, who = D(m, "from") is Dictionary<string, object> fr && fr.TryGetValue("id", out object fi) ? Convert.ToInt64(fi) : 0, time = Convert.ToInt64(m["date"]), mine = mine, edited = edited });
            c.messages.Sort((a, b) => a.time != b.time ? a.time.CompareTo(b.time) : a.id.CompareTo(b.id)); if (c.messages.Count > Keep) c.messages.RemoveRange(0, c.messages.Count - Keep); if (!mine && !edited) c.unread++;
        }
        void Save() { try { Write(StoreFile, json.Serialize(store)); } catch (Exception e) { Log.Write("Telegram: the messages could not be saved: " + e.Message); } }
        static void Write(string file, string text) { Directory.CreateDirectory(Dir); string tmp = file + ".tmp"; File.WriteAllText(tmp, text, new UTF8Encoding(false)); if (File.Exists(file)) File.Replace(tmp, file, null); else File.Move(tmp, file); }
    }

    /// <summary>
    /// Telegram as a panel of the wallpaper: no frame, not in the taskbar, and behind every other window unless it is being
    /// used. It is still a window of its own, because what lies behind the icons never gets the keyboard. Two tabs: the
    /// owner's own account, which is Telegram's own web page (the app sees neither the sign-in nor the chats), and the bot,
    /// drawn by ui\telegram.html.
    /// </summary>
    public class TelegramWindow : Form
    {
        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int n);
        [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr p);
        [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a, uint b, bool on);
        [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
        const string Web = "https://web.telegram.org/", Ui = "https://app.vault/"; static readonly Color Dark = Color.FromArgb(20, 23, 30);
        // Telegram's own dark look in the wallpaper's colours: style only, and only on top of its dark theme
        const string Look = "(()=>{const s=new CSSStyleSheet();s.replaceSync('html.theme-dark{--color-background:#14171e!important;--theme-background-color:#0f1116!important;--color-background-secondary:#101218!important;--color-borders:#262933!important}html.theme-dark body{background:#14171e!important}');document.adoptedStyleSheets=[...document.adoptedStyleSheets,s]})()";
        static readonly bool Test = Environment.GetEnvironmentVariable("VAULT_APP_DIR") != null && Environment.GetEnvironmentVariable("VAULT_TELEGRAM_API") != null;      // a test stays off the screen and leaves the keyboard alone
        readonly App app; readonly TelegramBot bot; readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength = int.MaxValue };
        readonly WebView2 shell = new WebView2 { DefaultBackgroundColor = Dark }, mine = new WebView2 { Visible = false, DefaultBackgroundColor = Dark };
        readonly System.Windows.Forms.Timer watch = new System.Windows.Forms.Timer { Interval = 300 }; IntPtr before;
        string chat, last = "", start = ""; bool ready, leaving, opening, placing, paused;
        public TelegramWindow(App app, TelegramBot bot)
        {
            this.app = app; this.bot = bot; Text = "Telegram"; Icon = App.Icon; BackColor = Dark; AutoScaleMode = AutoScaleMode.None; StartPosition = FormStartPosition.Manual; FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false;
            Controls.Add(mine); Controls.Add(shell); mine.BringToFront(); int round = 2, edge = 0x00493C36; DwmSetWindowAttribute(Handle, 33, ref round, 4); DwmSetWindowAttribute(Handle, 34, ref edge, 4); Place();
            Load += async (o, e) => { try { await Open(); } catch (Exception x) { Log.Write("Telegram panel: " + x.Message); MessageBox.Show("This needs the Microsoft Edge WebView2 Runtime.\n\n" + x.Message, "Telegram"); } };
            Resize += (o, e) => Fit(); ResizeEnd += (o, e) => { float k = Native.Scale(Handle); app.Config.telegramWindow = (int)(Width / k) + "," + (int)(Height / k); app.Config.Save(); Place(); };
            Deactivate += (o, e) => Back(); bot.Moved += Follow; watch.Tick += (o, e) => Watch(); bot.Changed += Push;
        }
        protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= 0x80; return p; } }      // not in Alt+Tab
        /// <summary>In the middle, right above the buttons. A drag on the edge changes only the size.</summary>
        public void Place()
        {
            if (placing) return; placing = true; Rectangle s = Screen.PrimaryScreen.Bounds; if (Test) s.Offset(-20000, 0); Location = new Point(s.Left + s.Width / 4, s.Top + s.Height / 4); float k = Native.Scale(Handle);
            var p = (app.Config.telegramWindow ?? "").Split(',').Select(x => int.TryParse(x, out int n) ? n : 0).ToArray(); if (p.Length != 2) p = new[] { 940, 700 };      // in the page's pixels
            int w = Math.Max((int)(420 * k), Math.Min((int)(p[0] * k), s.Width - (int)(40 * k))), h = Math.Max((int)(360 * k), Math.Min((int)(p[1] * k), s.Height - (int)(130 * k)));
            Bounds = new Rectangle(s.Left + (s.Width - w) / 2, s.Bottom - h - (int)(84 * k), w, h); placing = false; Fit();
        }
        void Follow(string was, string now) { if (chat == was) chat = now; Post(new { moved = was, to = now }); }
        /// <summary>The browser behind it ended: this panel is of no use any more, the next press makes a new one.</summary>
        public event Action Broken;
        bool dead;
        void Died() { if (dead) return; dead = true; ready = false; Log.Write("Telegram panel: the browser part stopped"); PageView.Lost(); Broken?.Invoke(); }
        int Rim => (int)(4 * Native.Scale(Handle));
        void Fit()
        {
            int r = Rim, strip = (int)Math.Ceiling(46 * Native.Scale(Handle)); var all = new Rectangle(r, r, Math.Max(1, ClientSize.Width - 2 * r), Math.Max(1, ClientSize.Height - 2 * r));
            shell.Bounds = all; mine.Bounds = new Rectangle(all.X, all.Y + strip, all.Width, Math.Max(1, all.Height - strip));
        }
        protected override void WndProc(ref Message m)
        {
            base.WndProc(ref m); if (m.Msg != 0x84) return;      // the rim: where the size is dragged
            var p = PointToClient(new Point((short)(m.LParam.ToInt64() & 0xFFFF), (short)((m.LParam.ToInt64() >> 16) & 0xFFFF))); int c = 4 * Rim; bool l = p.X < c, r = p.X >= ClientSize.Width - c, t = p.Y < Rim;
            m.Result = (IntPtr)(t || p.Y < c && (p.X < Rim || p.X >= ClientSize.Width - Rim) ? (l ? 13 : r ? 14 : 12) : p.X < Rim ? 10 : p.X >= ClientSize.Width - Rim ? 11 : 1);
        }
        /// <summary>Behind the other windows again, as part of the wallpaper.</summary>
        void Back() { watch.Stop(); if (Visible && !leaving) Native.SetWindowPos(Handle, (IntPtr)1, 0, 0, 0, 0, 0x0013); }
        protected override void OnFormClosing(FormClosingEventArgs e) { if (!leaving && e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Away(); } else { bot.Changed -= Push; bot.Moved -= Follow; } base.OnFormClosing(e); }
        public void End() { leaving = true; watch.Dispose(); Close(); Dispose(); }

        /// <summary>Windows may keep the keyboard from the panel; then nothing says when another window is taken, so it is looked for.</summary>
        void Watch() { IntPtr f = Native.GetForegroundWindow(); if (f == Handle || f == before || f == IntPtr.Zero) return; string c = Native.Class(f); if (c == "Progman" || c == "WorkerW" || c == "Shell_TrayWnd") { before = f; return; } Back(); }
        void Take()
        {
            before = Native.GetForegroundWindow(); uint me = GetCurrentThreadId(), other = GetWindowThreadProcessId(before, IntPtr.Zero); bool joined = other != 0 && other != me && AttachThreadInput(me, other, true);
            try { TopMost = true; TopMost = false; Activate(); SetForegroundWindow(Handle); } finally { if (joined) AttachThreadInput(me, other, false); }
            watch.Start();
        }
        /// <summary>The button: shows the panel, brings it out from behind other windows, or puts it away when it is there to see.</summary>
        public void Toggle() { if (Visible && OnTop()) Away(); else Front(); }
        bool OnTop()
        {
            int seen = 0; foreach (int x in new[] { 1, 2, 3 }) foreach (int y in new[] { 1, 2, 3 })
                if (Native.GetAncestor(Native.WindowFromPoint(new Native.POINT { X = Left + Width * x / 4, Y = Top + Height * y / 4 }), 2) == Handle) seen++;
            return seen >= 7;
        }
        protected override bool ShowWithoutActivation => Test;
        public void Front() { Place(); if (!Visible) Show(); if (!Test) Take(); ShowTab(); app.Badge(); }
        public void Away() { if (!Visible) return; watch.Stop(); Hide(); mine.Visible = false; Rest(); app.Badge(); }
        /// <summary>A program fills the screen: Telegram's page rests too.</summary>
        public void Pause(bool on) { paused = on; if (on) { mine.Visible = false; Rest(); } else if (Visible) ShowTab(); }
        async void Rest() { try { if (mine.CoreWebView2 != null && !mine.Visible) await mine.CoreWebView2.TrySuspendAsync(); } catch (Exception) { } }      // no work while nobody looks

        async Task Open()
        {
            await shell.EnsureCoreWebView2Async(await PageView.Env()); var w = shell.CoreWebView2; Plain(w);
            w.SetVirtualHostNameToFolderMapping("app.vault", Path.Combine(Installer.Here, "ui"), CoreWebView2HostResourceAccessKind.Deny);
            w.NavigationStarting += (o, e) => { if (!e.Uri.StartsWith(Ui)) { e.Cancel = true; PageView.Outside(e.Uri); } }; w.NewWindowRequested += (o, e) => { e.Handled = true; PageView.Outside(e.Uri); };
            w.WebMessageReceived += async (o, e) => { if (!e.Source.StartsWith(Ui)) return; try { await Do(json.Deserialize<Dictionary<string, string>>(e.WebMessageAsJson)); } catch (Exception x) { Post(new { error = x.Message }); } };
            w.ProcessFailed += (o, e) => { if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.BrowserProcessExited) Died(); else if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.RenderProcessExited) { ready = false; BeginInvoke((Action)(() => w.Reload())); } };
            w.Navigate(Ui + "telegram.html");
        }
        static void Plain(CoreWebView2 w) { w.Settings.IsStatusBarEnabled = false; w.Settings.AreDevToolsEnabled = Program.Debug; w.Settings.IsGeneralAutofillEnabled = w.Settings.IsPasswordAutosaveEnabled = false; }
        async void ShowTab()
        {
            bool own = app.Config.telegramTab != "bot"; if (!own) { mine.Visible = false; Rest(); return; } if (!Visible || paused) return;
            try
            {
                if (mine.CoreWebView2 == null)
                {
                    if (opening) return; opening = true; mine.Visible = true; var env = await PageView.Env(); var opt = env.CreateCoreWebView2ControllerOptions(); opt.ProfileName = "telegram";      // a sign-in of its own, kept on this PC
                    await mine.EnsureCoreWebView2Async(env, opt); var w = mine.CoreWebView2; Plain(w); w.Profile.PreferredColorScheme = CoreWebView2PreferredColorScheme.Dark;
                    w.NavigationStarting += (o, e) => { if (!e.Uri.StartsWith(Web)) { e.Cancel = true; PageView.Outside(e.Uri); } }; w.NewWindowRequested += (o, e) => { e.Handled = true; PageView.Outside(e.Uri); };
                    w.NavigationCompleted += (o, e) => { if (!e.IsSuccess && e.WebErrorStatus != CoreWebView2WebErrorStatus.OperationCanceled) { Log.Write("Telegram's page did not load: " + e.WebErrorStatus); mine.Visible = false; Post(new { webError = true }); } };
                    w.ProcessFailed += (o, e) => { if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.BrowserProcessExited) Died(); else if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.RenderProcessExited) BeginInvoke((Action)(() => w.Reload())); };
                    await w.AddScriptToExecuteOnDocumentCreatedAsync(Look); w.Navigate(Web + "a/" + start); start = ""; opening = false;
                }
                mine.Visible = Visible && !paused && app.Config.telegramTab != "bot"; if (mine.Visible) { if (mine.CoreWebView2.IsSuspended) mine.CoreWebView2.Resume(); if (Native.GetForegroundWindow() == Handle) mine.Focus(); } else Rest();
            }
            catch (Exception e) { opening = false; mine.Visible = false; Log.Write("Telegram's page: " + e.Message); Post(new { webError = true }); }
        }

        void Post(object o) { if (ready && !IsDisposed) shell.CoreWebView2.PostWebMessageAsJson(json.Serialize(o)); }
        /// <summary>What the bot tab shows, whenever that changed.</summary>
        public void Push()
        {
            if (!ready || IsDisposed) return; if (chat == null || bot.Chat(chat) == null) chat = bot.Chats.FirstOrDefault()?.id; bool look = Visible && app.Config.telegramTab == "bot" && Native.GetForegroundWindow() == Handle;
            if (look && chat != null && bot.Chat(chat).unread > 0) { bot.Read(chat); return; }      // Read pushes again
            string s = json.Serialize(new
            {
                state = new
                {
                    tab = app.Config.telegramTab == "bot" ? "bot" : "mine", set = bot.Set, name = bot.Name, user = bot.User, status = bot.Status, ok = bot.Ok, readsAll = bot.ReadsAll, unread = bot.Unread, open = chat, draft = bot.Draft(chat), guard = bot.Guards(chat), assistant = bot.Assisted(chat), model = bot.AnswerModel, perDay = bot.AnswersPerDay, used = bot.AnswersToday, canDelete = bot.Chat(chat)?.canDelete == true,
                    chats = bot.Chats.Select(c => new { c.id, c.title, c.type, c.unread, last = c.messages.LastOrDefault()?.text ?? "", time = c.messages.LastOrDefault()?.time ?? 0 }).ToArray(), messages = bot.Chat(chat)?.messages
                }
            });
            if (s == last) return; last = s; shell.CoreWebView2.PostWebMessageAsJson(s);
        }
        async Task Do(Dictionary<string, string> m)
        {
            string V(string k) => m.TryGetValue(k, out string v) ? v ?? "" : "";
            switch (V("do"))
            {
                case "ready": ready = true; last = ""; ShowTab(); break;
                case "tab": app.Config.telegramTab = V("to") == "bot" ? "bot" : "mine"; app.Config.Save(); ShowTab(); break;
                case "again": if (mine.CoreWebView2 != null) mine.CoreWebView2.Navigate(Web + "a/"); ShowTab(); break;
                case "key": await bot.Connect(V("key")); Post(new { done = "key" }); break;
                case "hide": Away(); return;
                case "forget": bot.Forget(); break;
                case "open": chat = V("chat"); bot.Read(chat); break;
                case "guard": bot.SetGuard(V("chat"), V("on") == "true"); break;
                case "assistant": bot.SetAssistant(V("chat"), V("on") == "true"); break;
                case "answers": bot.SetAnswers(V("model"), V("perDay")); break;
                case "dropDraft": bot.DropDraft(V("chat")); break;
                case "botfather":      // in the owner's own tab, where they are signed in
                    app.Config.telegramTab = "mine"; app.Config.Save(); start = "#?tgaddr=" + Uri.EscapeDataString("tg://resolve?domain=BotFather");
                    if (mine.CoreWebView2 != null) mine.CoreWebView2.Navigate(Web + "a/?b=" + DateTime.Now.Ticks + start); ShowTab(); break;
                case "send": try { await bot.Send(V("chat"), V("text")); Post(new { sent = V("chat") }); } catch (Exception e) { Post(new { error = e.Message, notSent = true }); } break;
            }
            Push();
        }
    }
}
