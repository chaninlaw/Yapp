"""Baseline without an LLM: replace known Thai spellings of terms. usage: mapping.py <raw.json>"""
import json, re, sys
from pathlib import Path
source = (Path(__file__).parent / "../input-method/Spellings.swift").read_text().split("thaiSpellings")[1].split("\n]")[0]
pairs = [(thai, term) for term, block in re.findall(r'"([^"]+)": \[([^\]]*)\]', source)
         for thai in re.findall(r'"([^"]+)"', block)]
for name, texts in json.loads(Path(sys.argv[1]).read_text()).items():
    print("==", name)
    for text in texts:
        out = text
        for thai, term in sorted(pairs, key=lambda p: -len(p[0])): out = re.sub(thai + "(?![\u0e31\u0e34-\u0e3a\u0e47-\u0e4e]|[ก-ฮ]\u0e4c)", f" {term} ", out)
        print(re.sub(" +", " ", out).strip())
