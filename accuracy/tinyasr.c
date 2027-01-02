// hear model vad threads file.wav... : writes what TinyASR hears in 16 kHz mono wav files, one line of JSON words per file.
// CUT=on,off,gap,most,all cuts each file into utterances first, as the iPhone app does. TINY_VAD=on,off sets the voice detector.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "tinyasr.h"
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
int main(int c, char **v) {
  char err[512] = "";
  tinyasr_models *m = tinyasr_load_file(v[1], v[2], err, sizeof err);
  if (!m) { fprintf(stderr, "%s\n", err); return 1; }
  tinyasr_set_threads(m, atoi(v[3]));
  float on, off, gap, most; int all; const char *e;
  if ((e = getenv("TINY_VAD")) && sscanf(e, "%f,%f", &on, &off) == 2) tinyasr_set_vad(m, on, off);
  int cut = (e = getenv("CUT")) && sscanf(e, "%f,%f,%f,%f,%d", &on, &off, &gap, &most, &all) == 5;
  for (int a = 4; a < c; a++) {
    FILE *f = fopen(v[a], "rb"); if (!f) return 2;
    fseek(f, 0, SEEK_END); long size = ftell(f) - 44; fseek(f, 44, SEEK_SET);
    size_t n = size / 2; short *s = malloc(size); float *x = malloc(n * 4);
    n = fread(s, 2, n, f); fclose(f);
    for (size_t i = 0; i < n; i++) x[i] = s[i] / 32768.f;
    double t = now();
    uint32_t p[400] = {0, (uint32_t)n}; size_t k = 1;
    if (cut) k = tinyasr_utterances(m, x, n, on, off, gap, most, all, p, 200);
    printf("%s\t", v[a]);
    for (size_t i = 0; i < k; i++) {
      tinyasr_file *r = tinyasr_file_new(m, "ja", 0, err, sizeof err);
      if (!r) { fprintf(stderr, "%s\n", err); return 3; }
      const char *w;
      tinyasr_file_push(r, x + p[2 * i], p[2 * i + 1] - p[2 * i]);
      while ((w = tinyasr_file_next(r))) printf("%s", w);
      tinyasr_file_finish(r);
      while ((w = tinyasr_file_next(r))) printf("%s", w);
      tinyasr_file_free(r);
      if (getenv("SHOW")) fprintf(stderr, "cut %.2f-%.2f\n", p[2 * i] / 16000., p[2 * i + 1] / 16000.);
    }
    printf("\t%.3f\t%.2f\n", now() - t, n / 16000.0); fflush(stdout);
    free(s); free(x);
  }
  tinyasr_free(m); return 0;
}
