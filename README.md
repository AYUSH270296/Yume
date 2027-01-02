# Yume 夢

**A video and IPTV player that writes its own English subtitles.** Open a Japanese show that never had any, and Yume listens, translates and shows subtitles in time with the speech. Everything happens on your own computer.

![Yume's start screen](docs/screenshots/start-screen.jpg)

> [!IMPORTANT]
> **Yume was made with Claude**, Anthropic's AI. A person decided what it should be and tried it on real shows; Claude wrote the code, the drawings and this text. If you would rather not install software made that way, please don't. No hard feelings.

## What it does

- Plays most video files, IPTV playlists (M3U), web streams and YouTube links.
- Makes subtitles **ahead of the picture**, so they are there when the words are spoken. After a short start the video does not stop for them again.
- Translates speech from many languages into **English**, or writes it down in the original language.
- Remembers finished subtitles, and saves them as `.srt`.
- Fits itself to the computer: it measures your graphics card and processor, picks a model to match, and rests when it is far enough ahead.

| | |
|---|---|
| ![4:3 programmes on an old television, seen from a kotatsu](docs/screenshots/kotatsu-room.jpg) **The kotatsu room.** Old 4:3 programmes play on a CRT whose light falls on the table. | ![The rakugo theatre](docs/screenshots/rakugo-theatre.jpg) **The rakugo theatre.** Samurai and period titles open with a curtain and a welcome. |
| ![A soft glow around a wide film](docs/screenshots/soft-glow.jpg) **A soft glow** instead of black bars for other shapes. | ![Subtitle settings](docs/screenshots/subtitle-settings.jpg) **Settings** for language, translation and quality. |

*The pictures come from the app itself, playing a demo clip made for this page.*

## House rules of the little theatre

Yume has opinions about what you watch. It only reads the title, it tells nobody, and it never judges. Well, hardly ever.

![The older geisha hides behind her fan: My, my... how naughty!](docs/screenshots/how-naughty.jpg)

- **Watching something spicy?** She will know. The senior geisha of the house slides in from the corner, looks at you over her fan and says *"My, my... how naughty!"* Then she giggles and leaves you to it. She stays fully dressed at all times. What the rest of the cast on your screen is wearing is between you and your playlist.
- **Samurai get a curtain.** Period dramas open in a rakugo theatre, with a different host each time. Leave early and you will hear about it: *"Leaving already? Please do visit again!"*
- **Horror gets a warning.** *"Whatever you do, don't look back."* This is not very helpful.
- **Sport, news, music, cartoons and anime** each have their own fan in the corner. *"Go team, go! Ganbare!!"*
- **Everything else** gets a polite *"Good evening, dear! Enjoy your show."* Long films come with a reminder about tea and snacks.
- **Anything in 4:3** is moved to the old television in the kotatsu room. The persimmons are not for eating.

Family visiting? Both the cheeky visitor and the little greetings can be switched off in the look menu (on the iPhone, under the subtitle button). She will understand. Titles are all she has to go by, so she sometimes blushes at a perfectly innocent film, and sometimes misses a guilty one.

## Please read this before you install

**Subtitles are good, not perfect.**
- Some videos have subtitles in the picture itself, and the two can overlap. Press **T** to move Yume's to the top.
- A line makes no sense? Press **J** on the computer to see the Japanese that Yume heard under the English. It works with the quality **Japanese**, and is good for learning too.
- They are made by a speech model (Whisper). Expect mistakes, above all with names, slang, songs, shouting and people talking over each other. Music shows are the hardest of all. Now and then it writes something nobody said.
- They will not match the work of a human translator. Do not rely on them for anything important.
- Translation goes **into English only**.

**It needs some patience and some power.**
- When Yume first opens, it downloads a speech model: 252 MB, and later up to about 1.1 GB if your computer can use it. You can watch meanwhile, and an interrupted download continues where it stopped.
- A video starts after a few seconds and then does not stop for subtitles; live television runs up to half a minute behind. Now and then a line comes a little late.
- After a jump to a new place, subtitles take a few seconds, longer on old computers.
- Making subtitles is real work. A laptop will get warmer and its battery will drain faster. *Light* mode helps.

**It is a young project.**
- There is no paid certificate, so Windows and macOS will warn you. That is expected, and it is also a good moment to decide whether you trust it. You can read the code and build it yourself.
- Updates are not automatic, and nobody promises support.

**What you watch is up to you.** Yume comes with no channels, playlists or videos. Use sources you are allowed to use. YouTube's terms restrict watching outside its own apps, and YouTube changes often, so links may stop working at any time.

## How well has it been tested?

| | State |
|---|---|
| **Windows 10/11** (64-bit) | Earlier versions were used on one laptop with Intel Iris Xe graphics. The newest version has only been checked in Wine. NVIDIA and AMD cards have not been tried. |
| **Mac, Intel** (macOS 15 or newer) | Tried on one computer: live television plays smoothly in the television room, with subtitles for talk and songs. Subtitles run on the processor only, so expect them to be slower than on Windows. |
| **Mac, Apple silicon** (macOS 15 or newer) | New build, not tried yet. |
| **iPhone** (iOS 18 or newer) | Early version. Tried on one iPhone: it plays live television and writes correct English lines, but the first version paused too often. How warm the phone gets is not known yet. |

If you try one of the untested ones, please open an issue and say how it went, also when it works.

## Which computer do I need?

| Computer | What to expect |
|---|---|
| 4 GB memory, older processor | The small models. Rougher translations, and longer waits after a jump. |
| 8 GB, laptop from the last few years | The 252 MB or 514 MB model, on the graphics card if that is faster. |
| 16 GB and a dedicated graphics card | Up to the largest model (1.1 GB), with almost no waiting. |

## Get it or build it

Every change is built by GitHub: open the **Actions** tab, choose the latest green run and download the file under *Artifacts* (you need to be signed in to GitHub).

To build your own copy, fork this repository and turn on Actions in your fork, or run the scripts yourself:

```sh
scripts/build-windows.sh        # on Ubuntu 24.04 or WSL, makes dist/Yume-Setup.exe
scripts/build-mac.sh arm64      # on a Mac with Apple silicon
scripts/build-mac.sh x86_64     # on an Intel Mac
scripts/build-ios.sh            # on a Mac with Xcode, makes dist/Yume.ipa
```

**First start on Windows:** at the blue warning choose *More info*, then *Run anyway*.
**First start on a Mac:** drag Yume to Applications, then run `xattr -dr com.apple.quarantine /Applications/Yume.app` once in Terminal.

**On an iPhone:** the `.ipa` is unsigned. Install it with AltStore, SideStore or Sideloadly, which sign it with your own Apple ID. With a free Apple ID the app stops opening after 7 days until you refresh it, and only a few apps can be installed this way at once. The recommended model needs 947 MB, plus 216 MB for a small helper model, and iOS prepares it for several minutes the first time. The new *Japanese* model needs 305 MB, is ready in seconds and understands only Japanese.

## Privacy

Speech is recognised on your computer. Yume has no account, no advertising and no tracking. It goes online only for the videos you open, for the model (Hugging Face), and for the YouTube helpers (GitHub).

## Thanks and licence

Yume stands on [mpv](https://github.com/mpv-player/mpv) for playback, [whisper.cpp](https://github.com/ggml-org/whisper.cpp) and OpenAI's Whisper for speech, [Silero VAD](https://github.com/snakers4/silero-vad), [yt-dlp](https://github.com/yt-dlp/yt-dlp) and [Deno](https://github.com/denoland/deno). For Japanese there is a second engine: [TinyASR](https://github.com/dkaraush/tinyasr) by Telegram (Apache 2.0), [llama.cpp](https://github.com/ggml-org/llama.cpp) (MIT) and [LFM2-350M-ENJP-MT](https://huggingface.co/LiquidAI/LFM2-350M-ENJP-MT) by Liquid AI. That translation model is downloaded by the app and not part of Yume. Its LFM Open License is free for private people and for companies with less than 10 million dollars of yearly revenue. The iPhone app uses [WhisperKit](https://github.com/argmaxinc/WhisperKit), [MPVKit](https://github.com/mpvkit/MPVKit) and [YouTubeKit](https://github.com/alexeichhorn/YouTubeKit).

Licensed under the [GNU GPL 3.0](LICENSE). The parts it uses keep their own licences, see [desktop/licenses](desktop/licenses).
