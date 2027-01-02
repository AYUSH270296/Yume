"""Does TinyASR skip sentences? It hears the test recordings alone, and two or three in a row with pauses, as in a show.
Usage: skips.py setting..., where a setting is - or what singing.py takes after tinyasr@."""
import json, os, subprocess, sys, unicodedata
import numpy as np, soundfile as sf
from listen import RATE, music, power, prepare, work

letters = lambda s: "".join(c for c in unicodedata.normalize("NFKC", s) if c.isalnum())
def distance(a, b):
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        last, row[0] = row[0], i
        for j, y in enumerate(b, 1): last, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, last + (x != y))
    return row[-1]
items, rng = prepare(), np.random.default_rng(2)
read = {i["file"]: sf.read(work / i["file"], dtype="float32")[0] for i in items}
clean = [i for i in items if i["kind"] == "clean"]; fast = [i for i in items if i["kind"] == "fast"]
for n, source in ((2, clean), (3, fast)):
    for k in range(0, len(source) - n + 1, n):
        parts, text = [], ""
        for i in source[k:k + n]:
            parts += [read[i["file"]], rng.normal(0, 0.001, int(RATE * rng.uniform(0.4, 1.6))).astype("float32")]; text += i["japanese"]
        x = np.concatenate(parts)[:28 * RATE]
        if sum(len(p) for p in parts[:-1]) > 28 * RATE: continue
        b = music(len(x), rng); b = b / power(b) * power(x) * 10 ** (-8 / 20)
        for kind, y in ((f"{n} in a row", x), (f"{n} with a band", x + b)):
            f = f"row-{n}-{k}-{kind[-4:].strip()}.wav"; sf.write(work / f, np.clip(y / np.abs(y).max() * 0.9, -1, 1), RATE, subtype="PCM_16")
            items.append(dict(file=f, kind=kind, japanese=text))
kinds = list(dict.fromkeys(i["kind"] for i in items))
table = ["| Setting | " + " | ".join(kinds) + " |", "|---|" + "---|" * len(kinds)]
for setting in sys.argv[1:]:
    env = dict(os.environ, **(dict(zip(("TINY_VAD", "CUT"), setting.split("@"))) if setting != "-" else {}))
    out = subprocess.run(["work/tiny/hear", "work/tiny/ja.tzf", "work/tiny/vad.onnx", "4"] + [str(work / i["file"]) for i in items], check=True, capture_output=True, text=True, env=env).stdout.splitlines()
    d, sums = json.JSONDecoder(), {k: [0, 0] for k in kinds}
    for i, l in zip(items, out, strict=True):
        part, at, w = l.split("\t")[1], 0, []
        while at < len(part): v, at = d.raw_decode(part, at); w += v
        a, b = letters("".join(q["text"] for q in w)), letters(i["japanese"])
        sums[i["kind"]][0] += min(distance(a, b), len(b)); sums[i["kind"]][1] += len(b)
    table.append(f"| {setting} | " + " | ".join(f"{100 * a / b:.1f}%" for a, b in sums.values()) + " |"); print(table[-1], flush=True)
print("\n".join(table))
if "GITHUB_STEP_SUMMARY" in os.environ: open(os.environ["GITHUB_STEP_SUMMARY"], "a").write("\n".join(table))
