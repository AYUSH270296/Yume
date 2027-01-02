{
const lines = [
  ["The detective at the town magistrate's office caught a ronin.", "町奉行所の岡っ引きが、浪人を捕まえた。", ""],
  ["If you don't hurry, the train will leave.", "早くしないと電車が出てしまいます。", ""],
  ["Hit it out of the park.", "かっ飛ばせ。", "Literally: make it fly."],
  ["And historically speaking, third base is all about Shige, not Kakefu.", "まあ歴史的に見てもサードは重なもんだな、影ふじゃないぞ。", "It misheard both players' names. Its word list put them right before the translation."],
  ["I mean, I can't beat anyone at baseball theory.", "野球理論なら誰にも負けないんだけど。", "This is the wrong one. He said that nobody beats him."],
];
const $ = id => document.getElementById(id), still = matchMedia("(prefers-reduced-motion: reduce)").matches;
let n = 0;
const show = () => { const [en, ja, note] = lines[n]; $("shot").src = `media/tv-${n + 1}.jpg`; $("en").textContent = en; $("ja").textContent = ja; $("note").textContent = note; };
const turn = () => { n = (n + 1) % lines.length; const g = document.querySelector(".glass"); if (still) return show(); g.classList.add("off"); setTimeout(() => { show(); g.classList.remove("off"); }, 130); };
const heard = () => { const on = $("ja").hidden; $("ja").hidden = !on; $("show").setAttribute("aria-pressed", on); };
$("turn").onclick = turn; $("next").onclick = turn; $("show").onclick = heard;
addEventListener("keydown", e => { if (e.key.toLowerCase() === "j" && !e.metaKey && !e.ctrlKey && !e.altKey) heard(); });
show();
for (let i = 1; i <= lines.length; i++) new Image().src = `media/tv-${i}.jpg`;
$("bars").innerHTML = [["Clear speech", 91], ["Fast talk", 90], ["Loud recordings", 88], ["Singing", 82]].map(([t, v]) => `<dt>${t}</dt><dd><i style="width:${v * 0.78}%"></i>${v} of 100</dd>`).join("");
if (!still) {
  $("welcome").play().catch(() => {});
  new IntersectionObserver(([e]) => e.isIntersecting ? $("lady").play().catch(() => {}) : $("lady").pause(), { threshold: .4 }).observe($("lady"));
}
}
