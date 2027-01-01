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
    public class BotMessage { public long id { get; set; } public string from { get; set; } public string text { get; set; } public long time { get; set; } public bool mine { get; set; } public bool edited { get; set; } }
    public class BotChat { public string id { get; set; } public string title { get; set; } public string type { get; set; } public int unread { get; set; } public List<BotMessage> messages { get; set; } = new List<BotMessage>(); }
    public class BotStore { public long next { get; set; } public List<BotChat> chats { get; set; } = new List<BotChat>(); }

    /// <summary>
    /// The owner's own Telegram bot. Its key (token) is kept encrypted for this Windows account and never logged or shown.
    /// It reads by asking Telegram for news; it writes only from Send, which only the owner's press in the window calls.
    /// Everything here runs on the app's own thread, so nothing needs a lock.
    /// </summary>
    public class TelegramBot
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
            if (before != key.Split(':')[0]) store.next = 0; token = key; Log.Write("Telegram: a bot was connected"); Listen(); Changed?.Invoke();
        }
        /// <summary>Forgets the key and the messages kept on this PC. The bot itself stays in Telegram.</summary>
        public void Forget()
        {
            Stop(); token = null; store = new BotStore(); drafts.Clear(); Name = User = Status = ""; Ok = false;
            foreach (string f in new[] { KeyFile, StoreFile, DraftFile }) if (File.Exists(f)) File.Delete(f); Log.Write("Telegram: the bot was removed from this PC"); Changed?.Invoke();
        }
        public async Task Send(string chat, string text)
        {
            text = (text ?? "").Trim(); var c = Chat(chat); if (token == null || c == null || text == "") return; if (text.Length > 4096) throw new Exception("Telegram takes at most 4,096 characters in one message.");
            try { var m = await Call(token, "sendMessage", new Dictionary<string, object> { ["chat_id"] = chat, ["text"] = text }, CancellationToken.None, 20); Add(m as Dictionary<string, object>, false, true); Save(); Changed?.Invoke(); }
            catch (Refused e) { throw new Exception(e.Code == 403 ? "Not sent: the bot may not write in this chat." : e.Code == 429 ? "Not sent: too many messages. Wait " + e.Wait + " seconds." : "Not sent: " + e.Message); }
            catch (Exception) { throw new Exception("Telegram did not answer, so it is not certain that this was sent. Look in the chat before you send it again."); }
        }
        public void Read(string chat) { var c = Chat(chat); if (c == null || c.unread == 0) return; c.unread = 0; Save(); Changed?.Invoke(); }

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
        void Who(object o) { var d = o as Dictionary<string, object>; Name = S(d, "first_name") ?? ""; User = S(d, "username") ?? ""; ReadsAll = d != null && d.TryGetValue("can_read_all_group_messages", out object v) && v is bool b && b; }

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
                    var got = await Call(key, "getUpdates", new Dictionary<string, object> { ["offset"] = store.next, ["timeout"] = 50, ["allowed_updates"] = new[] { "message", "edited_message", "channel_post", "edited_channel_post", "my_chat_member" } }, mine.Token) as System.Collections.IEnumerable;
                    if (mine.IsCancellationRequested) return; bool any = false;
                    foreach (var u in got.OfType<Dictionary<string, object>>())
                    {
                        any = true; try { Take(u); } catch (Exception e) { Log.Write("Telegram: a message could not be read (" + e.GetType().Name + ")"); }
                        store.next = Math.Max(store.next, Convert.ToInt64(u["update_id"]) + 1);
                    }
                    fails = 0; Say(true, "Connected"); if (any) { Save(); Changed?.Invoke(); }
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
        void Say(bool ok, string what) { if (Ok == ok && Status == what) return; Ok = ok; Status = what; Log.Write("Telegram: " + what); Changed?.Invoke(); }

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
                string now = Convert.ToInt64(to).ToString(); var other = Chat(now); if (other != null) { other.messages.InsertRange(0, c.messages); other.unread += c.unread; store.chats.Remove(c); } else c.id = now; return;
            }
            string text = S(m, "text") ?? S(m, "caption") ?? "", kind = Kinds.FirstOrDefault(m.ContainsKey);
            if (kind != null) text = ("[" + kind.Replace('_', ' ') + "] " + (kind == "sticker" ? S(D(m, "sticker"), "emoji") : kind == "poll" ? S(D(m, "poll"), "question") : text)).Trim();
            else if (text == "")
            {
                if (m.TryGetValue("new_chat_members", out object n) && n is System.Collections.IEnumerable l) text = "[joined] " + string.Join(", ", l.OfType<Dictionary<string, object>>().Select(Person));
                else if (D(m, "left_chat_member") is Dictionary<string, object> left) text = "[left] " + Person(left); else return;
            }
            var old = c.messages.FirstOrDefault(x => x.id == id); if (old != null) { if (edited) { old.text = text; old.edited = true; } return; }
            c.messages.Add(new BotMessage { id = id, from = mine ? Name : Person(D(m, "sender_chat")) ?? Person(D(m, "from")) ?? c.title, text = text, time = Convert.ToInt64(m["date"]), mine = mine, edited = edited });
            c.messages.Sort((a, b) => a.time != b.time ? a.time.CompareTo(b.time) : a.id.CompareTo(b.id)); if (c.messages.Count > Keep) c.messages.RemoveRange(0, c.messages.Count - Keep); if (!mine && !edited) c.unread++;
        }
        void Save() { try { Write(StoreFile, json.Serialize(store)); } catch (Exception e) { Log.Write("Telegram: the messages could not be saved: " + e.Message); } }
        static void Write(string file, string text) { Directory.CreateDirectory(Dir); string tmp = file + ".tmp"; File.WriteAllText(tmp, text, new UTF8Encoding(false)); if (File.Exists(file)) File.Replace(tmp, file, null); else File.Move(tmp, file); }
    }

    /// <summary>
    /// Telegram in an ordinary window, so that it gets the keyboard. Two tabs: the owner's own account, which is Telegram's
    /// own web page (the app sees neither the sign-in nor the chats), and the bot, drawn by ui\telegram.html.
    /// </summary>
    public class TelegramWindow : Form
    {
        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int n);
        [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
        const string Web = "https://web.telegram.org/", Ui = "https://app.vault/"; static readonly Color Dark = Color.FromArgb(14, 15, 19);
        readonly App app; readonly TelegramBot bot; readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength = int.MaxValue };
        readonly WebView2 shell = new WebView2 { Dock = DockStyle.Fill, DefaultBackgroundColor = Dark }, mine = new WebView2 { Visible = false, DefaultBackgroundColor = Dark };
        string chat, last = ""; bool ready, leaving, opening;
        public TelegramWindow(App app, TelegramBot bot)
        {
            this.app = app; this.bot = bot; Text = "Telegram"; Icon = App.Icon; BackColor = Dark; AutoScaleMode = AutoScaleMode.None; StartPosition = FormStartPosition.Manual; KeyPreview = true;
            float k = Native.Scale(Handle); int strip = (int)(46 * k); MinimumSize = new Size((int)(400 * k), (int)(380 * k)); Rectangle a = Screen.PrimaryScreen.WorkingArea, r = default;
            var p = (app.Config.telegramWindow ?? "").Split(',').Select(s => int.TryParse(s, out int n) ? n : -99999).ToArray();
            if (p.Length == 4 && p[2] >= MinimumSize.Width && p[3] >= MinimumSize.Height) r = new Rectangle(p[0], p[1], p[2], p[3]);
            if (r.IsEmpty || !Screen.AllScreens.Any(s => s.WorkingArea.IntersectsWith(new Rectangle(r.X + 60, r.Y, Math.Max(1, r.Width - 120), strip))))
            {
                int w = Math.Min((int)(940 * k), a.Width - 40), h = Math.Min((int)(700 * k), a.Height - (int)(130 * k)); r = new Rectangle(a.Left + (a.Width - w) / 2, a.Bottom - h - (int)(95 * k), w, h);      // above the buttons
            }
            Bounds = r; Controls.Add(mine); Controls.Add(shell); mine.BringToFront(); int dark = 1; DwmSetWindowAttribute(Handle, 20, ref dark, 4); Fit();
            Load += async (o, e) => { try { await Open(); } catch (Exception x) { Log.Write("Telegram window: " + x.Message); MessageBox.Show(this, "This needs the Microsoft Edge WebView2 Runtime.\n\n" + x.Message, "Telegram"); } };
            Resize += (o, e) => Fit(); Move += (o, e) => Fit(); bot.Changed += Push;
        }
        void Fit() { int strip = (int)Math.Ceiling(46 * Native.Scale(Handle)); mine.Bounds = new Rectangle(0, strip, ClientSize.Width, Math.Max(1, ClientSize.Height - strip)); }
        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            Remember(); if (!leaving && e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Away(); } else bot.Changed -= Push; base.OnFormClosing(e);
        }
        void Remember() { if (WindowState != FormWindowState.Normal) return; string s = Left + "," + Top + "," + Width + "," + Height; if (s != app.Config.telegramWindow) { app.Config.telegramWindow = s; app.Config.Save(); } }
        public void End() { leaving = true; Close(); Dispose(); }

        /// <summary>The button: shows the window, brings it to the front, or puts it away when it is already there to see.</summary>
        public void Toggle() { if (Visible && WindowState != FormWindowState.Minimized && OnTop()) { Remember(); Away(); } else Front(); }
        bool OnTop()
        {
            int seen = 0; foreach (int x in new[] { 1, 2, 3 }) foreach (int y in new[] { 1, 2, 3 })
                if (Native.GetAncestor(Native.WindowFromPoint(new Native.POINT { X = Left + Width * x / 4, Y = Top + Height * y / 4 }), 2) == Handle) seen++;
            return seen >= 7;
        }
        public void Front()
        {
            if (!Visible) Show(); if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
            TopMost = true; TopMost = false; Activate(); SetForegroundWindow(Handle); ShowTab();
        }
        void Away() { Hide(); mine.Visible = false; Rest(); }
        async void Rest() { try { if (mine.CoreWebView2 != null && !mine.Visible) await mine.CoreWebView2.TrySuspendAsync(); } catch (Exception) { } }      // no work while nobody looks

        async Task Open()
        {
            await shell.EnsureCoreWebView2Async(await PageView.Env()); var w = shell.CoreWebView2; Plain(w);
            w.SetVirtualHostNameToFolderMapping("app.vault", Path.Combine(Installer.Here, "ui"), CoreWebView2HostResourceAccessKind.Deny);
            w.NavigationStarting += (o, e) => { if (!e.Uri.StartsWith(Ui)) { e.Cancel = true; PageView.Outside(e.Uri); } }; w.NewWindowRequested += (o, e) => { e.Handled = true; PageView.Outside(e.Uri); };
            w.WebMessageReceived += async (o, e) => { if (!e.Source.StartsWith(Ui)) return; try { await Do(json.Deserialize<Dictionary<string, string>>(e.WebMessageAsJson)); } catch (Exception x) { Post(new { error = x.Message }); } };
            w.Navigate(Ui + "telegram.html");
        }
        static void Plain(CoreWebView2 w) { w.Settings.IsStatusBarEnabled = false; w.Settings.AreDevToolsEnabled = Program.Debug; w.Settings.IsGeneralAutofillEnabled = w.Settings.IsPasswordAutosaveEnabled = false; }
        async void ShowTab()
        {
            bool own = app.Config.telegramTab != "bot"; if (!own) { mine.Visible = false; Rest(); return; } if (!Visible) return;
            try
            {
                if (mine.CoreWebView2 == null)
                {
                    if (opening) return; opening = true; mine.Visible = true; var env = await PageView.Env(); var opt = env.CreateCoreWebView2ControllerOptions(); opt.ProfileName = "telegram";      // a sign-in of its own, kept on this PC
                    await mine.EnsureCoreWebView2Async(env, opt); var w = mine.CoreWebView2; Plain(w); w.Profile.PreferredColorScheme = CoreWebView2PreferredColorScheme.Dark;
                    w.NavigationStarting += (o, e) => { if (!e.Uri.StartsWith(Web)) { e.Cancel = true; PageView.Outside(e.Uri); } }; w.NewWindowRequested += (o, e) => { e.Handled = true; PageView.Outside(e.Uri); };
                    w.NavigationCompleted += (o, e) => { if (!e.IsSuccess && e.WebErrorStatus != CoreWebView2WebErrorStatus.OperationCanceled) { Log.Write("Telegram's page did not load: " + e.WebErrorStatus); mine.Visible = false; Post(new { webError = true }); } };
                    w.ProcessFailed += (o, e) => { if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.RenderProcessExited) BeginInvoke((Action)(() => w.Reload())); };
                    w.Navigate(Web + "a/"); opening = false;
                }
                mine.Visible = Visible && app.Config.telegramTab != "bot"; if (mine.Visible) { if (mine.CoreWebView2.IsSuspended) mine.CoreWebView2.Resume(); mine.Focus(); } else Rest();
            }
            catch (Exception e) { opening = false; mine.Visible = false; Log.Write("Telegram's page: " + e.Message); Post(new { webError = true }); }
        }

        void Post(object o) { if (ready && !IsDisposed) shell.CoreWebView2.PostWebMessageAsJson(json.Serialize(o)); }
        /// <summary>What the bot tab shows, whenever that changed.</summary>
        public void Push()
        {
            if (!ready || IsDisposed) return; if (chat == null || bot.Chat(chat) == null) chat = bot.Chats.FirstOrDefault()?.id; bool look = Visible && app.Config.telegramTab == "bot" && WindowState != FormWindowState.Minimized && Native.GetForegroundWindow() == Handle;
            if (look && chat != null && bot.Chat(chat).unread > 0) { bot.Read(chat); return; }      // Read pushes again
            string s = json.Serialize(new
            {
                state = new
                {
                    tab = app.Config.telegramTab == "bot" ? "bot" : "mine", set = bot.Set, name = bot.Name, user = bot.User, status = bot.Status, ok = bot.Ok, readsAll = bot.ReadsAll, unread = bot.Unread, open = chat, draft = bot.Draft(chat),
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
                case "forget": bot.Forget(); break;
                case "open": chat = V("chat"); bot.Read(chat); break;
                case "dropDraft": bot.DropDraft(V("chat")); break;
                case "botfather": PageView.Outside("https://t.me/BotFather"); break;
                case "send": try { await bot.Send(V("chat"), V("text")); Post(new { sent = V("chat") }); } catch (Exception e) { Post(new { error = e.Message, notSent = true }); } break;
            }
            Push();
        }
    }
}
