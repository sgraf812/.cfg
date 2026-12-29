"""Read-only Zulip digest. Sends GET requests only and prints JSON.

Reads every section of ~/.zuliprc that has `site`, `email` and `key`. Section names can repeat,
so the concatenation of the zuliprc files of several servers is valid."""
import argparse, base64, configparser, json, os, re, sys, time
import urllib.error, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor

CORE = ["vcgen", "mvcgen", "SymM", "Std.WP", "distillery"]
NEWS = ["iris-lean", "iris", "kraken", "talos", "software verification",
        "program verification", "AI verification", "verified code"]
DAY = 86400
ASK_DAYS = 14
MAX_TOPICS = 25
CORE_CHANNELS = re.compile(r"vcgen|symm\b|distill|program.verification", re.I)
NEWS_CHANNELS = re.compile(r"iris|kraken|talos|software.verif|ai.*verif|verif.*ai\b", re.I)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


OPENER = urllib.request.build_opener(NoRedirect)


class Server:
    def __init__(self, cfg):
        self.pool = ThreadPoolExecutor(4)
        self.site = cfg["site"].strip().rstrip("/")
        self.name = urllib.parse.urlparse(self.site).hostname.split(".")[0]
        token = base64.b64encode(f"{cfg['email']}:{cfg['key']}".encode()).decode()
        self.headers = {"Authorization": "Basic " + token, "User-Agent": "zulip-digest"}

    def get(self, path, **params):
        url = f"{self.site}/api/v1/{path}?{urllib.parse.urlencode(params)}"
        for attempt in range(3):
            try:
                req = urllib.request.Request(url, headers=self.headers, method="GET")
                with OPENER.open(req, timeout=30) as r:
                    return json.load(r)
            except urllib.error.HTTPError as e:
                if e.code != 429 or attempt == 2:
                    raise RuntimeError(f"HTTP {e.code}: {e.read(300).decode(errors='replace')}")
                time.sleep(min(float(e.headers.get("Retry-After") or 5), 60))

    def messages(self, narrow, since, limit=200):
        narrow = [{"operator": o, "operand": v} for o, v in narrow]
        r = self.get("messages", anchor="newest", num_before=limit, num_after=0,
                     apply_markdown="false", narrow=json.dumps(narrow))
        return [m for m in r["messages"] if m["timestamp"] >= since]

    def search(self, words, channels, since):
        """Messages that match a word, in his own history and in all public channels, and all
        messages of the channels whose name matches."""
        found = {}
        narrows = [scope + [("search", w)] for w in words
                   for scope in ([], [("channels", "public")])]
        narrows += [[("channel", c["stream_id"])] for c in self.channels if channels.search(c["name"])]
        for ms in self.pool.map(lambda n: self.messages(n, since, 50), narrows):
            found.update((m["id"], m) for m in ms)
        return sorted(found.values(), key=lambda m: m["id"])

    def show(self, m, n=600):
        out = {"time": time.strftime("%Y-%m-%d %H:%M UTC", time.gmtime(m["timestamp"])),
               "from": m["sender_full_name"], "text": m["content"][:n]}
        if m["type"] == "stream":
            topic = urllib.parse.quote(m["subject"], safe="")
            for a, b in ((".", "%2E"), ("%", ".")):
                topic = topic.replace(a, b)
            out.update(channel=m["display_recipient"], channel_id=m["stream_id"],
                       topic=m["subject"],
                       url=f"{self.site}/#narrow/channel/{m['stream_id']}/topic/{topic}/near/{m['id']}")
        else:
            ids = ",".join(str(u["id"]) for u in m["display_recipient"])
            out.update(dm_with=[u["full_name"] for u in m["display_recipient"]],
                       url=f"{self.site}/#narrow/dm/{ids}-dm/near/{m['id']}")
        return out


def thread(m):
    if m["type"] == "stream":
        return (m["stream_id"], m["subject"].lower())
    return tuple(sorted(u["id"] for u in m["display_recipient"]))


def digest(s, since):
    me = s.get("users/me")["user_id"]
    ask_since = time.time() - ASK_DAYS * DAY
    s.channels = s.get("streams")["streams"]
    mine, dms, mentions = s.pool.map(
        lambda n: s.messages([n], ask_since, 1000),
        [("sender", me), ("is", "dm"), ("is", "mentioned")])

    my_last = {}
    for m in mine:
        my_last[thread(m)] = max(m["id"], my_last.get(thread(m), 0))
    latest = {}
    for m in dms + mentions:
        reacted = any(r.get("user_id") == me for r in m["reactions"])
        if m["sender_id"] != me and not reacted and m["id"] > my_last.get(thread(m), 0):
            latest[thread(m)] = m

    recent = sorted((m for m in mine if m["type"] == "stream"), key=lambda m: -m["id"])
    topics = list({thread(m): m for m in reversed(recent)}.values())[::-1]
    followed = []
    narrows = [[("channel", t["stream_id"]), ("topic", t["subject"])] for t in topics[:MAX_TOPICS]]
    for ms in s.pool.map(lambda n: s.messages(n, since, 50), narrows):
        followed += ms

    def others(ms):
        return [s.show(m) for m in ms if m["sender_id"] != me]

    return {"asks": [s.show(m, 1500) for m in sorted(latest.values(), key=lambda m: m["id"])],
            "my_topics": others(followed),
            "my_topics_not_read": max(0, len(topics) - MAX_TOPICS),
            "core": others(s.search(CORE, CORE_CHANNELS, since)),
            "news": others(s.search(NEWS, NEWS_CHANNELS, since))}


def accounts(path):
    with open(os.path.expanduser(path)) as f:
        blocks = re.split(r"(?m)^(?=\[)", f.read())
    for block in blocks:
        cfg = configparser.ConfigParser(interpolation=None)
        cfg.read_string(block)
        for n in cfg.sections():
            if all(k in cfg[n] for k in ("site", "email", "key")):
                yield cfg[n]


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--hours", type=float, default=24)
    p.add_argument("--server", help="first host component, such as lean-fro")
    p.add_argument("--channel", type=int)
    p.add_argument("--topic")
    p.add_argument("--config", default="~/.zuliprc")
    a = p.parse_args()

    try:
        servers = [Server(c) for c in accounts(a.config)]
    except OSError as e:
        sys.exit(f"cannot read {a.config}: {e.strerror}")
    if a.server:
        servers = [s for s in servers if s.name == a.server]
    if not servers:
        sys.exit(f"no matching account in {a.config}")

    def read(s):
        try:
            if a.topic is not None:
                ms = s.messages([("channel", a.channel), ("topic", a.topic)], 0, 100)
                return [s.show(m, 10000) for m in ms]
            return digest(s, time.time() - a.hours * 3600)
        except Exception as e:
            return {"error": f"{type(e).__name__}: {e}"}

    with ThreadPoolExecutor(len(servers)) as pool:
        out = dict(zip([s.name for s in servers], pool.map(read, servers)))
    json.dump(out, sys.stdout, indent=1, ensure_ascii=False)


main()
