"""Translates lines with the Japanese engine: try-text.py program folder"""
import os, shutil, subprocess, sys
L = ["第十五代将軍、徳川慶喜が大政奉還を行いました。", "昌幸と信繁は、紀州九度山に蟄居となりました。", "銭形平次親分、下手人はあいつに違いありません。", "御用だ、御用だ。", "町奉行所の岡っ引きが、浪人を捕まえた。", "私は医者です。", "だから俺はいい子なんだよ。",
     "こちらは、お賽銭箱の前です。", "黒い傷がたくさんついています。", "初詣の参拝者数が日本一として有名な明治神宮。", "投げられたお賽銭が当たって、傷がついたのです。", "表には傷がありますが、裏を見ると傷はありません。", "明治神宮は夫婦円満や縁結びのご利益があるといわれる。",
     "この鳥居は、樹齢千五百年のヒノキで作られています。", "二礼二拍手一礼でお参りします。", "循環型社会へ、太平洋セメントは資源を循環させています。", "資産、不動産、信託のことなら、ご相談ください。", "I stick to the mirror and you got an easy day", "お客様の95点とが、効果を実感しています。", "支持率は42.5セントでした。", "95-0の人が満足しています。", "体重は95kgです。", "何言ってんだよお前ら。普通、大か長島じゃないのか。", "レコちゃんが女監督になったら、オーナー健康は俺に任せてくれ。", "掛け布団を干してください。", "かっ飛ばせ。", "昭憲皇太后と明治天皇をお祀りしています。"]
shutil.copy(os.path.join(os.path.dirname(os.path.abspath(__file__)), "words.txt"), sys.argv[2])
p = subprocess.run([os.path.abspath(sys.argv[1]), "4", "text"], cwd=sys.argv[2], input="\n".join(L) + "\n", capture_output=True, text=True, encoding="utf-8")
for a, b in zip(L, p.stdout.splitlines()[1:]): print("TEXT", a.encode("unicode_escape").decode() if os.name == "nt" else a, "|", b)
