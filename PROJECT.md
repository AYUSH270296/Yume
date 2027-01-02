# The project

## What we are trying to achieve

A great many old shows, above all Japanese ones, never got subtitles in English. Yume should make watching them feel as natural as watching something that did:

1. **Subtitles that are simply there.** In time with the speech, for any video, without files to search for.
2. **On every device.** Windows, Mac and iPhone, from an old laptop to a gaming PC, each getting the best it can manage while staying cool.
3. **A pleasure to be in.** A place with a mood of its own, not another grey player.
4. **Private.** Speech never leaves the device.

## How it is made

Yume is **made with Claude**, Anthropic's AI. A person has the ideas, watches real shows with it and says what is wrong; Claude writes the code, draws the pictures, tests what it can and writes the documentation. We say so openly, so that everyone can decide for themselves. **If you don't want to install something made this way, please don't.**

What that means in practice: much of the testing happens in simulated surroundings, not on many real machines. Bugs that only show on particular hardware are likely. Reports are very welcome.

## Where we are

**Working**
- [x] Windows player with installer: files, IPTV, web links, YouTube
- [x] Subtitles made ahead of the picture, on the graphics card or processor, whichever is faster
- [x] English translation or the original language, `.srt` export, remembered subtitles
- [x] Quick subtitles after a jump, then a better model takes over
- [x] Automatic choice of model by speed and memory; Light, Balanced and Maximum modes
- [x] Arrows at the sides: next channel of the group, next video of the folder, back to what was watched before
- [x] One window, written in Rust, with the video inside it
- [x] The garden, the master's bow, izakaya boards, menus on paper, deleting several engines at once
- [x] Kotatsu room with CRT, story stage, soft glow, removal of black bars inside a video

**Built, but not yet tried on real hardware**
- [x] Mac with Intel processor: starts, plays, television room, live television with subtitles for talk and songs
- [ ] Mac with Apple silicon
- [ ] Windows with NVIDIA or AMD graphics
- [ ] Processors without AVX2

**iPhone: works in Apple's simulator**
- [x] Plays files and writes English subtitles for Japanese speech
- [x] Live television with subtitles, first seen working on a real iPhone
- [x] A choice of players: Apple's for HLS, TS and MP4, mpv for the rest, and a low-latency mode
- [ ] YouTube through Apple's player (picture and sound joined into one stream), waits for a test on a real phone
- [ ] Whisper on the Neural Engine. The default for iPhone 14 and newer is the full large model (947 MB); lighter ones can be chosen
- [ ] Works in short bursts, then rests, and slows down when iOS reports that the phone is getting warm
- [x] An unsigned IPA built here, for installing with AltStore, SideStore or Sideloadly
- [ ] Tried on a real iPhone, for speed and above all for heat
- [x] The garden, the story stage and the lady who winks

**Accuracy** (see [accuracy](accuracy))
- [x] A repeatable test on Japanese speech: clean, fast, and with music and a crowd
- [x] Voices over loud music are no longer skipped
- [x] Measured: writing down the Japanese first and then translating it is clearly better than Whisper's own translation ([results](accuracy/results.md))
- [x] Built these two steps into the iPhone app, as the model "Japanese" (TinyASR and a small translator). Waits for a test on a real phone
- [x] TinyASR skips sentences when it gets several with pauses at once, so Yume gives it one at a time
- [x] The same on the computer, automatic when the spoken language is Japanese. First seen working on live television (NHK)
- [x] A list of words to expect, sound-alikes and names (words.txt), which everybody can add to
- [ ] Training a model of our own, only if the test shows that nothing existing is good enough

**Ideas for later**
- [ ] Show nothing when the Japanese engine is very unsure (jingles in adverts). Measure first that noisy scenes keep their lines
- [ ] The J key (Japanese under the English) on the iPhone as well
- [ ] Songs are the weakest part of the Japanese engine on real television. Try: for music, a larger Whisper model writes down the Japanese and the small translator translates it
- [ ] Music channels show the lyrics in the picture: read them instead of listening
- [ ] Let the translator see the lines before, so that it knows who speaks (a man was made to say "I'm a good girl"). Measure it first
- [ ] Notice text that is part of the picture, and move out of its way
- [ ] The computer makes the subtitles, the phone only plays them

## What it will probably never be

- As good as a human translator.
- A source of channels or videos.
- Something with an account or a server behind it.

## How it works

| Part | What it does |
|---|---|
| `desktop/window/` | What you see, in Rust: one window with the garden, the menus, the room and the video |
| `desktop/*.go` | The part behind it: plans which piece to listen to next, starts the engines, keeps channels and subtitles |
| `desktop/pictures/` | The garden, the master, the lady, the boards |
| `desktop/art/` | Programs that draw them |
| `ios/Yume/` | The iPhone app, in Swift. Speech runs through WhisperKit, playback through mpv |
| `scripts/` | Builds for each system |
| mpv | Plays the video, as a library inside the window |
| whisper.cpp | Turns speech into text, as a separate program |

A video is cut into pieces of up to 28 seconds. Each is made louder if needed, checked for speech, and given to Whisper. A cut-off sentence at the end is left for the next piece. The video does not wait. A line that is late appears as soon as it is ready.
