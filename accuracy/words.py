"""Does a list of names and history words help the small translator? Translates the same lines in three ways:
plain; with the words replaced by English before translating; with the words given in the instruction."""
import json, os, subprocess, time, urllib.request
WORDS = {"大政奉還": "the return of power to the Emperor", "将軍": "shogun", "蟄居": "house arrest", "銭形平次": "Zenigata Heiji", "岡っ引き": "detective", "徳川慶喜": "Tokugawa Yoshinobu", "九度山": "Kudoyama",
    "紀州": "Kishu", "信繁": "Nobushige", "昌幸": "Masayuki", "真田丸": "Sanada Maru", "関ヶ原": "Sekigahara", "水戸黄門": "Mito Komon", "印籠": "seal case", "奉行": "magistrate", "町奉行": "town magistrate", "下手人": "culprit",
    "親分": "boss", "御用だ": "You are under arrest", "殿": "my lord", "家老": "chief retainer", "切腹": "seppuku", "浪人": "ronin", "大河ドラマ": "the Taiga drama", "明治神宮": "Meiji Shrine", "天皇": "the Emperor", "幕府": "the shogunate", "織田信長": "Oda Nobunaga"}
LINES = ["第十五代将軍、徳川慶喜が大政奉還を行いました。", "昌幸と信繁は、紀州九度山に蟄居となりました。", "銭形平次親分、下手人はあいつに違いありません。", "この印籠が目に入らぬか。", "御用だ、御用だ。", "殿、家老が切腹いたしました。",
    "町奉行所の岡っ引きが、浪人を捕まえた。", "慶応三年、幕府は政権を天皇に返しました。", "真田丸は、2016年の大河ドラマです。", "織田信長は本能寺で討たれました。", "関ヶ原の戦いで石田三成は敗れました。", "親分、大変だ。また人が殺された。",
    "明治神宮には、年に三百万人以上が初詣に訪れます。", "大物が来たぞ。", "そなた、名は何と申す。", "今日はとても寒いですね。", "お茶を飲みませんか。", "私は医者です。", "だから俺はいい子なんだよ。", "殿下はまだお休みです。"]
if os.environ.get("LINES_IN"): LINES = os.environ["LINES_IN"].split("|")
server = subprocess.Popen([os.environ["LLAMA_SERVER"], "-m", "translate.gguf", "--port", "8077", "-c", "2048", "-t", "4"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
def ask(text, system="Translate to English."):
    body = json.dumps({"prompt": f"<|startoftext|><|im_start|>system\n{system}<|im_end|>\n<|im_start|>user\n{text}<|im_end|>\n<|im_start|>assistant\n", "n_predict": 160, "temperature": 0}).encode()
    return json.load(urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:8077/completion", body, {"Content-Type": "application/json"}), timeout=120))["content"].strip()
for _ in range(100):
    try: ask("はい。"); break
    except Exception: time.sleep(1)
for l in LINES:
    used = [w for w in sorted(WORDS, key=len, reverse=True) if w in l]; r = l; seen = []
    for w in used:
        if w in r: r = r.replace(w, f" {WORDS[w]} "); seen.append(w)
    print("JA  ", l); print("  plain ", ask(l))
    if seen:
        print("  words ", ask(r.replace("  ", " ").strip()))
        print("  quote ", ask(l if not seen else __import__("functools").reduce(lambda t, w: t.replace(w, f"「{WORDS[w]}」"), seen, l)))
        print("  list  ", ask(l, "Translate to English. Use these words: " + ", ".join(f"{w} = {WORDS[w]}" for w in seen) + "."))
server.kill()
