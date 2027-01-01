using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace VaultWallpaper
{
    /// <summary>
    /// The book of a guarded group: whom the guard had to stop, whom an admin muted or banned, and who helps others. Kept in
    /// telegram\people.json, and as notes in the folder "logFolder" of guard.json (a vault, say). Of ordinary messages only the
    /// number is kept; words are kept only of messages the guard acted on. What strangers wrote is shown as code, never as live text.
    /// </summary>
    public partial class TelegramBot
    {
        public class PersonEvent { public long time { get; set; } public string what { get; set; } public string why { get; set; } public string text { get; set; } }
        public class PersonBook
        {
            public string chat { get; set; } public string title { get; set; } public long who { get; set; } public string name { get; set; } public string user { get; set; } public List<string> names { get; set; } = new List<string>(); public string file { get; set; } public bool admin { get; set; }
            public long first { get; set; } public long last { get; set; } public int messages { get; set; } public int removed { get; set; } public int silenced { get; set; } public int banned { get; set; } public int offers { get; set; } public int answers { get; set; } public int thanks { get; set; }
            public Dictionary<string, int> days { get; set; } = new Dictionary<string, int>(); public List<PersonEvent> events { get; set; } = new List<PersonEvent>();
        }
        static string PeopleFile => Path.Combine(Dir, "people.json"); static string EventsFile => Path.Combine(Dir, "events.jsonl"); const string Yours = "## Your notes";
        Dictionary<string, PersonBook> people; bool counted, acted; DateTime wrote; readonly HashSet<string> changed = new HashSet<string>();
        static readonly Regex Thanks = new Regex(@"\b(thanks?|thank you|thx|ty|tysm|appreciate|that (helped|worked)|gracias|danke|merci)\b", Loose, Limit);

        Dictionary<string, PersonBook> People() { if (people == null) { try { people = File.Exists(PeopleFile) ? json.Deserialize<Dictionary<string, PersonBook>>(File.ReadAllText(PeopleFile, Encoding.UTF8)) : null; } catch (Exception) { Log.Write("Telegram log: the saved book could not be read; it was put aside"); try { File.Copy(PeopleFile, PeopleFile + ".broken", true); } catch (IOException) { } } people = people ?? new Dictionary<string, PersonBook>(); } return people; }
        PersonBook Person(string chat, long who, string name, string user)
        {
            string k = chat + "|" + who; if (!People().TryGetValue(k, out var p))
            {
                if (people.Count >= 5000) foreach (string old in people.Where(x => x.Value.events.Count == 0).OrderBy(x => x.Value.last).Take(500).Select(x => x.Key).ToArray()) people.Remove(old);
                people[k] = p = new PersonBook { chat = chat, who = who, first = DateTimeOffset.UtcNow.ToUnixTimeSeconds() };
            }
            p.title = Chat(chat)?.title ?? p.title; p.last = DateTimeOffset.UtcNow.ToUnixTimeSeconds(); if (!string.IsNullOrWhiteSpace(user)) p.user = user;
            if (!string.IsNullOrWhiteSpace(name) && name != p.name) { if (p.name != null && !p.names.Contains(p.name) && p.names.Count < 10) p.names.Add(p.name); p.name = name; } return p;
        }
        /// <summary>One ordinary message: counted, its words are not kept. A reply to somebody's question counts as help, and so does a thank-you.</summary>
        void Seen(Dictionary<string, object> m, string chat, long from, bool admin, string text)
        {
            var f = D(m, "from"); if (from == 0 || f == null || Yes(f, "is_bot")) return; var p = Person(chat, from, Person(f), S(f, "username")); p.admin = admin; p.messages++; counted = true;
            string day = DateTime.Now.ToString("yyyy-MM-dd"); p.days[day] = (p.days.TryGetValue(day, out int n) ? n : 0) + 1; if (p.days.Count > 14) p.days.Remove(p.days.Keys.Min());
            var re = D(m, "reply_to_message"); var to = D(re, "from"); if (to == null || Yes(to, "is_bot") || Convert.ToInt64(to["id"]) == from) return; string q = S(re, "text") ?? S(re, "caption") ?? "";
            try { if (Thanks.IsMatch(text)) { var h = Person(chat, Convert.ToInt64(to["id"]), Person(to), S(to, "username")); h.thanks++; } else if (q.Contains("?") && text.Length >= 12) p.answers++; } catch (RegexMatchTimeoutException) { }
        }
        void Happened(string chat, long who, string name, string what, string why, string text, int many = 1)
        {
            if (who == 0) return; try
            {
                var p = Person(chat, who, name, null); var e = new PersonEvent { time = DateTimeOffset.UtcNow.ToUnixTimeSeconds(), what = what, why = why, text = (text ?? "").Length > 200 ? text.Substring(0, 200) + "..." : text ?? "" };
                if (what.StartsWith("removed")) p.removed += many; else if (what.StartsWith("silenced") || what.StartsWith("muted")) p.silenced++; else if (what.StartsWith("banned")) p.banned++; else if (what.StartsWith("offer")) p.offers++;
                p.events.Add(e); if (p.events.Count > 60) p.events.RemoveAt(0); acted = true; changed.Add(chat + "|" + who);
                File.AppendAllText(EventsFile, json.Serialize(new { e.time, chat, title = p.title, who, name = p.name, e.what, e.why, many }) + "\n", new UTF8Encoding(false));
            }
            catch (Exception x) { Log.Write("Telegram log: " + x.GetType().Name); }
        }
        /// <summary>An admin, not this bot, muted, banned or freed somebody.</summary>
        void ByAdmin(Dictionary<string, object> c)
        {
            string chat = Convert.ToInt64(D(c, "chat")["id"]).ToString(); if (Watched(chat) == null) return; var by = D(c, "from"); var now = D(c, "new_chat_member"); var was = D(c, "old_chat_member"); var u = D(now, "user"); if (u == null || Yes(u, "is_bot") || by != null && Convert.ToInt64(by["id"]) == long.Parse(token.Split(':')[0])) return;
            string a = S(was, "status"), b = S(now, "status"); string what = b == "kicked" && a != "kicked" ? "banned by an admin" : b == "restricted" && a != "restricted" ? "muted by an admin" : (a == "kicked" && b != "kicked" || a == "restricted" && (b == "member" || b == "administrator")) ? "freed by an admin" : null;
            if (what != null) Happened(chat, Convert.ToInt64(u["id"]), Person(u), what, "by " + (Person(by) ?? "?"), "");
        }
        void BookMoved(string was, string now) { foreach (var k in People().Where(x => x.Value.chat == was).ToArray()) { people.Remove(k.Key); k.Value.chat = now; people[now + "|" + k.Value.who] = k.Value; counted = true; } }

        static bool Helps(PersonBook p) => !p.admin && p.answers >= 3 && (p.thanks >= 1 || p.answers >= 8) && p.removed + p.banned == 0;
        static int Week(PersonBook p) { string from = DateTime.Now.AddDays(-6).ToString("yyyy-MM-dd"); return p.days.Where(d => string.CompareOrdinal(d.Key, from) >= 0).Sum(d => d.Value); }
        static bool Talks(PersonBook p) => !p.admin && Week(p) >= 50;
        /// <summary>At once after something happened; the mere counting every ten minutes.</summary>
        void BookTick()
        {
            if (!acted && !(counted && DateTime.UtcNow - wrote > TimeSpan.FromMinutes(10))) return; acted = counted = false; wrote = DateTime.UtcNow;
            try { Write(PeopleFile, json.Serialize(people)); string to = Environment.ExpandEnvironmentVariables(Settings().logFolder ?? "").Trim(); if (to != "" && Path.IsPathRooted(to) && Directory.Exists(to)) Notes(to); } catch (Exception e) { Log.Write("Telegram log: the notes could not be written (" + e.GetType().Name + ")"); }
        }
        static string Tidy(string s) { s = Regex.Replace(Regex.Replace(s ?? "", @"[^\p{L}\p{N} .'-]", " "), @"\s+", " ").Trim(' ', '.'); return s == "" ? "No name" : s.Length > 40 ? s.Substring(0, 40).Trim() : s; }
        static string Code(string s) => string.IsNullOrWhiteSpace(s) ? "" : " `" + Regex.Replace(s.Replace('`', '\''), @"[\s\p{C}]+", " ").Trim() + "`";
        static string When(long t) => DateTimeOffset.FromUnixTimeSeconds(t).LocalDateTime.ToString("yyyy-MM-dd HH:mm", System.Globalization.CultureInfo.InvariantCulture);
        void Notes(string to)
        {
            string dir = Path.Combine(to, "People"); Directory.CreateDirectory(dir);
            foreach (var p in people.Values.Where(p => p.events.Count > 0 || Helps(p) || Talks(p)))
            {
                if (p.file == null) { p.file = Tidy(p.name) + " " + p.who + (people.Values.Any(x => x != p && x.who == p.who && x.file != null) ? " " + p.chat.TrimStart('-') : ""); changed.Add(p.chat + "|" + p.who); }
                if (!changed.Contains(p.chat + "|" + p.who) && File.Exists(Path.Combine(dir, p.file + ".md")) && !Helps(p) && !Talks(p)) continue;
                var b = new StringBuilder("---\ntype: person\n---\n# " + Tidy(p.name) + "\n\nIn " + Tidy(p.title) + ". Back to [[Overview]].\n\n");
                b.Append("- Telegram number: " + p.who + (Regex.IsMatch(p.user ?? "", @"^\w{3,40}$") ? ", name there: `@" + p.user + "`" : "") + "\n"); if (p.names.Count > 0) b.Append("- Earlier names: " + string.Join(", ", p.names.Select(Tidy)) + "\n");
                b.Append("- First seen " + When(p.first) + ", last seen " + When(p.last) + "\n- Messages: " + p.messages + " (" + Week(p) + " in the last 7 days)\n- Removed: " + p.removed + " · muted: " + p.silenced + " · banned: " + p.banned + " · offers: " + p.offers + "\n- Answered questions: " + p.answers + " · thanked: " + p.thanks + (Helps(p) ? " · **helps people**" : "") + "\n\n## What happened\n\n");
                if (p.events.Count == 0) b.Append("Nothing bad.\n"); foreach (var e in Enumerable.Reverse(p.events)) b.Append("- " + When(e.time) + " **" + e.what + "**" + (string.IsNullOrEmpty(e.why) ? "" : ": " + Tidy(e.why)) + Code(e.text) + "\n");
                Keep2(Path.Combine(dir, p.file + ".md"), b.ToString());
            }
            changed.Clear(); string Link(PersonBook p) => "[[" + p.file + "|" + Tidy(p.name) + "]]"; var o = new StringBuilder("---\ntype: overview\n---\n# Overview\n\nWritten by the Telegram bot, last on " + DateTime.Now.ToString("yyyy-MM-dd HH:mm", System.Globalization.CultureInfo.InvariantCulture) + ". Back to [[Home]].\n");
            foreach (var g in people.Values.Where(p => p.file != null).GroupBy(p => p.chat))
            {
                o.Append("\n## " + Tidy(g.First().title) + "\n"); void List(string head, IEnumerable<PersonBook> l, Func<PersonBook, string> say, string none) { o.Append("\n### " + head + "\n\n"); var some = l.Take(100).ToList(); if (some.Count == 0) o.Append(none + "\n"); foreach (var p in some) o.Append("- " + Link(p) + ": " + say(p) + "\n"); }
                List("Had to be stopped", g.Where(p => p.removed + p.silenced + p.banned > 0).OrderByDescending(p => p.events.Last().time), p => p.removed + " removed, " + p.silenced + " muted, " + p.banned + " banned, last " + When(p.events.Last().time), "Nobody yet.");
                List("Offers", g.Where(p => p.offers > 0).OrderByDescending(p => p.last), p => p.offers + " sent to an admin", "None yet.");
                List("Helping people", g.Where(Helps).OrderByDescending(p => p.answers), p => p.answers + " questions answered, thanked " + p.thanks + " times", "Nobody stands out yet.");
                List("Talking a lot", g.Where(Talks).OrderByDescending(Week), p => Week(p) + " messages in 7 days", "Nobody yet.");
            }
            Keep2(Path.Combine(to, "Overview.md"), o.ToString());
        }
        /// <summary>Everything under "Your notes" belongs to the owner and stays.</summary>
        static void Keep2(string file, string text)
        {
            string old = File.Exists(file) ? File.ReadAllText(file, Encoding.UTF8).Replace("\r\n", "\n") : ""; int i = old.IndexOf("\n" + Yours); string s = text + "\n" + Yours + (i >= 0 ? old.Substring(i + 1 + Yours.Length) : "\n\n"); if (s != old) File.WriteAllText(file, s, new UTF8Encoding(false));
        }
    }
}
