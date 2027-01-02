"""How well is singing written down? Usage: singing.py folder model...
The folder holds JSUT-song by Shinnosuke Takamichi and others: 27 Japanese children's songs, and labels with every sound in them.
The recordings are for research and may not be passed on, so only numbers are kept. What a model writes is turned back into sounds
and compared with what was sung. A model is a ggml file of whisper.cpp, or tinyasr@on,off with the limits of its
voice detector, or tinyasr@on,off@on,off,gap,most,1 to cut the recording first, as the iPhone app does."""
import json, os, pathlib, re, subprocess, sys, time, unicodedata, urllib.request
import numpy as np, pyopenjtalk, soundfile as sf

args = sys.argv[1:]
text = open("accuracy/listen.py", encoding="utf-8").read() # the band is the one of the other test
space = dict(np=np, RATE=16000); exec(text[text.index("def music("):text.index("def prepare(")], space); music, power = space["music"], space["power"]

COUNT = int(os.environ.get("COUNT", 30)); root = pathlib.Path(args[0]); work = pathlib.Path("work/singing"); work.mkdir(parents=True, exist_ok=True)
def sounds(l): # long vowels count once, and sounds that differ only in writing are the same
    out = []
    for p in l:
        p = {"cl": "", "pau": "", "sil": "", "br": "", "xx": "", "I": "i", "U": "u", "A": "a", "E": "e", "O": "o"}.get(p, p)
        if p and (not out or out[-1] != p): out.append(p)
    return out
pieces = []
for w in sorted(root.rglob("wav/*.wav")):
    lab = next((l for l in root.rglob(w.stem + ".lab") if ".Apple" not in str(l)), None)
    if not lab: continue
    rows = [(int(a) / 1e7, int(b) / 1e7, re.search(r"-([A-Za-z]+)\+", c)[1]) for a, b, c in (l.split(None, 2) for l in lab.read_text().splitlines() if l.strip())]
    now = []
    for r in rows:
        now.append(r)
        if r[2] in ("pau", "sil", "br") and r[1] - now[0][0] > 15 or r is rows[-1]:
            if 8 < r[1] - now[0][0] < 29: pieces.append((w, now[0][0], r[1], sounds(q[2] for q in now)))
            now = []
rng, items = np.random.default_rng(2), []
step = max(1, len(pieces) // COUNT)
for w, a, b, want in pieces[::step][:COUNT]:
    flat = work / "cut.wav"
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-ss", str(a), "-t", str(b - a), "-i", str(w), "-ar", "16000", "-ac", "1", str(flat)], check=True)
    x, _ = sf.read(flat, dtype="float32"); m = music(len(x), rng); m = m / power(m) * power(x)
    for kind, y in (("alone", x), ("band", x + 0.7 * m), ("loud band", x + 1.6 * m)):
        f = work / f"{len(items):03}.wav"; sf.write(f, np.clip(y / np.abs(y).max() * 0.9, -1, 1), 16000, subtype="PCM_16"); items.append(dict(file=str(f), kind=kind, words=want, seconds=len(x) / 16000))
print(len(pieces), "pieces;",  end=" ")
print(len(items), "recordings,", round(np.mean([i["seconds"] for i in items]), 1), "s each,", sum(len(i["words"]) for i in items) // len(items), "sounds each", flush=True)

def letters(s):
    s = "".join(c for c in unicodedata.normalize("NFKC", s) if c.isalnum() or c in "ー、。")
    return sounds(pyopenjtalk.g2p(s).split()) if s else []
def distance(a, b):
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        last, row[0] = row[0], i
        for j, y in enumerate(b, 1): last, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, last + (x != y))
    return row[-1]
table = ["| Model | Alone | Band | Loud band | Nothing written | Seconds per song |", "|---|---|---|---|---|---|"]
for model in args[1:]:
    began = time.time()
    if model.startswith("tinyasr"):
        env = dict(os.environ, **dict(zip(("TINY_VAD", "CUT"), model.split("@")[1:])))
        out = subprocess.run(["work/tiny/hear", "work/tiny/ja.tzf", "work/tiny/vad.onnx", "4"] + [i["file"] for i in items], check=True, capture_output=True, text=True, env=env).stdout.splitlines()
        heard, d = [], json.JSONDecoder()
        for l in out:
            part, at, w = l.split("\t")[1], 0, []
            while at < len(part): v, at = d.raw_decode(part, at); w += v
            heard.append("".join(q["text"] for q in w))
    else:
        f = work / model
        if not f.exists(): urllib.request.urlretrieve(f"https://huggingface.co/ggerganov/whisper.cpp/resolve/main/{model}", f)
        subprocess.run(["work/whisper.cpp/build/bin/whisper-cli", "-m", str(f), "-l", "ja", "-t", "4", "-bs", "1", "-bo", "1", "-nt", "-np", "-otxt"] + [i["file"] for i in items], check=True, stdout=subprocess.DEVNULL)
        heard = [pathlib.Path(i["file"] + ".txt").read_text(encoding="utf-8").strip() for i in items]
    took = (time.time() - began) / len(items); cell = []
    for kind in ("alone", "band", "loud band"):
        k = [(letters(h), i["words"]) for h, i in zip(heard, items) if i["kind"] == kind]
        cell.append(100 * sum(min(distance(a, b), len(b)) for a, b in k) / sum(len(b) for _, b in k))
    table.append(f"| {model} | " + " | ".join(f"{c:.0f}%" for c in cell) + f" | {sum(not letters(h) for h in heard)} of {len(items)} | {took:.1f} |")
    print(table[-1], flush=True)
print("\n".join(table))
if "GITHUB_STEP_SUMMARY" in os.environ: open(os.environ["GITHUB_STEP_SUMMARY"], "a").write("\n".join(table))
