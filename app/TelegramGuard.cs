using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace VaultWallpaper
{
    /// <summary>test: the group's admins are treated like everybody else, to try it out.</summary>
    public class GuardChat { public bool on { get; set; } public bool test { get; set; } public bool greeted { get; set; } }
    /// <summary>telegram\guard.json. Every text is the owner's; an empty one is not sent.</summary>
    public class GuardSettings
    {
        public Dictionary<string, GuardChat> chats { get; set; } = new Dictionary<string, GuardChat>();
        /// <summary>Links anybody may send: "example.com" or "example.com/page".</summary>
        public List<string> allow { get; set; } = new List<string>();
        /// <summary>The project's own coin addresses; with at least one here, another pump address is removed.</summary>
        public List<string> addresses { get; set; } = new List<string>();
        public string hello { get; set; } = ""; public string welcome { get; set; } = ""; public string seller { get; set; } = "";
        public Dictionary<string, string> commands { get; set; } = new Dictionary<string, string>();
    }

    /// <summary>
    /// The guard: in the groups where the owner switched it on, the bot acts by itself. It removes spam, answers commands,
    /// welcomes people and sends sellers to private messages. Fixed rules only; nothing a stranger writes can change them.
    /// It works while this app runs.
    /// </summary>
    public partial class TelegramBot
    {
        static string GuardFile => Path.Combine(Dir, "guard.json");
        class Rights { public DateTime At; public HashSet<long> Staff = new HashSet<long>(); public bool Delete, Restrict; }
        readonly Dictionary<string, Rights> rights = new Dictionary<string, Rights>(); readonly Dictionary<string, List<DateTime>> times = new Dictionary<string, List<DateTime>>();
        GuardSettings guard = new GuardSettings(); DateTime guardTime; bool guarding;

        GuardSettings Settings()
        {
            try { DateTime t = File.Exists(GuardFile) ? File.GetLastWriteTimeUtc(GuardFile) : DateTime.MinValue; if (t != guardTime) { guard = t == DateTime.MinValue ? new GuardSettings() : json.Deserialize<GuardSettings>(File.ReadAllText(GuardFile, Encoding.UTF8)) ?? guard; guardTime = t; } }
            catch (Exception) { }      // half written or a slip in it: the last good one stays
            return guard;
        }
        void SaveGuard() { Write(GuardFile, json.Serialize(guard)); guardTime = File.GetLastWriteTimeUtc(GuardFile); }
        GuardChat Watched(string chat) => chat != null && Settings().chats != null && guard.chats.TryGetValue(chat, out GuardChat g) && g != null && g.on ? g : null;
        public bool Guards(string chat) => Watched(chat) != null;
        public void SetGuard(string chat, bool on)
        {
            var c = Chat(chat); if (c == null || c.type != "group" && c.type != "supergroup") return; Settings(); if (guard.chats == null) guard.chats = new Dictionary<string, GuardChat>();
            if (!guard.chats.TryGetValue(chat, out GuardChat g) || g == null) guard.chats[chat] = g = new GuardChat(); g.on = on; SaveGuard(); rights.Remove(chat); Log.Write("Telegram: the guard was switched " + (on ? "on" : "off") + " for a group"); Tell(); GuardTick();
        }
        void GuardsOff() { Settings(); if (guard.chats == null || guard.chats.Count == 0) return; guard.chats.Clear(); SaveGuard(); }
        void GuardMoved(string was, string now) { Settings(); if (guard.chats != null && guard.chats.TryGetValue(was, out GuardChat g)) { guard.chats.Remove(was); guard.chats[now] = g; SaveGuard(); } rights.Remove(was); }

        /// <summary>Says hello once in a group where the guard is new, and keeps an eye on what the bot may do there.</summary>
        public async void GuardTick()
        {
            if (guarding || token == null || !Ok || stop == null) return; guarding = true; var cancel = stop.Token;
            try
            {
                foreach (var c in store.chats.ToArray())
                {
                    var g = Watched(c.id); if (g == null) continue; await May(c.id, cancel);
                    if (!g.greeted) { g.greeted = true; SaveGuard(); await Answer(c.id, guard.hello, 0, cancel); }
                }
            }
            catch (Exception e) { if (!cancel.IsCancellationRequested) Log.Write("Telegram guard: " + e.GetType().Name); }
            finally { guarding = false; }
        }

        async Task<Rights> May(string chat, CancellationToken cancel)
        {
            if (rights.TryGetValue(chat, out Rights r) && DateTime.UtcNow - r.At < TimeSpan.FromMinutes(5)) return r;
            var old = r; r = new Rights { At = DateTime.UtcNow }; rights[chat] = r; long me = long.Parse(token.Split(':')[0]);
            try
            {
                foreach (var a in (await Call(token, "getChatAdministrators", new Dictionary<string, object> { ["chat_id"] = chat }, cancel, 15) as System.Collections.IEnumerable).OfType<Dictionary<string, object>>())
                {
                    long id = Convert.ToInt64(D(a, "user")["id"]); r.Staff.Add(id); if (id == me) { r.Delete = Yes(a, "can_delete_messages"); r.Restrict = Yes(a, "can_restrict_members"); }
                }
            }
            catch (Exception e) when (!cancel.IsCancellationRequested) { if (old != null) { r.Staff = old.Staff; r.Delete = old.Delete; r.Restrict = old.Restrict; } else { rights.Remove(chat); throw new Exception("rights unknown", e); } }      // never take an admin for a stranger
            var c = Chat(chat); if (c != null && c.canDelete != r.Delete) { c.canDelete = r.Delete; Save(); Tell(); }
            return r;
        }
        static bool Yes(Dictionary<string, object> d, string k) => d.TryGetValue(k, out object v) && v is bool b && b;
        /// <summary>At most so many in so many seconds.</summary>
        bool Room(string what, int many, int seconds)
        {
            if (!times.TryGetValue(what, out var l)) { if (times.Count > 2000) times.Clear(); times[what] = l = new List<DateTime>(); }
            l.RemoveAll(t => DateTime.UtcNow - t > TimeSpan.FromSeconds(seconds)); if (l.Count >= many) return false; l.Add(DateTime.UtcNow); return true;
        }
        async Task Answer(string chat, string text, long to, CancellationToken cancel)
        {
            if (string.IsNullOrWhiteSpace(text) || !Room("say " + chat, 15, 60)) return;      // Telegram allows a bot 20 a minute in a group
            var a = new Dictionary<string, object> { ["chat_id"] = chat, ["text"] = text.Length > 4096 ? text.Substring(0, 4096) : text, ["link_preview_options"] = new Dictionary<string, object> { ["is_disabled"] = true } };
            if (to != 0) a["reply_parameters"] = new Dictionary<string, object> { ["message_id"] = to, ["allow_sending_without_reply"] = true };
            try { Add(await Call(token, "sendMessage", a, cancel, 15) as Dictionary<string, object>, false, true); Save(); Tell(); } catch (Refused e) { Log.Write("Telegram guard: an answer was refused (" + e.Code + ")"); }
        }

        async Task Guard(Dictionary<string, object> u, CancellationToken cancel)
        {
            if (D(u, "my_chat_member") is Dictionary<string, object> mm) { string at = Convert.ToInt64(D(mm, "chat")["id"]).ToString(); rights.Remove(at); if (Guards(at)) await May(at, cancel); return; }      // made an admin, or no longer
            bool edited = D(u, "message") == null; var m = D(u, "message") ?? D(u, "edited_message"); if (m == null || m.ContainsKey("migrate_to_chat_id") || m.ContainsKey("migrate_from_chat_id")) return;
            string chat = Convert.ToInt64(D(m, "chat")["id"]).ToString(); var g = Watched(chat); if (g == null) return; long id = Convert.ToInt64(m["message_id"]);
            bool fresh = DateTimeOffset.UtcNow.ToUnixTimeSeconds() - Convert.ToInt64(m["date"]) < 300;      // after a night off it still removes, but does not answer old messages
            if (m.TryGetValue("new_chat_members", out object n) && n is System.Collections.IEnumerable l)
            {
                var who = l.OfType<Dictionary<string, object>>().Where(x => !Yes(x, "is_bot")).ToArray(); if (who.Length == 0 || !fresh || !Room("welcome " + chat, 1, 10)) return;
                string first = (S(who[0], "first_name") ?? "").Trim(); bool plain = who.Length == 1 && Regex.IsMatch(first, @"^[\p{L}\p{N} '-]{1,24}$");      // a name can be an advertisement: only a plain one is repeated
                await Answer(chat, (guard.welcome ?? "").Replace("{name}", plain ? " " + first : ""), 0, cancel); return;
            }
            string text = S(m, "text") ?? S(m, "caption") ?? ""; if (text == "") return; var may = await May(chat, cancel); long from = D(m, "from") is Dictionary<string, object> f ? Convert.ToInt64(f["id"]) : 0;
            bool house = Yes(m, "is_automatic_forward") || D(m, "sender_chat") is Dictionary<string, object> sc && Convert.ToInt64(sc["id"]).ToString() == chat, staff = house || may.Staff.Contains(from) && !g.test;
            if (!staff)
            {
                string why = Spam(m, text); if (why == null && !edited && text.Length >= 5 && !Room("same " + chat + " " + from + " " + text.GetHashCode(), 2, 60)) why = "the same message again and again";
                if (why != null) { await Jail(chat, id, from, why, may, g, fresh, cancel); return; }
            }
            if (edited || !fresh) return;
            var cmd = Regex.Match(text, @"^/([A-Za-z0-9_]{1,32})(?:@(\w+))?(?:\s|$)");
            if (cmd.Success && (!cmd.Groups[2].Success || cmd.Groups[2].Value.Equals(User, StringComparison.OrdinalIgnoreCase)))
            {
                string c = cmd.Groups[1].Value.ToLowerInvariant(); var all = guard.commands ?? new Dictionary<string, string>(); string say = all.TryGetValue(c, out string x) ? x : c == "help" || c == "start" ? "I know these:\n" + string.Join("\n", all.Keys.Select(k => "/" + k)) : null;
                if (say != null && all.Count > 0 && Room("command " + chat + c, 1, 5)) await Answer(chat, say, id, cancel); return;
            }
            if (!staff && Seller.IsMatch(Flat(text)) && Room("seller " + chat + from, 1, 60)) await Answer(chat, guard.seller, id, cancel);
        }

        async Task Jail(string chat, long id, long from, string why, Rights may, GuardChat g, bool fresh, CancellationToken cancel)
        {
            bool gone = false; try { gone = may.Delete && await Call(token, "deleteMessage", new Dictionary<string, object> { ["chat_id"] = chat, ["message_id"] = id }, cancel, 15) is bool b && b; } catch (Refused e) { Log.Write("Telegram guard: a message could not be removed (" + e.Code + ")"); rights.Remove(chat); }
            var old = Chat(chat)?.messages.FirstOrDefault(x => x.id == id); if (old != null) { old.removed = gone ? why : null; old.suspect = gone ? null : why; Save(); Tell(); }
            if (!gone) { if (g.test && fresh && Room("can't " + chat, 1, 15)) await Answer(chat, "I would remove this (" + why + "), but I have to be an admin with \"Delete messages\" first.", id, cancel); return; }
            bool third = !Room("strike " + chat + from, 2, 3600) && from != 0 && !may.Staff.Contains(from);
            if (third && may.Restrict && Chat(chat)?.type == "supergroup")      // three within the hour: an hour of silence
                try { await Call(token, "restrictChatMember", new Dictionary<string, object> { ["chat_id"] = chat, ["user_id"] = from, ["until_date"] = DateTimeOffset.UtcNow.ToUnixTimeSeconds() + 3600, ["permissions"] = new Dictionary<string, object> { ["can_send_messages"] = false } }, cancel, 15); await Answer(chat, "Third one within the hour: that account can't write here for an hour.", 0, cancel); return; }
                catch (Refused e) { Log.Write("Telegram guard: somebody could not be silenced (" + e.Code + ")"); }
            if (fresh && Room("jail " + chat, 1, g.test ? 3 : 30)) await Answer(chat, "\U0001F694 That message went to jail: " + why + ".", 0, cancel);
        }

        // ---- the rules
        static readonly TimeSpan Limit = TimeSpan.FromMilliseconds(200); const RegexOptions Loose = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;
        static readonly Regex Scam = new Regex(@"(?<!never |n't |not |no one will |nobody will )\b(send|share|enter|verify|import|give|submit|type)\b.{0,25}\b(seed|recovery|secret) ?phrase|(?<!never |n't |not )\b(send|share|enter|import|give|submit)\b.{0,25}\bprivate keys?\b|(?<!never |n't |not )\b(connect|validate|verify|sync|link)\b.{0,15}\bwallets?\b.{0,40}\b(claim|airdrop|reward|bonus|receive|free)|\bclaim\b.{0,20}\b(your|free)\b.{0,20}\b(airdrop|reward|tokens?|bonus)|\bdouble your\b.{0,15}\b(sol|eth|btc|money|coins?|crypto)|\bguaranteed?\b.{0,15}\b(profits?|returns?|gains)|\b(dm|pm|message|inbox|text|contact) me\b.{0,20}\b(profit|invest|earn|signals?|recover)", Loose, Limit);
        static readonly Regex Seller = new Regex(@"\b(i|we)\b.{0,20}\b(can|could|will|offer|provide|do|help)\b.{0,40}\b(market|marketing|promot\w*|shill\w*|listings?|trending|volume|followers|holders|members|influencers?|kols?)\b|\b(marketing|promotion|listing|trending|volume|shilling) (services?|offers?|packages?|team|agency|bot)\b|\b(dm|contact|message) (the )?(dev|owner|admin|team) (for|about)\b.{0,30}\b(promo\w*|marketing|collab\w*|partnership|listing)", Loose, Limit);
        static readonly Regex Pump = new Regex(@"(?<![1-9A-HJ-NP-Za-km-z])[1-9A-HJ-NP-Za-km-z]{28,40}pump(?![1-9A-HJ-NP-Za-km-z])", RegexOptions.CultureInvariant, Limit);
        /// <summary>Lookalike letters and hidden signs made plain.</summary>
        static string Flat(string s) { try { s = s.Normalize(NormalizationForm.FormKC); } catch (ArgumentException) { } return Regex.Replace(Regex.Replace(s, "[\u00AD\u200B-\u200F\u2060-\u2064\uFEFF]", "").Replace('\u2019', '\''), @"\s+", " "); }
        string Spam(Dictionary<string, object> m, string text)
        {
            foreach (string l in Links(m, text)) if (!Allowed(l)) return "a link I don't know";
            try { if (Scam.IsMatch(Flat(text))) return "it looks like a scam"; } catch (RegexMatchTimeoutException) { }
            if (guard.addresses != null && guard.addresses.Count > 0) foreach (Match a in Pump.Matches(text)) if (!guard.addresses.Contains(a.Value)) return "another coin's address";
            return null;
        }
        static IEnumerable<string> Links(Dictionary<string, object> m, string text)
        {
            foreach (string k in new[] { "entities", "caption_entities" }) if (m.TryGetValue(k, out object o) && o is System.Collections.IEnumerable l) foreach (var e in l.OfType<Dictionary<string, object>>())
                {
                    if (S(e, "type") == "text_link") yield return S(e, "url") ?? "";
                    else if (S(e, "type") == "url") { int at = Convert.ToInt32(e["offset"]), n = Convert.ToInt32(e["length"]); if (at >= 0 && n > 0 && at + n <= text.Length) yield return text.Substring(at, n); }
                }
        }
        bool Allowed(string link)
        {
            if (!Parts(link, out string host, out string path)) return false;
            return (guard.allow ?? new List<string>()).Any(a => Parts(a, out string h, out string p) && (host == h || host.EndsWith("." + h)) && (p == "" || path == p || path.StartsWith(p + "/")));
        }
        static bool Parts(string link, out string host, out string path)
        {
            host = path = ""; link = (link ?? "").Trim(); if (!Regex.IsMatch(link, "^[A-Za-z][A-Za-z0-9+.-]*:")) link = "https://" + link; if (!Uri.TryCreate(link, UriKind.Absolute, out Uri u) || u.Scheme != "https" && u.Scheme != "http" || u.UserInfo != "") return false;
            host = u.IdnHost.ToLowerInvariant(); if (host.StartsWith("www.")) host = host.Substring(4); path = u.AbsolutePath.TrimEnd('/').ToLowerInvariant(); return host != "";
        }
    }
}
