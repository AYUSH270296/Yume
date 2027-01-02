"""Makes short Japanese test clips with an open-source voice (Open JTalk): speech.wav and speech-band.wav. Needs pyopenjtalk-plus, numpy."""
import sys, wave, pathlib
import numpy as np, pyopenjtalk
out = pathlib.Path(sys.argv[1]); parts = []
for t in ("こんばんは。今日はとても寒いですね。", "お茶を飲みませんか。", "明日は友達と一緒に京都へ行きます。"):
    x, rate = pyopenjtalk.tts(t); k = rate // 16000
    x = np.convolve(x, np.ones(k) / k, "same")[::k] if rate % 16000 == 0 else np.interp(np.arange(0, len(x), rate / 16000), np.arange(len(x)), x)
    parts += [x / np.abs(x).max() * 0.6, np.zeros(14000)]
x = np.concatenate(parts); t = np.arange(len(x)) / 16000
band = sum(np.sin(2 * np.pi * f * t) for f in (220, 277, 330)) * (0.4 + 0.6 * np.exp(-5 * (t % 0.5))) * 0.06
for name, y in (("speech", x), ("speech-band", x + band)):
    with wave.open(str(out / f"{name}.wav"), "wb") as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000); w.writeframes((np.clip(y, -1, 1) * 32767).astype("<i2").tobytes())
