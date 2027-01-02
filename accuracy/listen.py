"""Runs one Whisper model over the test recordings. Usage: listen.py model translate|transcribe output.json
A model is a file from ggerganov/whisper.cpp, or owner/repository:part-of-the-file-name."""
import csv, json, pathlib, subprocess, sys, tarfile, time, urllib.request
import numpy as np, soundfile as sf

COUNT, RATE = 60, 16000
HF = "https://huggingface.co"
work = pathlib.Path("work/accuracy"); work.mkdir(parents=True, exist_ok=True)

def get(url, name):
    p = work / name
    if not p.exists(): urllib.request.urlretrieve(url, p)
    return p

def table(lang):
    p = get(f"{HF}/datasets/google/fleurs/resolve/main/data/{lang}/test.tsv", f"{lang}.tsv")
    return [r for r in csv.reader(open(p, encoding="utf-8"), delimiter="\t", quoting=csv.QUOTE_NONE)]

def music(n, rng):
    """Chords with a beat: not beautiful, but in the way like a real band."""
    t = np.arange(n) / RATE; out = np.zeros(n)
    roots = [220.0, 174.6, 261.6, 196.0]
    for i in range(int(n / RATE / 0.5) + 1):
        a = int(i * 0.5 * RATE); seg = t[a:a + RATE // 2]
        if not len(seg): break
        env = np.exp(-4 * (seg - seg[0])); f = roots[(i // 4) % 4]
        for m in (1, 1.26, 1.5, 2, 3): out[a:a + len(seg)] += env * np.sin(2 * np.pi * f * m * seg) / m
        out[a:a + len(seg)] += rng.normal(0, 0.5, len(seg)) * np.exp(-30 * (seg - seg[0]))
    return out

def power(x): return np.sqrt(np.mean(x ** 2)) + 1e-9

def prepare():
    english = {r[0]: r[2] for r in table("en_us")}
    rows, seen = [], set()
    for r in table("ja_jp"):
        if r[0] in english and r[0] not in seen: seen.add(r[0]); rows.append(r)
    rows = rows[:COUNT]
    tar = get(f"{HF}/datasets/google/fleurs/resolve/main/data/ja_jp/audio/test.tar.gz", "ja.tar.gz")
    want = {r[1] for r in rows}; sound = {}
    with tarfile.open(tar) as z:
        for m in z:
            name = pathlib.PurePosixPath(m.name).name
            if name in want: x, _ = sf.read(z.extractfile(m), dtype="float32"); sound[name] = x
    rng, items = np.random.default_rng(1), []
    for i, r in enumerate(rows):
        x = sound[r[1]]; crowd = np.zeros(len(x))
        for k in (7, 19, 31, 43): # other people talking at the same time
            y = np.resize(sound[rows[(i + k) % len(rows)][1]], len(x)); crowd += y / power(y)
        noise = music(len(x), rng); noise = noise / power(noise) + 0.5 * crowd / power(crowd)
        loud = x + noise / power(noise) * power(x) * 10 ** (-5 / 20) # the voice is 5 dB louder than the rest
        for kind, y in (("clean", x), ("loud", loud)): sf.write(work / f"{i:03}-{kind}.wav", np.clip(y / (np.abs(y).max() + 1e-9) * 0.9, -1, 1), RATE, subtype="PCM_16")
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", str(work / f"{i:03}-clean.wav"), "-af", "atempo=1.3", str(work / f"{i:03}-fast.wav")], check=True)
        items += [dict(file=f"{i:03}-{k}.wav", kind=k, japanese=r[2], english=english[r[0]]) for k in ("clean", "fast", "loud")]
    return items

if __name__ == "__main__":
    model, task, out = sys.argv[1:]
    items = prepare()
    if model == "tinyasr": # github.com/dkaraush/tinyasr, built by the workflow
        began = time.time()
        lines = subprocess.run(["work/tiny/hear", "work/tiny/ja.tzf", "work/tiny/vad.onnx", "4"] + [str(work / i["file"]) for i in items], check=True, capture_output=True, text=True).stdout.splitlines()
        seconds, read = time.time() - began, json.JSONDecoder()
        for i, l in zip(items, lines, strict=True):
            part, at, words = l.split("\t")[1], 0, []
            while at < len(part): w, at = read.raw_decode(part, at); words += w
            i["heard"] = "".join(w["text"] for w in words).strip()
        json.dump(dict(model=model, task=task, seconds=seconds / len(items), items=items), open(out, "w"), ensure_ascii=False)
        print(model, f"{seconds / len(items):.2f} s per sentence, {sum(not i['heard'] for i in items)} empty")
        for i in items[:6]: print(i["kind"], "|", i["heard"], "|", i["japanese"])
        sys.exit()
    if ":" in model:
        repo, part = model.split(":")
        files = [f["rfilename"] for f in json.load(urllib.request.urlopen(f"{HF}/api/models/{repo}"))["siblings"] if f["rfilename"].endswith(".bin")]
        print("files:", files)
        file = min((f for f in files if part.lower() in f.lower()), key=len)
        path = get(f"{HF}/{repo}/resolve/main/{file}", file.replace("/", "-")); model = file.split("/")[-1]
    else: path = get(f"{HF}/ggerganov/whisper.cpp/resolve/main/{model}", model)
    began = time.time()
    subprocess.run(["work/whisper.cpp/build/bin/whisper-cli", "-m", str(path), "-l", "ja", "-t", "4", "-bs", "1", "-bo", "1", "-nt", "-np", "-otxt"]
                   + (["-tr"] if task == "translate" else []) + [str(work / i["file"]) for i in items], check=True, stdout=subprocess.DEVNULL)
    seconds = time.time() - began
    for i in items: i["heard"] = " ".join((work / (i["file"] + ".txt")).read_text(encoding="utf-8").split())
    json.dump(dict(model=model, task=task, seconds=seconds / len(items), items=items), open(out, "w"), ensure_ascii=False)
    print(model, task, f"{seconds / len(items):.1f} s per sentence")
    for i in items[:3]: print(i["kind"], "|", i["heard"], "|", i["english"])
