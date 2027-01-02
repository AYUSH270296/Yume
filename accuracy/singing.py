"""How well is singing written down? Usage: singing.py folder-of-PJS model...
PJS: 100 short Japanese songs with known words, CC BY-SA 4.0, by Junya Koguchi and Shinnosuke Takamichi.
A model is a ggml file of whisper.cpp, or tinyasr@on,off with the limits of its voice detector."""
import json, os, pathlib, re, subprocess, sys, time, unicodedata, urllib.request
import numpy as np, soundfile as sf

args = sys.argv[1:]
text = open("accuracy/listen.py", encoding="utf-8").read() # the band is the one of the other test
space = dict(np=np, RATE=16000); exec(text[text.index("def music("):text.index("def prepare(")], space); music, power = space["music"], space["power"]

COUNT = int(os.environ.get("COUNT", 30)); root = pathlib.Path(args[0]); work = pathlib.Path("work/singing"); work.mkdir(parents=True, exist_ok=True)
songs = sorted(p for p in root.rglob("*.wav") if "song" in p.name.lower())
print(len(songs), "songs;", *sorted(str(p.relative_to(root)) for p in songs[0].parent.iterdir())[:12], flush=True)
def words(p):
    t = [q for q in p.parent.glob("*.txt")]
    return re.sub(r"\s+", "", t[0].read_text(encoding="utf-8")) if t else ""
rng, items = np.random.default_rng(2), []
for p in songs:
    if len(items) >= COUNT * 3: break
    w = words(p)
    if not w: continue
    x, r = sf.read(p, dtype="float32"); x = x.mean(1) if x.ndim > 1 else x
    flat = work / (p.stem + "-16k.wav"); sf.write(work / "in.wav", x, r)
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", str(work / "in.wav"), "-ar", "16000", "-ac", "1", str(flat)], check=True)
    x, _ = sf.read(flat, dtype="float32"); m = music(len(x), rng); m = m / power(m) * power(x)
    for kind, y in (("alone", x), ("band", x + 0.7 * m), ("loud band", x + 1.6 * m)):
        f = work / f"{len(items):03}.wav"; sf.write(f, np.clip(y / np.abs(y).max() * 0.9, -1, 1), 16000, subtype="PCM_16"); items.append(dict(file=str(f), kind=kind, words=w, seconds=len(x) / 16000))
print(len(items), "recordings,", round(np.mean([i["seconds"] for i in items]), 1), "s each; first words:", items[0]["words"], flush=True)

def letters(s): return [c for c in unicodedata.normalize("NFKC", s) if c.isalnum()]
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
        env = dict(os.environ, **({"TINY_VAD": model.split("@")[1]} if "@" in model else {}))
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
        k = [(letters(h), letters(i["words"])) for h, i in zip(heard, items) if i["kind"] == kind]
        cell.append(100 * sum(min(distance(a, b), len(b)) for a, b in k) / sum(len(b) for _, b in k))
    table.append(f"| {model} | " + " | ".join(f"{c:.0f}%" for c in cell) + f" | {sum(not letters(h) for h in heard)} of {len(items)} | {took:.1f} |")
    for n in (0, 1, 2, 9, 10, 11): print(model, "|", items[n]["kind"], "|", items[n]["words"], "|", heard[n], flush=True)
    print(table[-1], flush=True)
print("\n".join(table))
if "GITHUB_STEP_SUMMARY" in os.environ: open(os.environ["GITHUB_STEP_SUMMARY"], "a").write("\n".join(table))
