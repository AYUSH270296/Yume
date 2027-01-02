// hear model vad threads file.wav... : writes what TinyASR hears in 16 kHz mono wav files, one line of JSON words per file.
// CUT=on,off,gap,most,all cuts each file into utterances first. all = 0: where
// somebody talks; 1: everything; 2: also hears it in one go, and prefers that unless the pieces have clearly more words. TINY_VAD=on,off sets the voice detector.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "tinyasr.h"
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static double length(const char *s) { // characters inside "text":"..."
  double n = 0;
  while ((s = strstr(s, "\"text\":\""))) for (s += 8; *s && *s != '"'; s++) n += (*s & 0xC0) != 0x80;
  return n;
}
static double hear(tinyasr_models *m, const float *x, const uint32_t *p, size_t k, char *out) {
  char err[512]; const char *w; *out = 0;
  for (size_t i = 0; i < k; i++) {
    tinyasr_file *r = tinyasr_file_new(m, "ja", 0, err, sizeof err);
    if (!r) { fprintf(stderr, "%s\n", err); exit(3); }
    static char words[65536]; const char *e;
    if ((e = getenv("WORDS"))) { // a file with the words to expect
      FILE *f = fopen(e, "rb"); char l[500]; *words = 0;
      while (f && fgets(l, sizeof l, f)) if (*l != '#' && !strstr(l, " = ") && !strstr(l, " > ")) strncat(words, l, sizeof words - strlen(words) - 1);
      if (f) fclose(f);
      tinyasr_file_set_phrases(r, words, 2);
    }
    tinyasr_file_push(r, x + p[2 * i], p[2 * i + 1] - p[2 * i]);
    while ((w = tinyasr_file_next(r))) strncat(out, w, (1 << 18) - strlen(out) - 1);
    tinyasr_file_finish(r);
    while ((w = tinyasr_file_next(r))) strncat(out, w, (1 << 18) - strlen(out) - 1);
    tinyasr_file_free(r);
    if (getenv("SHOW")) fprintf(stderr, "cut %.2f-%.2f\n", p[2 * i] / 16000., p[2 * i + 1] / 16000.);
  }
  return length(out);
}
int main(int c, char **v) {
  char err[512] = "";
  tinyasr_models *m = tinyasr_load_file(v[1], v[2], err, sizeof err);
  if (!m) { fprintf(stderr, "%s\n", err); return 1; }
  tinyasr_set_threads(m, atoi(v[3]));
  float on, off, gap, most, more = 1.25; int all = 0; const char *e;
  if ((e = getenv("TINY_VAD")) && sscanf(e, "%f,%f", &on, &off) == 2) tinyasr_set_vad(m, on, off);
  int cut = (e = getenv("CUT")) && sscanf(e, "%f,%f,%f,%f,%d,%f", &on, &off, &gap, &most, &all, &more) >= 5;
  for (int a = 4; a < c; a++) {
    FILE *f = fopen(v[a], "rb"); if (!f) return 2;
    fseek(f, 0, SEEK_END); long size = ftell(f) - 44; fseek(f, 44, SEEK_SET);
    size_t n = size / 2; short *s = malloc(size); float *x = malloc(n * 4);
    n = fread(s, 2, n, f); fclose(f);
    for (size_t i = 0; i < n; i++) x[i] = s[i] / 32768.f;
    double t = now();
    uint32_t p[400] = {0, (uint32_t)n};
    static char whole[1 << 18], parts[1 << 18];
    double a0 = 0, a1 = 0;
    if (!cut || all == 2) a0 = hear(m, x, p, 1, whole);
    if (cut) { size_t k = tinyasr_utterances(m, x, n, on, off, gap, most, all > 0, p, 200); if (all < 2 || k > 1) a1 = hear(m, x, p, k, parts); }
    // Singing is understood better in one go. Clearly more words in pieces mean that sentences were skipped.
    printf("%s\t%s", v[a], cut && (all < 2 || a1 > a0 * more + 3) ? parts : whole);
    printf("\t%.3f\t%.2f\n", now() - t, n / 16000.0); fflush(stdout);
    free(s); free(x);
  }
  tinyasr_free(m); return 0;
}
