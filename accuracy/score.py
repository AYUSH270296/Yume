"""Translates what was written down in Japanese, then scores everything. Usage: score.py results/*.json"""
import json, os, pathlib, re, subprocess, sys, time, unicodedata, urllib.request
import sacrebleu
from comet import download_model, load_from_checkpoint

HF = "https://huggingface.co"
TRANSLATORS = {
    "CAT-1.4B": ("mmnga-o/CAT-Translate-1.4b-gguf", None, "Translate the following Japanese text into English.\n\n{}"),
    "CAT-0.8B": ("mradermacher/CAT-Translate-0.8b-GGUF", None, "Translate the following Japanese text into English.\n\n{}"),
    "LFM2-350M": ("LiquidAI/LFM2-350M-ENJP-MT-GGUF", "Translate to English.", "{}"),
}
work = pathlib.Path("work/accuracy"); work.mkdir(parents=True, exist_ok=True)
call = lambda url, data=None: json.load(urllib.request.urlopen(urllib.request.Request(url, json.dumps(data).encode() if data else None, {"Content-Type": "application/json"}), timeout=300))

runs = [json.load(open(f)) for f in sys.argv[1:]]
systems = {}
for r in runs:
    name = re.sub(r"ggml-|\.bin", "", r["model"])
    if r["task"] == "translate": systems[f"{name}, one step"] = (r["items"], [i["heard"] for i in r["items"]], r["seconds"], 0)

for label, (repo, system, prompt) in TRANSLATORS.items():
    try:
        files = [f["rfilename"] for f in call(f"{HF}/api/models/{repo}")["siblings"]]
        name = next(f for want in ("q5_k_m", "q4_k_m", "q8_0") for f in files if f.lower().endswith(".gguf") and want in f.lower())
        path = work / name.split("/")[-1]
        if not path.exists(): urllib.request.urlretrieve(f"{HF}/{repo}/resolve/main/{name}", path)
        print(label, name, path.stat().st_size // 1_000_000, "MB", flush=True)
        server = subprocess.Popen([os.environ["LLAMA_SERVER"], "-m", str(path), "-c", "2048", "-t", "4", "--port", "8091", "--jinja"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for _ in range(120):
            try: call("http://127.0.0.1:8091/health"); break
            except Exception: time.sleep(1)
        for r in runs:
            if r["task"] != "transcribe": continue
            began, out = time.time(), []
            for i in r["items"]:
                m = ([{"role": "system", "content": system}] if system else []) + [{"role": "user", "content": prompt.format(i["heard"])}]
                out.append(call("http://127.0.0.1:8091/v1/chat/completions", dict(messages=m, temperature=0, max_tokens=200))["choices"][0]["message"]["content"].strip())
            systems[f"{re.sub(r'ggml-|.bin', '', r['model'])} + {label}"] = (r["items"], out, r["seconds"], (time.time() - began) / len(out))
        server.terminate(); server.wait()
    except Exception as e: print(label, "failed:", repr(e), flush=True)

def letters(s): return [c for c in unicodedata.normalize("NFKC", s) if c.isalnum()]
def distance(a, b):
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        last, row[0] = row[0], i
        for j, y in enumerate(b, 1): last, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, last + (x != y))
    return row[-1]

comet = load_from_checkpoint(download_model("Unbabel/wmt22-comet-da"))
rows = []
for name, (items, out, listen, translate) in systems.items():
    scores = comet.predict([dict(src=i["japanese"], mt=o or ".", ref=i["english"]) for i, o in zip(items, out)], batch_size=8, gpus=0, progress_bar=False).scores
    cell = {}
    for kind in ("clean", "fast", "loud"):
        k = [n for n, i in enumerate(items) if i["kind"] == kind]
        cell[kind] = 100 * sum(scores[n] for n in k) / len(k)
    refs = [[i["english"] for i in items]]
    rows.append((sum(cell.values()) / 3, name, cell, sacrebleu.corpus_chrf(out, refs).score, sacrebleu.corpus_bleu(out, refs).score, listen, translate))
text = ["| System | Clean | Fast | Music and crowd | All (COMET) | chrF | BLEU | Listening | Translating |", "|---|---|---|---|---|---|---|---|---|"]
for total, name, c, chrf, bleu, listen, translate in sorted(rows, reverse=True):
    text.append(f"| {name} | {c['clean']:.1f} | {c['fast']:.1f} | {c['loud']:.1f} | **{total:.1f}** | {chrf:.1f} | {bleu:.1f} | {listen:.1f} s | {translate:.1f} s |")
text += ["", "Letters heard wrong in Japanese (lower is better):", "", "| Model | Clean | Fast | Music and crowd |", "|---|---|---|---|"]
for r in runs:
    if r["task"] != "transcribe": continue
    e = {}
    for kind in ("clean", "fast", "loud"):
        k = [i for i in r["items"] if i["kind"] == kind]
        e[kind] = 100 * sum(distance(letters(i["heard"]), letters(i["japanese"])) for i in k) / sum(len(letters(i["japanese"])) for i in k)
    text.append(f"| {r['model']} | {e['clean']:.1f}% | {e['fast']:.1f}% | {e['loud']:.1f}% |")
text += ["", "Examples (music and crowd):", ""]
best = [n for _, n, *_ in sorted(rows, reverse=True)][:3] + [n for n in systems if "one step" in n]
for n in (2, 5, 8, 11):
    items = next(iter(systems.values()))[0]; text.append(f"- **Human:** {items[n]['english']}"); text += [f"  - {b}: {systems[b][1][n]}" for b in dict.fromkeys(best)]
pathlib.Path("results.md").write_text("\n".join(text)); print("\n".join(text))
if "GITHUB_STEP_SUMMARY" in os.environ: open(os.environ["GITHUB_STEP_SUMMARY"], "a").write("\n".join(text))
