// hear model vad threads file.wav... : writes what TinyASR hears in 16 kHz mono wav files, one line of JSON words per file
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
  for (uint32_t i = 0; i < tinyasr_lang_count(m); i++) fprintf(stderr, "lang %s\n", tinyasr_lang(m, i));
  for (int a = 4; a < c; a++) {
    FILE *f = fopen(v[a], "rb"); if (!f) return 2;
    fseek(f, 0, SEEK_END); long size = ftell(f) - 44; fseek(f, 44, SEEK_SET);
    size_t n = size / 2; short *s = malloc(size); float *x = malloc(n * 4);
    n = fread(s, 2, n, f); fclose(f);
    for (size_t i = 0; i < n; i++) x[i] = s[i] / 32768.f;
    double t = now();
    tinyasr_file *r = tinyasr_file_new(m, "ja", 0, err, sizeof err);
    if (!r) { fprintf(stderr, "%s\n", err); return 3; }
    const char *w; printf("%s\t", v[a]);
    tinyasr_file_push(r, x, n);
    while ((w = tinyasr_file_next(r))) printf("%s", w);
    tinyasr_file_finish(r);
    while ((w = tinyasr_file_next(r))) printf("%s", w);
    printf("\t%.3f\t%.2f\n", now() - t, n / 16000.0); fflush(stdout);
    tinyasr_file_free(r); free(s); free(x);
  }
  tinyasr_free(m); return 0;
}
