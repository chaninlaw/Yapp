"""Score each step. usage: score.py <sentences.txt> <raw.json> <out.json>
Terms: Latin words of mixed sentences found again. Error: character edits / characters, ignoring
case, spaces and punctuation, so it also sees damage to ordinary words."""
import json, re, sys
from pathlib import Path
want = Path(sys.argv[1]).read_text().strip().split("\n")
raw, out = (json.loads(Path(p).read_text()) for p in sys.argv[2:4])
norm = lambda s: re.sub(r"[^a-z0-9ก-๛]", "", s.lower().replace("2 วิ", "สองวิ"))
terms = [re.findall(r"[A-Za-z][A-Za-z-]*", s) if re.search("[ก-๙]", s) else [] for s in want]
hit = lambda s, t: re.search(rf"(?<![a-z]){re.escape(t)}(?![a-z])", s, re.I) is not None
def edits(a, b):
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        prev, row[0] = row[0], i
        for j, y in enumerate(b, 1): prev, row[j] = row[j], min(row[j] + 1, row[j-1] + 1, prev + (x != y))
    return row[-1]
swift = (Path(__file__).parent / "../input-method/Recognizer.swift").read_text()
known = {w.lower() for g in re.findall(r'"([^"]+)"', swift.split("let techTerms = [")[1].split("]")[0]) for w in g.split()}
groups = {"mixed": [i for i, t in enumerate(terms) if t], "Thai": [i for i, s in enumerate(want) if not re.search("[A-Za-z]", s)],
          "English": [i for i, s in enumerate(want) if not re.search("[ก-๙]", s)]}
def show(name, texts, base=None):
    e = [edits(norm(a), norm(b)) for a, b in zip(texts, want)]
    n = [len(norm(s)) for s in want]
    k = [hit(x, t) for x, ts in zip(texts, terms) for t in ts if t.lower() in known]
    u = [hit(x, t) for x, ts in zip(texts, terms) for t in ts if t.lower() not in known]
    line = f"{name}: terms {sum(k)+sum(u)}/{len(k)+len(u)} (listed {sum(k)}/{len(k)}, unlisted {sum(u)}/{len(u)}) exact {sum(x == 0 for x in e)}/{len(e)} error "
    line += " ".join(f"{g} {sum(e[i] for i in ix)/sum(n[i] for i in ix):.0%}" for g, ix in groups.items()) + f" all {sum(e)/sum(n):.0%}"
    if base:
        p = [edits(norm(a), norm(b)) for a, b in zip(base, want)]
        line += f" | better {[i+1 for i in range(len(e)) if e[i] < p[i]]} worse {[i+1 for i in range(len(e)) if e[i] > p[i]]}"
    print(line)
for name, texts in raw.items():
    show(name, texts); show("  + LLM", out[f"{name} | glossary"]["texts"], texts)
