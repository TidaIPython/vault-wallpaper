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
    public class GuardChat { public bool on { get; set; } public bool test { get; set; } public bool greeted { get; set; }
        /// <summary>An assistant on this PC may write here as the bot, through the folder "say".</summary>
        public bool assistant { get; set; } }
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
        public bool Assisted(string chat) => chat != null && Settings().chats != null && guard.chats.TryGetValue(chat, out GuardChat g) && g != null && g.assistant;
        public void SetAssistant(string chat, bool on)
        {
            if (Chat(chat) == null) return; Settings(); if (guard.chats == null) guard.chats = new Dictionary<string, GuardChat>();
            if (!guard.chats.TryGetValue(chat, out GuardChat g) || g == null) guard.chats[chat] = g = new GuardChat(); g.assistant = on; SaveGuard(); Log.Write("Telegram: writing by an assistant was switched " + (on ? "on" : "off") + " for a chat"); Tell();
        }

        // ---- an assistant puts {"chat","text","reply"} as a .json file into telegram\say; what became of it is in said.json
        class SayFile { public string chat { get; set; } public string text { get; set; } public long reply { get; set; } }
        public class SaidLine { public string file { get; set; } public bool ok { get; set; } public string what { get; set; } public long time { get; set; } }
        static string SayDir => Path.Combine(Dir, "say"); List<SaidLine> saidLines = new List<SaidLine>(); bool saying;
        /// <summary>Only where the owner switched it on, at most ten a minute, never twice, and nothing older than ten minutes.</summary>
        public async void SayTick()
        {
            if (saying || token == null || !Ok || stop == null || !Directory.Exists(SayDir)) return; saying = true; var cancel = stop.Token;
            try
            {
                foreach (string f in Directory.GetFiles(SayDir, "*.json").OrderBy(x => x).Take(5))
                {
                    string what = "sent"; bool ok = false; SayFile s = null; bool old = DateTime.UtcNow - File.GetLastWriteTimeUtc(f) > TimeSpan.FromMinutes(10);
                    try { s = json.Deserialize<SayFile>(File.ReadAllText(f, Encoding.UTF8)); } catch (IOException) { continue; } catch (Exception) { }
                    File.Delete(f);      // before sending: rather lost than said twice
                    string text = (s?.text ?? "").Trim();
                    if (text == "" || text.Length > 4096) what = "not sent: no text, or more than 4,096 characters"; else if (old) what = "not sent: older than ten minutes";
                    else if (Chat(s.chat) == null) what = "not sent: the bot does not know this chat"; else if (!Assisted(s.chat)) what = "not sent: the owner has not switched the assistant on for this chat";
                    else if (!Room("assistant " + s.chat, 10, 60)) what = "not sent: more than ten in a minute";
                    else
                        try
                        {
                            var a = new Dictionary<string, object> { ["chat_id"] = s.chat, ["text"] = text }; if (s.reply != 0) a["reply_parameters"] = new Dictionary<string, object> { ["message_id"] = s.reply, ["allow_sending_without_reply"] = true };
                            var m = await Call(token, "sendMessage", a, cancel, 20) as Dictionary<string, object>; ok = true; Add(m, false, true); long id = Convert.ToInt64(m["message_id"]); var mine = Chat(s.chat)?.messages.FirstOrDefault(x => x.id == id); if (mine != null) mine.assistant = true; Save();
                        }
                        catch (Refused e) { what = "not sent: " + e.Message; } catch (Exception) { what = "no answer from Telegram: look in the chat before sending it again"; }
                    saidLines.Add(new SaidLine { file = Path.GetFileName(f), ok = ok, what = what, time = DateTimeOffset.UtcNow.ToUnixTimeSeconds() }); if (saidLines.Count > 50) saidLines.RemoveAt(0); Write(Path.Combine(Dir, "said.json"), json.Serialize(saidLines)); if (!ok) Log.Write("Telegram: a message of the assistant was not sent"); Tell();
                }
            }
            catch (Exception e) { if (!cancel.IsCancellationRequested) Log.Write("Telegram assistant: " + e.GetType().Name); }
            finally { saying = false; }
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
            if (Service.Any(m.ContainsKey)) return; string text = S(m, "text") ?? S(m, "caption") ?? ""; var may = await May(chat, cancel); long from = D(m, "from") is Dictionary<string, object> f ? Convert.ToInt64(f["id"]) : 0;
            bool house = Yes(m, "is_automatic_forward") || D(m, "sender_chat") is Dictionary<string, object> sc && Convert.ToInt64(sc["id"]).ToString() == chat, staff = house || may.Staff.Contains(from) && !g.test;
            if (!staff)
            {
                // pictures and stickers flood too, so this comes before looking at the words
                string who = chat + " " + (D(m, "sender_chat") is Dictionary<string, object> sender ? Convert.ToInt64(sender["id"]) : from), again = null;
                if (!edited && Flood(chat, who, m, text, id, from, fresh, out again)) return;
                string why = text == "" ? null : Spam(m, text) ?? again;
                if (why != null) { await Jail(chat, id, from, why, may, g, fresh, cancel); return; }
            }
            if (edited || !fresh || text == "") return;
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
            await Strike(chat, from, why, may, g, fresh, cancel);
        }
        async Task Strike(string chat, long from, string why, Rights may, GuardChat g, bool fresh, CancellationToken cancel)
        {
            bool third = !Room("strike " + chat + from, 2, 3600) && from != 0 && !may.Staff.Contains(from);
            if (third && may.Restrict && Chat(chat)?.type == "supergroup")      // three within the hour: an hour of silence
                try { await Call(token, "restrictChatMember", new Dictionary<string, object> { ["chat_id"] = chat, ["user_id"] = from, ["until_date"] = DateTimeOffset.UtcNow.ToUnixTimeSeconds() + 3600, ["permissions"] = new Dictionary<string, object> { ["can_send_messages"] = false } }, cancel, 15); await Answer(chat, "Third one within the hour: that account can't write here for an hour.", 0, cancel); return; }
                catch (Refused e) { Log.Write("Telegram guard: somebody could not be silenced (" + e.Code + ")"); }
            if (fresh && Room("jail " + chat, 1, g.test ? 3 : 30)) await Answer(chat, "\U0001F694 " + (why == Fast ? "Those messages" : "That message") + " went to jail: " + why + ".", 0, cancel);
        }

        // ---- floods: what each person sent in the last minute, by Telegram's clock, so a night of messages read at once is no flood
        class Sent { public long At, Id; public string Album, Words; public bool Out; }
        class Sweep { public List<long> Ids = new List<long>(); public HashSet<long> From = new HashSet<long>(); }
        readonly Dictionary<string, List<Sent>> lately = new Dictionary<string, List<Sent>>(); readonly Dictionary<string, Sweep> sweeps = new Dictionary<string, Sweep>();
        const string Fast = "too many messages at once"; const int Burst = 6, BurstSeconds = 10, Minute = 20;
        static readonly string[] Service = { "left_chat_member", "pinned_message", "new_chat_title", "new_chat_photo", "delete_chat_photo", "group_chat_created", "supergroup_chat_created" };
        /// <summary>Six within ten seconds, or more than twenty in a minute. The whole burst goes, and all that follows until it slows down.</summary>
        bool Flood(string chat, string who, Dictionary<string, object> m, string text, long id, long from, bool fresh, out string again)
        {
            long at = Convert.ToInt64(m["date"]); again = null; if (!lately.TryGetValue(who, out var l)) { if (lately.Count > 2000) lately.Clear(); lately[who] = l = new List<Sent>(); }
            l.RemoveAll(x => at - x.At > 60); string words = Regex.Replace(Flat(text).ToLowerInvariant(), @"[^\p{L}\p{N}]", ""); if (words.Length < 5) words = text.Length >= 5 ? text : null;
            var now = new Sent { At = at, Id = id, Album = S(m, "media_group_id"), Words = words }; l.Add(now);
            if (words != null && l.Count(x => x.Words == words) > 2) again = "the same message again and again";
            int Count(IEnumerable<Sent> s) => s.GroupBy(x => x.Album ?? "#" + x.Id).Count();      // ten pictures sent as one album are one message
            var burst = l.Where(x => at - x.At < BurstSeconds).ToList(); bool quick = Count(burst) >= Burst; if (!quick && Count(l) <= Minute) return false;
            if (!sweeps.TryGetValue(chat, out var w)) sweeps[chat] = w = new Sweep();
            foreach (var x in quick ? burst : new List<Sent> { now }) if (!x.Out) { x.Out = true; w.Ids.Add(x.Id); }
            if (fresh) w.From.Add(from); return true;
        }
        /// <summary>Removes the floods of one round together: one request, however many messages.</summary>
        async Task SweepUp(CancellationToken cancel)
        {
            foreach (string chat in sweeps.Keys.ToArray())
            {
                var w = sweeps[chat]; sweeps.Remove(chat); var g = Watched(chat); if (g == null) continue; var may = await May(chat, cancel); bool all = may.Delete;
                for (int i = 0; i < w.Ids.Count; i += 100)
                {
                    var part = w.Ids.Skip(i).Take(100).ToArray(); bool gone = false;
                    for (int go = 0; go < 2 && may.Delete && !gone; go++)
                        try { gone = await Call(token, "deleteMessages", new Dictionary<string, object> { ["chat_id"] = chat, ["message_ids"] = part }, cancel, 15) is bool b && b; if (!gone) break; }
                        catch (Refused e) { if (e.Code == 429 && go == 0) { await Task.Delay(Math.Min(30, Math.Max(1, e.Wait)) * 1000, cancel); continue; } Log.Write("Telegram guard: a flood could not be removed (" + e.Code + ")"); rights.Remove(chat); break; }
                    all &= gone; foreach (var x in Chat(chat)?.messages.Where(x => part.Contains(x.id)) ?? new BotMessage[0]) { x.removed = gone ? Fast : null; x.suspect = gone ? null : Fast; }
                }
                Save(); Tell(); if (w.From.Count == 0) continue;
                if (!all) { if (g.test && Room("can't " + chat, 1, 15)) await Answer(chat, "I would remove this (" + Fast + "), but I have to be an admin with \"Delete messages\" first.", 0, cancel); continue; }
                foreach (long from in w.From) if (Room("flood " + chat + from, 1, 10)) await Strike(chat, from, Fast, may, g, true, cancel);      // one strike for a burst, another if it goes on
            }
        }

        // ---- the rules
        static readonly TimeSpan Limit = TimeSpan.FromMilliseconds(200); const RegexOptions Loose = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;
        static readonly Regex Scam = new Regex(@"(?<!never |n't |not |no one will |nobody will )\b(send|share|enter|verify|import|give|submit|type)\b.{0,25}\b(seed|recovery|secret) ?phrase|(?<!never |n't |not )\b(send|share|enter|import|give|submit)\b.{0,25}\bprivate keys?\b|(?<!never |n't |not )\b(connect|validate|verify|sync|link)\b.{0,15}\bwallets?\b.{0,40}\b(claim|airdrop|reward|bonus|receive|free)|\bclaim\b.{0,20}\b(your|free)\b.{0,20}\b(airdrop|reward|tokens?|bonus)|\bdouble your\b.{0,15}\b(sol|eth|btc|money|coins?|crypto)|\bguaranteed?\b.{0,15}\b(profits?|returns?|gains)|\b(dm|pm|message|inbox|text|contact) me\b.{0,20}\b(profit|invest|earn|signals?|recover)", Loose, Limit);
        /// <summary>People warning each other. Only the warning itself is left out, so what stands beside it is still looked at.</summary>
        static readonly Regex Warning = new Regex(@"\b(never|do not|don't|dont|should not|shouldn't|must not|no one should|nobody should)(\s+(ever|even|just|simply|please|send|share|enter|give|submit|type|import|connect|or|and))*\s+(send|share|enter|verify|import|give|submit|type|connect|validate|sync|link)\b[^.!?,;:]{0,25}?\b((seed|recovery|secret) ?phrases?|private keys?|wallets?(\s+(to|and) (claim|receive|get)( (your|a|an|the|any|free))*\s+(airdrops?|rewards?|tokens?|bonus))?)|\b(if|when|anyone|someone|somebody|whoever|people)\b[^.!?]{0,30}\b(asks?|asking|tells?|telling|wants?)\b( you| u)?( to)?\s+(send|share|enter|verify|import|give|submit|type|connect)\b[^.!?]{0,25}?\b((seed|recovery|secret) ?phrases?|private keys?|wallets?)\b((?!\bnot\b|n't)[^.!?]){0,25}\b(scam\w*|block|report|fake|fraud)\b", Loose, Limit);
        static readonly Regex Seller = new Regex(@"\b(i|we)\b.{0,20}\b(can|could|will|offer|provide|do|help)\b.{0,40}\b(market|marketing|promot\w*|shill\w*|listings?|trending|volume|followers|holders|members|influencers?|kols?)\b|\b(marketing|promotion|listing|trending|volume|shilling) (services?|offers?|packages?|team|agency|bot)\b|\b(dm|contact|message) (the )?(dev|owner|admin|team) (for|about)\b.{0,30}\b(promo\w*|marketing|collab\w*|partnership|listing)", Loose, Limit);
        static readonly Regex Pump = new Regex(@"(?<![1-9A-HJ-NP-Za-km-z])[1-9A-HJ-NP-Za-km-z]{28,40}pump(?![1-9A-HJ-NP-Za-km-z])", RegexOptions.CultureInvariant, Limit);
        /// <summary>Lookalike letters and hidden signs made plain.</summary>
        static string Flat(string s) { try { s = s.Normalize(NormalizationForm.FormKC); } catch (ArgumentException) { } return Regex.Replace(Regex.Replace(s, "[\u00AD\u200B-\u200F\u2060-\u2064\uFEFF]", "").Replace('\u2019', '\''), @"\s+", " "); }
        string Spam(Dictionary<string, object> m, string text)
        {
            foreach (string l in Links(m, text)) if (!Allowed(l)) return "a link I don't know";
            try { if (Scam.IsMatch(Warning.Replace(Flat(text), " "))) return "it looks like a scam"; } catch (RegexMatchTimeoutException) { }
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
