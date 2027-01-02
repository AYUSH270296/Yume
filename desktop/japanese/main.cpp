// The Japanese engine of Yume for computers: TinyASR writes down what is said, LFM2 translates it to English.
// Usage: japanese threads, in the folder with ja.tzf, silero_vad.onnx, tinylid.bin and translate.gguf.
// It says "ready" and then answers requests. A request is a line "samples music translate detect" and the sound as 16 bit,
// 16 kHz mono. The answer is one line of JSON: {"lang":"ja","sure":0.95,"lines":[{"s":0.1,"e":2.5,"ja":"...","en":"..."}]}
// The iPhone app does the same in ios/Yume/Japanese.swift.
#include <cmath>
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <regex>
#include <string>
#include <unordered_map>
#include <vector>
#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#endif
#include "llama.h"
extern "C" {
#include "tinyasr.h"
#include "tinylid.h"
}

struct Line { std::string text; double start, end; };

// What words.txt and my-words.txt say, see there.
struct Words {
  std::string expect;
  std::vector<std::pair<std::wregex, std::wstring>> heard;
  std::vector<std::pair<std::string, std::string>> english;
  static std::wstring wide(const std::string &s) { // all letters in question have at most 16 bits
    std::wstring w;
    for (size_t i = 0; i < s.size();) {
      unsigned c = (unsigned char)s[i++]; int more = c >= 0xF0 ? 3 : c >= 0xE0 ? 2 : c >= 0xC0 ? 1 : 0;
      if (more) c &= 0x3F >> more;
      while (more-- && i < s.size()) c = c << 6 | (s[i++] & 0x3F);
      if (c > 0xFFFF) c = '?';
      w += (wchar_t)c;
    }
    return w;
  }
  static std::string narrow(const std::wstring &w) {
    std::string s;
    for (wchar_t x : w) { unsigned c = (unsigned)x & 0xFFFF; if (c < 0x80) s += (char)c; else if (c < 0x800) { s += (char)(0xC0 | c >> 6); s += (char)(0x80 | (c & 63)); } else { s += (char)(0xE0 | c >> 12); s += (char)(0x80 | (c >> 6 & 63)); s += (char)(0x80 | (c & 63)); } }
    return s;
  }
  static std::string trim(std::string s) {
    size_t a = s.find_first_not_of(" \t\r\n"), b = s.find_last_not_of(" \t\r\n"); return a == std::string::npos ? "" : s.substr(a, b - a + 1);
  }
  void read(const char *name) {
    FILE *f = fopen(name, "rb"); if (!f) return;
    char line[1000];
    while (fgets(line, sizeof line, f)) {
      std::string l = line; if (!l.compare(0, 3, "\xEF\xBB\xBF")) l.erase(0, 3);
      l = trim(l); if (l.empty() || l[0] == '#') continue;
      size_t eq = l.find(" = "), to = l.find(" > ");
      if (eq != std::string::npos) { try { heard.push_back({std::wregex(wide(trim(l.substr(0, eq)))), wide(trim(l.substr(eq + 3)))}); } catch (...) { fprintf(stderr, "words: cannot read \"%s\"\n", l.c_str()); } }
      else if (to != std::string::npos) english.push_back({trim(l.substr(0, to)), trim(l.substr(to + 3))});
      else expect += l + "\n";
    }
    fclose(f);
    std::stable_sort(english.begin(), english.end(), [](auto &a, auto &b) { return a.first.size() > b.first.size(); });
  }
  std::string meant(const std::string &s) const { std::wstring w = wide(s); for (auto &h : heard) w = std::regex_replace(w, h.first, h.second); return narrow(w); }
  std::string named(std::string s) const {
    for (auto &n : english) for (size_t i = 0; (i = s.find(n.first, i)) != std::string::npos;) {
      std::string w = n.second; if (i) w = " " + w; if (i + n.first.size() < s.size()) w += " ";
      s.replace(i, n.first.size(), w); i += w.size();
    }
    return s;
  }
};
static Words known_words;

static size_t letters(const std::string &s) { size_t n = 0; for (char c : s) n += (c & 0xC0) != 0x80; return n; }
static bool ends(const std::string &s, const char *t) { size_t n = strlen(t); return s.size() >= n && !s.compare(s.size() - n, n, t); }
static bool finished(const std::string &s) { for (const char *m : {"。", "！", "？", "!", "?", "…"}) if (ends(s, m)) return true; return false; }

// What TinyASR returns: [{"text":"...","start":0.12,"end":1.5}, ...]
static void words(const char *json, double from, double to, std::vector<Line> &out) {
  const char *p = json;
  while ((p = strstr(p, "\"text\":\""))) {
    Line l{"", 0, 0};
    for (p += 8; *p && *p != '"'; p++) {
      if (*p != '\\') { l.text += *p; continue; }
      if (!*++p) break;
      if (*p == 'n' || *p == 't' || *p == 'r') l.text += ' ';
      else if (*p == 'u') { for (int i = 0; i < 4 && p[1]; i++) p++; } // only control characters are written like this
      else l.text += *p;
    }
    const char *s = strstr(p, "\"start\":"), *e = strstr(p, "\"end\":");
    if (!s || !e) break;
    l.start = from + atof(s + 8);
    l.end = from + atof(e + 6);
    if (l.end > to) l.end = to;
    out.push_back(l);
    p = e;
  }
}

static bool hear(tinyasr_models *m, const float *x, const std::vector<std::pair<size_t, size_t>> &parts, std::vector<Line> &out) {
  char err[512] = "";
  for (auto &p : parts) {
    if (p.second <= p.first) continue;
    tinyasr_file *f = tinyasr_file_new(m, "ja", 0, err, sizeof err);
    if (!f) { fprintf(stderr, "%s\n", err); return false; }
    if (!known_words.expect.empty()) tinyasr_file_set_phrases(f, known_words.expect.c_str(), 2);
    double from = p.first / 16000.0, to = p.second / 16000.0;
    tinyasr_file_push(f, x + p.first, p.second - p.first);
    while (const char *w = tinyasr_file_next(f)) words(w, from, to, out);
    tinyasr_file_finish(f);
    while (const char *w = tinyasr_file_next(f)) words(w, from, to, out);
    tinyasr_file_free(f);
  }
  return true;
}

static bool latin(char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '\'' || c == ','; }
// A line that is already in English, as in many songs.
static bool foreign(const std::string &s) { size_t n = 0, all = 0; for (char c : s) { n += latin(c); all += (c & 0xC0) != 0x80 && c != ' '; } return all > 3 && n * 10 > all * 7; }

// Several sentences in one go confuse the translator, so each gets its own line and its share of the time.
static std::vector<Line> apart(const Line &l) {
  std::vector<Line> out; size_t from = 0, n = l.text.size(); double all = (double)letters(l.text), done = 0;
  for (size_t i = 0; i < n;) {
    size_t k = 1; while (i + k < n && (l.text[i + k] & 0xC0) == 0x80) k++;
    bool end = finished(l.text.substr(i, k)); i += k;
    if (i < n) {
      size_t m = 1; while (i + m < n && (l.text[i + m] & 0xC0) == 0x80) m++;
      std::string next = l.text.substr(i, m);
      if (!end || finished(next) || next == "」" || next == "』") continue;
    }
    std::string s = l.text.substr(from, i - from); double t = done + (double)letters(s), len = l.end - l.start;
    size_t a = s.find_first_not_of(' ');
    if (a != std::string::npos) out.push_back({s.substr(a), l.start + len * done / all, l.start + len * t / all});
    done = t; from = i;
  }
  return out;
}

static std::vector<Line> sentences(const std::vector<Line> &all, bool music) {
  std::vector<Line> out;
  for (Line w : all) {
    size_t a = w.text.find_first_not_of(". \n"), b = w.text.find_last_not_of(". \n");
    if (a == std::string::npos) continue;
    w.text = known_words.meant(w.text.substr(a, b - a + 1));
    for (const Line &w : apart(w))
    if (!out.empty() && !finished(out.back().text) && w.start - out.back().end < 0.8 && letters(out.back().text) + letters(w.text) < 60) {
      if (latin(out.back().text.back()) && latin(w.text[0])) out.back().text += ' '; // English words in a song
      out.back().text += w.text; out.back().end = w.end;
    } else out.push_back(w);
  }
  // From music without a voice it writes "yes" or "mm", and nothing else. Someone who says it needs more than a moment.
  std::vector<Line> good;
  for (auto &l : out) {
    std::string bare = l.text;
    for (const char *m : {"。", "、", "！", "？", "…", "!", "?", ".", " "}) for (size_t i; (i = bare.find(m)) != std::string::npos;) bare.erase(i, strlen(m));
    bool filler = bare.empty();
    for (const char *m : {"はい", "うん", "ん", "はいはい", "うんうん", "ああ", "あ"}) filler |= bare == m;
    if (!(filler && (music || l.end - l.start < 0.15))) good.push_back(l);
  }
  return good;
}

// Long explanations in brackets do not belong in a subtitle.
static void brief(std::string &s) {
  for (size_t a = 0; (a = s.find(" (", a)) != std::string::npos;) { size_t b = s.find(')', a); if (b == std::string::npos) return; if (b - a > 50) s.erase(a, b - a + 1); else a = b; }
}
// "i'm" and "i " in the middle of a line
static void capital(std::string &s) {
  for (size_t i = 0; i < s.size(); i++) {
    bool before = i == 0 || s[i - 1] == ' ' || s[i - 1] == '"' || s[i - 1] == '-', after = i + 1 == s.size() || strchr(" ',.!?", s[i + 1]);
    if (s[i] == 'i' && before && after && s.compare(i, 4, "i.e.")) s[i] = 'I';
    if (i > 1 && s[i - 1] == ' ' && strchr(".!?", s[i - 2]) && s[i] >= 'a' && s[i] <= 'z' && !(i > 2 && s[i - 3] == '.')) s[i] -= 32;
  }
}

struct Translator {
  llama_model *model = nullptr; llama_context *ctx = nullptr; const llama_vocab *vocab = nullptr; llama_sampler *sampler = nullptr;
  std::unordered_map<std::string, std::string> known; // what was translated a moment ago, for choruses
  bool open(const char *file, int threads) {
    llama_log_set([](ggml_log_level, const char *, void *) {}, nullptr);
    llama_backend_init();
    auto mp = llama_model_default_params(); mp.n_gpu_layers = 0;
    if (!(model = llama_model_load_from_file(file, mp))) return false;
    auto cp = llama_context_default_params(); cp.n_ctx = 1024; cp.n_batch = 512; cp.n_threads = cp.n_threads_batch = threads;
    if (!(ctx = llama_init_from_model(model, cp))) return false;
    vocab = llama_model_get_vocab(model);
    sampler = llama_sampler_chain_init(llama_sampler_chain_default_params());
    // Only English may come out: no Japanese, Chinese or Korean letters ("circulating" once came as 循ulating).
    std::vector<llama_logit_bias> never; int all = llama_vocab_n_tokens(vocab);
    for (llama_token t = 0; t < all; t++) {
      char piece[256]; int c = llama_token_to_piece(vocab, t, piece, sizeof piece, 0, false);
      for (int i = 0; i < c; i++) if ((unsigned char)piece[i] >= 0xE3) { never.push_back({t, -INFINITY}); break; }
    }
    llama_sampler_chain_add(sampler, llama_sampler_init_logit_bias(all, (int)never.size(), never.data()));
    llama_sampler_chain_add(sampler, llama_sampler_init_greedy());
    return true;
  }
  std::string english(const std::string &text) {
    if (foreign(text)) { std::string same = text; capital(same); if (same[0] >= 'a' && same[0] <= 'z') same[0] -= 32; return same; }
    auto it = known.find(text); if (it != known.end()) return it->second;
    std::string in = "<|startoftext|><|im_start|>system\nTranslate to English.<|im_end|>\n<|im_start|>user\n" + known_words.named(text) + "<|im_end|>\n<|im_start|>assistant\n", out;
    std::vector<llama_token> t(in.size() + 8);
    int n = llama_tokenize(vocab, in.data(), (int)in.size(), t.data(), (int)t.size(), false, true);
    if (n <= 0 || n > 500) return "";
    llama_memory_clear(llama_get_memory(ctx), true);
    if (llama_decode(ctx, llama_batch_get_one(t.data(), n))) return "";
    int most = (int)letters(text) * 3 + 30; if (most > 240) most = 240;
    for (int i = 0; i < most; i++) {
      llama_token k = llama_sampler_sample(sampler, ctx, -1);
      if (llama_vocab_is_eog(vocab, k)) break;
      char piece[256]; int c = llama_token_to_piece(vocab, k, piece, sizeof piece, 0, false);
      if (c > 0) out.append(piece, c);
      if (llama_decode(ctx, llama_batch_get_one(&k, 1))) break;
    }
    for (char &c : out) if (c == '\n') c = ' ';
    while (!out.empty() && (out[0] == ' ' || out[0] == '-')) out.erase(0, 1);
    if (!out.empty() && out[0] >= 'a' && out[0] <= 'z') out[0] -= 32;
    for (size_t i; (i = out.find(" ,")) != std::string::npos;) out.erase(i, 1); // left by names
    brief(out); capital(out);
    if (known.size() > 300) known.clear();
    return known[text] = out;
  }
};

static std::string quoted(const std::string &s) {
  std::string o = "\"";
  for (unsigned char c : s) { if (c == '"' || c == '\\') o += '\\'; if (c >= 32) o += (char)c; }
  return o + "\"";
}

static std::vector<uint8_t> file(const char *name) {
  std::vector<uint8_t> b; FILE *f = fopen(name, "rb"); if (!f) return b;
  uint8_t part[65536]; size_t n; while ((n = fread(part, 1, sizeof part, f))) b.insert(b.end(), part, part + n);
  fclose(f); return b;
}

int main(int c, char **v) {
#ifdef _WIN32
  _setmode(_fileno(stdin), _O_BINARY); _setmode(_fileno(stdout), _O_BINARY);
#endif
  int threads = c > 1 ? atoi(v[1]) : 4; if (threads < 1) threads = 1;
  char err[512] = "";
  tinyasr_models *ear = tinyasr_load_file("ja.tzf", "silero_vad.onnx", err, sizeof err);
  if (!ear) { fprintf(stderr, "japanese model: %s\n", err); return 1; }
  tinyasr_set_threads(ear, threads);
  auto lid = file("tinylid.bin"), vad = file("silero_vad.onnx");
  auto *guide = tinylid_load(lid.data(), lid.size());
  if (guide) tinylid_set_vad(guide, vad.data(), vad.size());
  Translator tr;
  if (!tr.open("translate.gguf", threads)) { fprintf(stderr, "the translator could not be loaded\n"); return 1; }
  if (tr.english("今日はとても寒いですね。").find("cold") == std::string::npos) { fprintf(stderr, "the translator gives no sensible answer\n"); return 1; }
  known_words.read("words.txt"); known_words.read("my-words.txt");
  puts("ready"); fflush(stdout);
  char head[4000];
  if (c > 2 && !strcmp(v[2], "text")) { // for tests: translates lines of text
    while (fgets(head, sizeof head, stdin)) { head[strcspn(head, "\r\n")] = 0; printf("%s\n", tr.english(known_words.meant(head)).c_str()); fflush(stdout); }
    return 0;
  }
  while (fgets(head, sizeof head, stdin)) {
    unsigned n = 0; int music = 0, translate = 1, detect = 0;
    if (sscanf(head, "%u %d %d %d", &n, &music, &translate, &detect) != 4 || n > 16000u * 120) return 2;
    std::vector<int16_t> s(n); if (fread(s.data(), 2, n, stdin) != n) return 2;
    std::vector<float> x(n); for (unsigned i = 0; i < n; i++) x[i] = s[i] / 32768.f;
    std::string out = "{";
    if (detect && guide && n) {
      char name[32] = ""; float p = 0;
      if (tinylid_detect(guide, x.data(), n, "ja,en,ko,zh,es,fr,de,it,pt,ru,hi,th,vi,id", name, sizeof name, &p) == 1) { char b[80]; snprintf(b, sizeof b, "\"lang\":\"%s\",\"sure\":%.3f,", name, p); out += b; }
    }
    // With several short sentences and pauses in one go TinyASR sometimes skips some of them. But songs, and talk in a crowd,
    // are understood better in one go. So everything is heard both ways, and the pieces are used only when they have clearly
    // more words. The voice detector does not know singing, so it is off for music.
    std::vector<Line> whole, cut;
    uint32_t pairs[400]; std::vector<std::pair<size_t, size_t>> parts;
    if (n) {
      size_t k = tinyasr_utterances(ear, x.data(), n, 0.3f, 0.2f, 0.4f, music ? 10 : 12, music ? 1 : 0, pairs, 200);
      for (size_t i = 0; i < k; i++) parts.push_back({pairs[2 * i], pairs[2 * i + 1] < n ? pairs[2 * i + 1] : n});
      tinyasr_set_vad(ear, music ? 0 : 0.1f, music ? 0 : 0.05f);
      hear(ear, x.data(), {{0, n}}, whole);
      if (parts.size() > 1) hear(ear, x.data(), parts, cut);
      size_t a = 0, b = 0; for (auto &l : whole) a += letters(l.text); for (auto &l : cut) b += letters(l.text);
      if (b > a * 1.5 + 3) whole = cut;
    }
    out += "\"lines\":[";
    bool first = true;
    for (auto &l : sentences(whole, music)) {
      char b[80]; snprintf(b, sizeof b, "%s{\"s\":%.2f,\"e\":%.2f,\"ja\":", first ? "" : ",", l.start, l.end);
      out += b + quoted(l.text) + ",\"en\":" + quoted(translate ? tr.english(l.text) : "") + "}"; first = false;
    }
    out += "]}\n";
    fwrite(out.data(), 1, out.size(), stdout); fflush(stdout);
  }
  return 0;
}
