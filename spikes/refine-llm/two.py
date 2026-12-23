"""Does the LLM correct better when it sees both recognizers' text?
usage: two.py <port> <sets.json> <out.json> <variant>...    needs llama-server with -np 4
sets.json: {"set": {"want": [..] or null, "qwen": [..], "apple": [..]}}, both already through mapping.py.
It comes from private recordings, so keep it out of the repo."""
import json, re, statistics, sys, time, urllib.request
from pathlib import Path

port, sets_path, out_path, *chosen = sys.argv[1:]
swift = (Path(__file__).parent / "../input-method/Recognizer.swift").read_text()
terms = ", ".join(re.findall(r'"([^"]+)"', swift.split("let techTerms = [")[1].split("]")[0]))
HEAD = "You correct speech-to-text output from a Thai programmer who mixes Thai with English technical terms.\n"
RULES = """- Restore English technical terms to their normal English spelling.
- Fix a wrong word only when it sounds like the right one and the sentence needs it.
- Never translate, rephrase, add or remove words. Keep all other Thai exactly as it is.
"""
TAIL = f"""- Reply with the corrected text only.
Current app: Cursor (code editor). User's occupation: software developer.
Likely terms: {terms}"""
ONE = HEAD + """The recognizer often writes an English term in Thai letters or as a similar-sounding wrong word.
Rules:
""" + RULES + "- If nothing is wrong, copy the text unchanged.\n" + TAIL
TWO = HEAD + """Two recognizers heard the same speech. A is better at English terms. B is better at ordinary Thai words, but writes English as similar-sounding wrong words.
Rules:
- Start from A. Where A and B differ in an ordinary Thai word, use the one that makes sense in the sentence, usually B.
""" + RULES + "- If A is right, copy A unchanged.\n" + TAIL
# Like "two", but still says that A spells English in Thai letters.
SPELL = HEAD + """Two recognizers heard the same speech. Both often write an English term in Thai letters or as a similar-sounding wrong word. A is usually better at English terms, B at ordinary Thai words.
Rules:
- Start from A. Use B to find out what was said where A makes no sense.
""" + RULES + "- If nothing is wrong, copy A unchanged.\n" + TAIL
# The single-text prompt, with B only as a hint.
HINT = ONE.replace("Rules:\n", "Correct A. B is what a second, weaker recognizer heard: use it only to repair words of A that make no sense.\nRules:\n")
SHOTS = [("เปิดอิชชูใหม่ในกิตฮับให้ที", "เปิดอีกชูใหม่ในกิจฮับให้ที", "เปิด issue ใหม่ใน GitHub ให้ที"),
         ("เย็นนี้กินข้าวที่ไนดี", "เย็นนี้กินข้าวที่ไหนดี", "เย็นนี้กินข้าวที่ไหนดี"),
         ("Docker container มันไม่ขึ้น", "ด็อกเตอร์ขอเทนเนอร์มันไม่ขึ้น", "Docker container มันไม่ขึ้น"),
         ("swim package โหลดไม่ด้าย", "สวิงแพ็กเกจโหลดไม่ได้", "Swift package โหลดไม่ได้"),
         ("open the settings page", "โอเพ่นเดอะเซตติ้งเพจ", "open the settings page")]
# The single-text examples are the ones the app uses.
SINGLE = [("เปิดอิชชูใหม่ในกิตฮับให้ที", "เปิด issue ใหม่ใน GitHub ให้ที"), ("เย็นนี้กินข้าวที่ไหนดี", "เย็นนี้กินข้าวที่ไหนดี"),
          ("ด็อกเกอร์คอนเทนเนอร์มันไม่ขึ้น", "Docker container มันไม่ขึ้น"), ("swim package โหลดไม่ได้", "Swift package โหลดไม่ได้")]
pair = lambda a, b: f"A: {a}\nB: {b}"
VARIANTS = {"one": (ONE, SINGLE, lambda a, b: a), "two": (TWO, [(pair(a, b), c) for a, b, c in SHOTS], pair)}

THAI_SHOTS = [(pair(a, b), c) for a, b, c in SHOTS[:2] + [("ด็อกเกอร์คอนเทนเนอร์มันไม่ขึ้น", "ด็อกเตอร์คอนเทนเนอร์มันไม่ขึ้น", SHOTS[2][2])] + SHOTS[3:]]
VARIANTS |= {"spell": (SPELL, THAI_SHOTS, pair), "hint": (HINT, THAI_SHOTS, pair)}
if chosen: VARIANTS = {v: VARIANTS[v] for v in chosen}

def ask(variant, a, b):
    system, shots, form = VARIANTS[variant]
    messages = [{"role": "system", "content": system}]
    for user, reply in shots: messages += [{"role": "user", "content": user}, {"role": "assistant", "content": reply}]
    body = {"messages": messages + [{"role": "user", "content": form(a, b)}], "temperature": 0, "max_tokens": 400,
            "cache_prompt": True, "id_slot": list(VARIANTS).index(variant), "chat_template_kwargs": {"enable_thinking": False}}
    request = urllib.request.Request(f"http://127.0.0.1:{port}/v1/chat/completions", json.dumps(body).encode(), {"Content-Type": "application/json"})
    start = time.perf_counter()
    text = json.load(urllib.request.urlopen(request, timeout=60))["choices"][0]["message"]["content"].strip()
    return (text.rstrip(".") if re.search("[ก-๙]", text) else text), time.perf_counter() - start

def edits(a, b):
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        prev, row[0] = row[0], i
        for j, y in enumerate(b, 1): prev, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, prev + (x != y))
    return row[-1]
everything = lambda s: re.sub(r"[^a-z0-9ก-๛]", "", s.lower().replace("2 วิ", "สองวิ"))
thai = lambda s: re.sub(r"[^ก-๛]", "", everything(s))

def score(texts, want):
    found = total = 0
    for text, w in zip(texts, want):
        for t in re.findall(r"[A-Za-z][A-Za-z-]*", w) if re.search("[ก-๙]", w) else []:
            total += 1; found += bool(re.search(rf"(?<![a-z]){re.escape(t)}(?![a-z])", text, re.I))
    rate = lambda f, ix: sum(edits(f(texts[i]), f(want[i])) for i in ix) / max(1, sum(len(f(want[i])) for i in ix))
    mixed = [i for i, w in enumerate(want) if re.search("[ก-๙]", w)]
    exact = sum(everything(t) == everything(w) for t, w in zip(texts, want))
    return f"terms {found}/{total}  all error {rate(everything, range(len(want))):.1%}  Thai letters error {rate(thai, mixed):.1%}  exact {exact}/{len(want)}"

out, times = {}, {v: [] for v in VARIANTS}
for v in VARIANTS: ask(v, "สวัสดี", "สวัสดี")  # fill the prompt caches
for name, data in json.loads(Path(sets_path).read_text()).items():
    texts = {v: [] for v in VARIANTS}
    for i, (a, b) in enumerate(zip(data["qwen"], data["apple"])):
        for v in list(VARIANTS)[::1 if i % 2 else -1]:  # alternate, so background load hits both alike
            text, took = ask(v, a, b); texts[v].append(text); times[v].append(took)
    out[name] = data | texts
    print(f"\n== {name}")
    if data["want"]:
        for k in ["apple", "qwen", *VARIANTS]: print(f"{k:6}", score(out[name][k], data["want"]))
    for i, results in enumerate(zip(*texts.values())):
        if len(set(map(everything, results))) > 1 or not data["want"]:
            print(f"{i+1:2} want  {data['want'][i] if data['want'] else '?'}\n   qwen  {data['qwen'][i]}\n   apple {data['apple'][i]}")
            for v, x in zip(VARIANTS, results): print(f"   {v:5} {x}")
for v, t in times.items(): print(f"{v}: median {statistics.median(t):.2f}s p90 {sorted(t)[len(t) * 9 // 10]:.2f}s")
Path(out_path).write_text(json.dumps(out, ensure_ascii=False))
