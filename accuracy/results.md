# Results, 1 January 2027

Meaning is scored with COMET (higher is better). "Listening" and "Translating" are seconds per sentence on GitHub's computers, which differ in speed, so compare them only roughly.

| System | Clean | Fast | Music and crowd | All (COMET) | chrF | BLEU | Listening | Translating |
|---|---|---|---|---|---|---|---|---|
| whisper-ja-1.5B + LFM2-350M | 84.8 | 84.2 | 80.6 | **83.2** | 54.7 | 22.0 | 31.1 s | 0.5 s |
| large-v3-q5_0 + LFM2-350M | 83.5 | 83.1 | 82.3 | **83.0** | 53.4 | 20.6 | 39.0 s | 0.4 s |
| large-v3-turbo-q5_0 + LFM2-350M | 83.4 | 82.3 | 81.6 | **82.5** | 52.7 | 20.2 | 29.4 s | 0.4 s |
| whisper-ja-1.5B + CAT-0.8B | 83.0 | 82.5 | 79.4 | **81.6** | 51.3 | 16.0 | 31.1 s | 1.0 s |
| large-v3-turbo-q5_0 + CAT-0.8B | 83.1 | 81.4 | 80.1 | **81.5** | 51.3 | 16.3 | 29.4 s | 1.0 s |
| large-v3-q5_0 + CAT-0.8B | 82.5 | 81.4 | 80.7 | **81.5** | 51.5 | 16.5 | 39.0 s | 1.0 s |
| whisper-ja-1.5B + CAT-1.4B | 82.9 | 82.6 | 78.8 | **81.5** | 50.7 | 16.5 | 31.1 s | 1.8 s |
| large-v3-turbo-q5_0 + CAT-1.4B | 82.3 | 81.5 | 80.4 | **81.4** | 50.6 | 16.0 | 29.4 s | 1.8 s |
| large-v3-q5_0 + CAT-1.4B | 81.8 | 82.0 | 80.4 | **81.4** | 50.4 | 16.4 | 39.0 s | 1.8 s |
| medium-q5_0 + LFM2-350M | 81.1 | 81.1 | 80.5 | **80.9** | 52.3 | 20.0 | 22.7 s | 0.4 s |
| large-v2-q5_0, one step | 80.8 | 80.5 | 79.4 | **80.2** | 46.7 | 18.0 | 33.6 s | 0.0 s |
| medium-q5_0 + CAT-0.8B | 80.4 | 80.1 | 79.0 | **79.8** | 50.3 | 15.0 | 22.7 s | 1.0 s |
| large-v3-q5_0, one step | 80.3 | 79.0 | 78.1 | **79.1** | 45.8 | 16.0 | 44.4 s | 0.0 s |
| medium-q5_0 + CAT-1.4B | 79.1 | 79.0 | 79.2 | **79.1** | 48.7 | 15.5 | 22.7 s | 1.8 s |
| medium-q5_0, one step | 77.8 | 76.5 | 75.6 | **76.6** | 43.4 | 14.4 | 18.7 s | 0.0 s |
| small-q8_0 + LFM2-350M | 76.6 | 73.5 | 72.9 | **74.3** | 47.9 | 16.4 | 1.6 s | 0.5 s |
| small-q8_0 + CAT-1.4B | 75.8 | 73.7 | 72.5 | **74.0** | 45.5 | 13.0 | 1.6 s | 1.9 s |
| small-q8_0 + CAT-0.8B | 75.4 | 73.7 | 72.2 | **73.8** | 45.8 | 11.9 | 1.6 s | 1.1 s |
| small-q8_0, one step | 65.9 | 63.8 | 62.4 | **64.0** | 34.9 | 7.9 | 4.5 s | 0.0 s |

Mistakes when writing down the Japanese (share of wrong characters, lower is better):

| Model | Clean | Fast | Music and crowd |
|---|---|---|---|
| ggml-large-v3-q5_0.bin | 4.0% | 5.5% | 8.9% |
| ggml-large-v3-turbo-q5_0.bin | 5.1% | 6.2% | 9.0% |
| ggml-medium-q5_0.bin | 7.9% | 8.6% | 10.3% |
| ggml-small-q8_0.bin | 11.1% | 13.2% | 16.3% |
| ggml-whisper-ja-1.5B.bin | 4.7% | 5.6% | 16.6% |

**What this says:** writing down the Japanese first and translating it with a small second model beats Whisper's own translation at every size. The medium model with two steps is even better than the largest model with one. The Japanese-only model (whisper-ja-1.5B) is the best with clean sound, but falls behind with music and a crowd, so it is not suited for shows and concerts.

# TinyASR, 2 January 2027

[TinyASR](https://github.com/dkaraush/tinyasr) (version 82df8aa, 37 MB, Apache 2.0) with the same 180 recordings, compared with what the Whisper models heard the day before.

| System | Clean | Fast | Music and crowd | All (COMET) | chrF | BLEU | Listening | Translating |
|---|---|---|---|---|---|---|---|---|
| large-v3-turbo-q5_0 + LFM2-350M | 83.2 | 82.5 | 81.9 | **82.5** | 52.5 | 19.6 | 29.4 s | 0.4 s |
| large-v3-turbo-q5_0 + CAT-1.4B | 82.9 | 81.6 | 80.0 | **81.5** | 50.5 | 16.2 | 29.4 s | 1.6 s |
| large-v3-turbo-q5_0 + CAT-0.8B | 82.5 | 81.2 | 80.3 | **81.3** | 50.8 | 15.7 | 29.4 s | 0.9 s |
| medium-q5_0 + LFM2-350M | 81.0 | 80.7 | 80.4 | **80.7** | 52.2 | 20.1 | 22.7 s | 0.5 s |
| tinyasr + LFM2-350M | 81.2 | 78.9 | 78.9 | **79.7** | 50.5 | 19.3 | 0.6 s | 0.5 s |
| medium-q5_0 + CAT-0.8B | 80.0 | 79.6 | 79.1 | **79.6** | 50.4 | 15.2 | 22.7 s | 0.9 s |
| medium-q5_0 + CAT-1.4B | 79.7 | 79.3 | 79.3 | **79.4** | 48.8 | 15.4 | 22.7 s | 1.7 s |
| large-v3-q5_0, one step | 80.3 | 79.0 | 78.1 | **79.1** | 45.8 | 16.0 | 44.4 s | 0.0 s |
| tinyasr + CAT-1.4B | 79.7 | 78.4 | 77.3 | **78.4** | 48.5 | 14.9 | 0.6 s | 1.7 s |
| tinyasr + CAT-0.8B | 79.0 | 77.5 | 75.5 | **77.3** | 47.9 | 14.0 | 0.6 s | 0.9 s |
| medium-q5_0, one step | 77.8 | 76.5 | 75.6 | **76.6** | 43.4 | 14.4 | 18.7 s | 0.0 s |
| small-q8_0 + LFM2-350M | 76.5 | 73.7 | 72.4 | **74.2** | 47.5 | 16.2 | 1.6 s | 0.5 s |
| small-q8_0 + CAT-1.4B | 76.0 | 73.2 | 72.6 | **74.0** | 45.3 | 13.3 | 1.6 s | 1.8 s |
| small-q8_0 + CAT-0.8B | 75.5 | 73.6 | 71.9 | **73.7** | 45.7 | 11.7 | 1.6 s | 1.0 s |
| small-q8_0, one step | 65.9 | 63.8 | 62.4 | **64.0** | 34.9 | 7.9 | 4.5 s | 0.0 s |

Mistakes when writing down the Japanese:

| Model | Clean | Fast | Music and crowd |
|---|---|---|---|
| ggml-large-v3-turbo-q5_0.bin | 5.1% | 6.2% | 9.0% |
| ggml-medium-q5_0.bin | 7.9% | 8.6% | 10.3% |
| ggml-small-q8_0.bin | 11.1% | 13.2% | 16.3% |
| tinyasr | 8.1% | 9.7% | 11.7% |

**What this says:** TinyASR with a small translator is as good as the largest Whisper model translating by itself, and needs about one second per sentence instead of 44. Whisper large-v3-turbo with the translator stays the best.

# Singing, 2 January 2027

30 clips from the [JSUT-song corpus](https://sites.google.com/site/shinnosuketakamichi/publication/jsut-song) (children's songs sung without a band, for non-commercial research, not passed on here), as they are and with a band mixed in. The numbers are the share of wrong sounds, lower is better.

| Model | Alone | Band | Loud band | Nothing written | Seconds per song |
|---|---|---|---|---|---|
| Whisper large-v3 | 9% | 12% | 14% | 0 of 90 | 30.5 |
| Whisper large-v3-turbo | 9% | 13% | 15% | 0 of 90 | 31.8 |
| Whisper medium | 12% | 15% | 16% | 0 of 90 | 20.4 |
| Whisper small | 14% | 19% | 17% | 0 of 90 | 1.8 |
| TinyASR, as it comes | 18% | 35% | 68% | 18 of 90 | 0.4 |
| TinyASR, voice detector off | 15% | 14% | 21% | 1 of 90 | 0.6 |
| TinyASR, cut into pieces | 19% | 24% | 31% | 0 of 90 | 0.7 |
| TinyASR, heard both ways (in Yume) | 16% | 15% | 18% | 0 of 90 | 1.9 |

**What this says:** TinyASR's voice detector throws singing away, so Yume turns it off for music. Then it hears songs about as well as Whisper small. The large Whisper models stay better for songs. This is clear singing with a made-up band. Real pop songs are harder for all of them.
