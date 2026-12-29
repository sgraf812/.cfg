"""Newest arXiv papers on AI + software verification. Usage: arxiv_read.py [DAYS]"""
import datetime, sys, urllib.parse, urllib.request
import xml.etree.ElementTree as ET

QUERY = ('(cat:cs.LO OR cat:cs.PL OR cat:cs.SE)'
         ' AND (abs:"formal verification" OR abs:"program verification" OR abs:"verified code"'
         ' OR abs:"Lean 4" OR abs:"Isabelle/HOL" OR abs:"separation logic")'
         ' AND (abs:LLM OR abs:agent OR abs:"language model" OR abs:AI)')
NS = {"a": "http://www.w3.org/2005/Atom"}

days = float(sys.argv[1]) if len(sys.argv) > 1 else 4
since = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=days)
url = "https://export.arxiv.org/api/query?" + urllib.parse.urlencode(
    {"search_query": QUERY, "sortBy": "submittedDate", "sortOrder": "descending", "max_results": 40})
with urllib.request.urlopen(url, timeout=40) as r:
    feed = ET.parse(r).getroot()
for e in feed.findall("a:entry", NS):
    def text(k):
        return " ".join(e.find("a:" + k, NS).text.split())
    if text("published") >= since.strftime("%Y-%m-%dT%H:%M:%SZ"):
        authors = [a.find("a:name", NS).text for a in e.findall("a:author", NS)]
        print(f"{text('published')[:10]} {text('title')}\n  {text('id')} {', '.join(authors[:4])}\n  {text('summary')}\n")
