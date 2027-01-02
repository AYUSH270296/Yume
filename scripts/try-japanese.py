"""Tries the Japanese engine on a computer: try-japanese.py program folder file.wav... Downloads the models if needed."""
import gzip, json, os, pathlib, subprocess, sys, time, urllib.request
exe, folder, *files = sys.argv[1:]; d = pathlib.Path(folder); d.mkdir(parents=True, exist_ok=True)
def get(url, name):
    if (d / name).exists(): return
    for n in range(8):
        try: b = urllib.request.urlopen(url, timeout=120).read(); break
        except Exception as e: print("again:", e); time.sleep(2 ** n)
    (d / name).write_bytes(gzip.decompress(b) if url.endswith(".gz") else b)
T = "https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models/"
for n in ("ja.tzf", "silero_vad.onnx", "tinylid.bin"): get(T + n + ".gz", n)
get("https://huggingface.co/LiquidAI/LFM2-350M-ENJP-MT-GGUF/resolve/main/LFM2-350M-ENJP-MT-Q5_K_M.gguf", "translate.gguf")
t = time.time(); p = subprocess.Popen([os.path.abspath(exe), "4"], cwd=d, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
first = p.stdout.readline(); print("START", first, round(time.time() - t, 1), "s", flush=True); bad = first.strip() != b"ready"
for f in files:
    pcm = pathlib.Path(f).read_bytes()[44:]; pcm = pcm[:len(pcm) // 2 * 2]
    for music in (0, 1):
        t = time.time(); p.stdin.write(f"{len(pcm) // 2} {music} 1 1\n".encode() + pcm); p.stdin.flush(); a = p.stdout.readline().decode(); took = time.time() - t
        o = json.loads(a); print("FILE", f, "music", music, round(took, 2), "s for", len(pcm) // 32000, "s", o.get("lang"), o.get("sure"), flush=True)
        for l in o["lines"]: print("  LINE", l["s"], l["e"], l["ja"].encode("unicode_escape").decode() if os.name == "nt" else l["ja"], "|", l["en"])
        text = " ".join(l["en"] for l in o["lines"])
        for w in ["evening", "cold", "tea", "Kyoto"] if "speech" in f else []:
            if w not in text: print("  MISSING", w); bad = True
p.stdin.close(); p.wait(20); sys.exit(bad)
