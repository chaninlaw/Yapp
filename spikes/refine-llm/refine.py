"""Correct raw transcripts with a local LLM behind llama-server.
usage: refine.py <port> <label> <raw.json> [glossary]    raw.json: {"source name": [texts]}
Raw texts come from private recordings, so keep that file out of the repo."""
import json, re, sys, time, urllib.request
from pathlib import Path

port, label, raw_path, *only = sys.argv[1:]
here = Path(__file__).parent
expected = Path(only[1] if len(only) > 1 else here / "../input-method/sentences.txt").read_text().strip().split("\n")
swift = (here / "../input-method/Recognizer.swift").read_text()
glossary = re.findall(r'"([^"]+)"', swift.split("let techTerms = [")[1].split("]")[0])
# Terms are the Latin words of sentences that also contain Thai.
SPOKEN = [re.findall(r"[A-Za-z][A-Za-z-]*", s) if re.search("[ก-๙]", s) else [] for s in expected]
TOTAL = sum(map(len, SPOKEN))

BASE = """You correct speech-to-text output from a Thai programmer who mixes Thai with English technical terms.
The recognizer often writes an English term in Thai letters or as a similar-sounding wrong word.
Rules:
- Restore English technical terms to their normal English spelling.
- Fix a wrong word only when it sounds like the right one and the sentence needs it.
- Never translate, rephrase, add or remove words. Keep all other Thai exactly as it is.
- If nothing is wrong, set needs_fix to false and copy the text unchanged.
Current app: Cursor (code editor). User's occupation: software developer."""
# Examples share no sentence and no spoken term with the test set.
SHOTS = [("เปิดอิชชูใหม่ในกิตฮับให้ที", True, "เปิด issue ใหม่ใน GitHub ให้ที"),
         ("เย็นนี้กินข้าวที่ไหนดี", False, "เย็นนี้กินข้าวที่ไหนดี"),
         ("ด็อกเกอร์คอนเทนเนอร์มันไม่ขึ้น", True, "Docker container มันไม่ขึ้น"),
         ("swim package โหลดไม่ได้", True, "Swift package โหลดไม่ได้")]
SCHEMA = {"type": "object", "properties": {"needs_fix": {"type": "boolean"}, "text": {"type": "string"}},
          "required": ["needs_fix", "text"], "additionalProperties": False}

def ask(text, system):
    messages = [{"role": "system", "content": system}]
    for heard, fix, right in SHOTS:
        messages += [{"role": "user", "content": heard}, {"role": "assistant", "content":
                     json.dumps({"needs_fix": fix, "text": right}, ensure_ascii=False)}]
    body = {"messages": messages + [{"role": "user", "content": text}], "temperature": 0,
            "max_tokens": 200, "cache_prompt": True,
            "chat_template_kwargs": {"enable_thinking": False},
            "response_format": {"type": "json_schema", "json_schema": {"name": "fix", "schema": SCHEMA}}}
    request = urllib.request.Request(f"http://127.0.0.1:{port}/v1/chat/completions",
                                     json.dumps(body).encode(), {"Content-Type": "application/json"})
    start = time.perf_counter()
    content = json.load(urllib.request.urlopen(request, timeout=60))["choices"][0]["message"]["content"]
    took = time.perf_counter() - start
    try: answer = json.loads(content)
    except ValueError: return None, "BAD JSON " + content, took
    return answer["needs_fix"], answer["text"], took

def hits(text, terms):
    return {t for t in terms if re.search(rf"(?<![a-z]){re.escape(t)}(?![a-z])", text, re.I)}

same = lambda a, b: re.sub(r"\s", "", a).lower() == re.sub(r"\s", "", b).lower()
results = {}
sources = json.loads(Path(raw_path).read_text()) | {"already correct": expected}
for name, system in {"glossary": BASE + "\nLikely terms: " + ", ".join(glossary), "no glossary": BASE}.items():
    if only and name != only[0]: continue
    ask("สวัสดี", system)  # fill the prompt cache, as a running app would
    for source, texts in sources.items():
        before = after = broke = exact = 0; times = []; outs = []
        print(f"\n== {label} | {name} | {source}")
        for i, text in enumerate(texts):
            fix, out, took = ask(text, system); times.append(took); outs.append(out)
            b, a = hits(text, SPOKEN[i]), hits(out, SPOKEN[i])
            before += len(b); after += len(a); broke += len(b - a); exact += same(out, expected[i])
            print(f"{i+1:2} {took:.2f}s fix={fix!s:5} {text.strip()}  ->  {out.strip()}")
        results[f"{source} | {name}"] = {"texts": outs, "seconds": times[:]}
        times.sort()
        print(f"RESULT {label} | {name} | {source}: terms {before}->{after}/{TOTAL}, broke {broke}, "
              f"sentences exact {exact}/{len(texts)}, median {times[len(times) // 2]:.2f}s max {times[-1]:.2f}s")
if len(only) > 2: Path(only[2]).write_text(json.dumps(results, ensure_ascii=False))
