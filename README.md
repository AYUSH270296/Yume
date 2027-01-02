<p align="center"><img src="docs/media/icon.png" width="112" alt=""></p>
<h1 align="center">Yume ゆめ</h1>
<p align="center">Japanese television, with the subtitles it never had.<br>For Windows, Mac and iPhone.</p>

![The old master at his stall in the garden, with four izakaya boards](docs/screenshots/start.jpg)

Open a Japanese film that never got subtitles, a live channel or a YouTube video. Yume listens, translates, and writes the English under it in time with the speech. Nothing you watch leaves your computer.

**[Windows](https://github.com/AYUSH270296/Yume/raw/refs/heads/windows-build/Yume-2-Setup.exe)** · **[Mac with Intel](https://github.com/AYUSH270296/Yume/raw/refs/heads/mac-build/Yume-Mac-Intel.dmg)** · **[iPhone](https://github.com/AYUSH270296/Yume/raw/refs/heads/iphone-build/Yume.ipa)** ([how to install](#install))

> [!IMPORTANT]
> **Yume was made with Claude**, Anthropic's AI. A person decided what it should be and tried it on real shows; Claude wrote the code, the drawings and this text. If you would rather not install software made that way, please don't. No hard feelings.

## The house

| | |
|---|---|
| ![An old television in a kotatsu room](docs/screenshots/room.jpg) **The kotatsu room.** 4:3 programmes play on the old set, and its light falls on the table. | ![The master on a small stage at night](docs/media/stage.jpg) **The story stage.** Samurai films and rakugo begin with the master, his fan and a fox mask. |
| ![A menu on ruled paper over a film](docs/screenshots/menu.jpg) **Menus by hand.** Large English, small Japanese. Wide films get a soft glow instead of black bars. | ![A lady with a red fan winks](docs/media/lady.jpg) **The lady.** She reads titles. A spicy one gets a wink. She can be sent home under *Look and greetings*. |

*The pictures come from the app itself, playing demo clips made for this page.*

## What it does

- Makes subtitles **ahead of the picture**, so they are there when the words are spoken. Live channels never stop to wait for them.
- Translates speech from many languages into **English**, or writes it down as spoken. For Japanese it has an engine of its own.
- **J** shows the Japanese it heard under the English.
- Finished subtitles are remembered, and can be saved as `.srt`.
- Measures your graphics card and processor, picks an engine to match, and rests when it is far enough ahead.
- Engines you no longer need can be deleted, several at once.

## Please read this before you install

**Subtitles are good, not perfect.**
- Some videos have subtitles in the picture itself, and the two can overlap. Press **T** to move Yume's to the top.
- A line makes no sense? Press **J** on the computer to see the Japanese that Yume heard under the English. It works with the quality **Japanese**, and is good for learning too.
- They are made by speech engines on your computer. Expect mistakes, above all with names, slang, songs, shouting and people talking over each other. Music shows are the hardest of all. Now and then it writes something nobody said.
- They will not match the work of a human translator. Do not rely on them for anything important.
- Translation goes **into English only**.

**It needs some patience and some power.**
- When Yume first opens, it downloads a subtitle engine: 252 MB, and later up to about 1.1 GB if your computer can use it. You can watch meanwhile, and an interrupted download continues where it stopped.
- A video starts after a few seconds and then does not stop for subtitles; live television runs up to half a minute behind. Now and then a line comes a little late.
- After a jump to a new place, subtitles take a few seconds, longer on old computers.
- Making subtitles is real work. A laptop will get warmer and its battery will drain faster. *Light* mode helps.

**It is a young project.**
- There is no paid certificate, so Windows and macOS will warn you. That is expected, and it is also a good moment to decide whether you trust it. You can read the code and build it yourself.
- Updates are not automatic, and nobody promises support.

**What you watch is up to you.** Yume comes with no channels, playlists or videos. Use sources you are allowed to use. YouTube's terms restrict watching outside its own apps, and YouTube changes often, so links may stop working at any time.

## How well has it been tested?

Version 2 is new: the whole window was rewritten in Rust.

| | State |
|---|---|
| **Windows 10/11** (64-bit) | Version 1 was used on one laptop with Intel Iris Xe graphics. Version 2 has been checked in Wine so far. NVIDIA and AMD cards have not been tried. |
| **Mac, Intel** (macOS 15 or newer) | Version 1 was used on one computer. Version 2 is opened and photographed on a real Mac with every build, but nobody has watched a film with it yet. |
| **Mac, Apple silicon** | Builds, and is opened in the same way. Not tried by a person. |
| **iPhone** (iOS 18 or newer) | Used on one iPhone. Version 2 has been checked in Apple's simulator. |

If you try one of these, please open an issue and say how it went, also when it works.

## Which computer do I need?

| Computer | What to expect |
|---|---|
| 4 GB memory, older processor | The small models. Rougher translations, and longer waits after a jump. |
| 8 GB, laptop from the last few years | The 252 MB or 514 MB model, on the graphics card if that is faster. |
| 16 GB and a dedicated graphics card | Up to the largest model (1.1 GB), with almost no waiting. |

## Install

- **Windows:** run `Yume-2-Setup.exe`. Windows does not know it yet and shows a blue warning: choose *More info*, then *Run anyway*.
- **Mac:** drag Yume to Applications, then run `xattr -dr com.apple.quarantine /Applications/Yume.app` once in Terminal, because the app has no paid Apple certificate.
- **iPhone:** install `Yume.ipa` with AltStore, SideStore or Sideloadly and your own Apple ID.

## Build it

```sh
scripts/build-windows.sh        # on Ubuntu 24.04 or WSL, makes dist/Yume-2-Setup.exe
scripts/build-mac.sh arm64      # on a Mac with Apple silicon
scripts/build-mac.sh x86_64     # on an Intel Mac
scripts/build-ios.sh            # on a Mac with Xcode, makes dist/Yume.ipa
```

| Folder | What is in it |
|---|---|
| `desktop/window` | The window, in Rust: garden, menus, video. The player engine (mpv) runs inside it |
| `desktop/*.go` | The part that listens: cuts the sound into pieces, runs the engines, keeps the channel lists |
| `desktop/japanese` | The engine for Japanese, in C++ and Rust |
| `ios` | The iPhone app, in Swift |
| `accuracy`, `tests` | How well it understands speech, and whether everything still works |

What comes next is in [PROJECT.md](PROJECT.md).

## Privacy

Speech is recognised on your computer. Yume has no account, no advertising and no tracking. It goes online only for the videos you open, for the model (Hugging Face), and for the YouTube helpers (GitHub).

## Thanks and licence

Yume stands on [mpv](https://github.com/mpv-player/mpv) for playback, [whisper.cpp](https://github.com/ggml-org/whisper.cpp) and OpenAI's Whisper for speech, [Silero VAD](https://github.com/snakers4/silero-vad), [yt-dlp](https://github.com/yt-dlp/yt-dlp) and [Deno](https://github.com/denoland/deno). For Japanese there is a second engine: [TinyASR](https://github.com/dkaraush/tinyasr) by Telegram (Apache 2.0), [llama.cpp](https://github.com/ggml-org/llama.cpp) (MIT) and [LFM2-350M-ENJP-MT](https://huggingface.co/LiquidAI/LFM2-350M-ENJP-MT) by Liquid AI. That translation model is downloaded by the app and not part of Yume. Its LFM Open License is free for private people and for companies with less than 10 million dollars of yearly revenue. The iPhone app uses [WhisperKit](https://github.com/argmaxinc/WhisperKit), [MPVKit](https://github.com/mpvkit/MPVKit) and [YouTubeKit](https://github.com/alexeichhorn/YouTubeKit).

Licensed under the [GNU GPL 3.0](LICENSE). The parts it uses keep their own licences, see [desktop/licenses](desktop/licenses).
