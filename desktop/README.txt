YUME - video and IPTV player that writes subtitles from speech

START
Windows 10/11: run Yume-2-Setup.exe. If Windows shows a blue warning,
  choose "More info", then "Run anyway" (the app is not signed with a paid certificate).
Intel Mac, macOS 15 or newer: open the .dmg, drag Yume to Applications, then run this once in Terminal:
  xattr -dr com.apple.quarantine /Applications/Yume.app
  and open Yume. (macOS blocks apps without a paid Apple certificate until you do this.)

USE
Drop a video on the window, or press O. Paste a YouTube link, IPTV playlist (M3U) or stream link with U.
Right-click or M opens the menu. C: channels, Page Up/Down: change channel.
The round arrows at the sides go to the next channel of the group, the next video of the folder,
or back to what you watched before.
Space: pause, F: fullscreen, arrows: seek, 9/0: volume, S: screenshot, Q: quit.

YOUTUBE
Press U and paste the link. The first time, Yume downloads two free helpers from their official pages
(yt-dlp and Deno, about 68 MB). If YouTube changes something, Yume fetches the newest yt-dlp by itself.

SUBTITLES
Speech is recognised on your own computer. Nothing is uploaded.
Default: any language, translated to English. Shift+A changes language, translation and quality.
Subtitles are made ahead of the picture, and the picture waits if it gets too close. Press Space to go on
without waiting. Finished subtitles are remembered, so opening a video again is instant.
For Japanese there is a quick engine of its own (305 MB). Automatic uses it when the spoken language is set to Japanese
(Shift+A). It writes down the Japanese and then translates it. To teach it names, put a file my-words.txt beside words.txt
in Yume's folder models/yume-japanese; words.txt explains how. When a video is in another language, Whisper takes over.
Automatic quality starts with a 252 MB model, checks once how fast your graphics card and processor are,
and fetches a better 514 MB model in the background if your computer can keep up.
If a video has its own English subtitles, those are used; press A for AI subtitles instead.
If subtitles are part of the picture itself, press T to move Yume's to the top, or A to hide them.
Press J to see the Japanese that was heard under the English (with the quality Japanese).
Translation goes into English only. A turns AI subtitles on or off, Ctrl+S saves them as .srt.

PICTURE (menu > Picture)
4:3 programmes play on an old television in a kotatsu room. Other shapes get a soft glow instead of black bars.
K: room or larger picture, Z: zoom to fill the screen, Black bars that are part of the video itself
are found and taken off after a few seconds; Shift+C switches that by hand.

PERFORMANCE (menu > Performance)
Automatic fits Yume to the computer: Light on battery, with little memory or on an older processor, otherwise
Balanced. It measures your graphics card and processor and picks the model and engine that suit them.
Subtitles are made a while ahead (4 minutes on Light, 15 on Balanced), then the engine rests.
Maximum uses the best model your computer can manage and prepares the whole video.
If the picture ever stutters, Yume drops the room and the glow by itself.

LOOK (menu > Look and greetings)
The story stage opens for samurai and rakugo titles; it goes by file, folder, channel and group names.
Greetings, the lady who winks and the wooden clack at the start can be switched off there.
"My own start picture" puts a PNG or JPG of yours in place of the garden.

SPACE (menu > Subtitle engines)
Tick the engines you no longer need and delete them in one go.

SETTINGS
Windows: %LocalAppData%\Yume      Mac: ~/Library/Application Support/Yume
Put your own mpv options in player/user.conf there. log.txt helps if something goes wrong.
Works on 64-bit processors from about 2009 on; 4 GB of memory is enough for the lighter models.

Yume uses mpv 0.42.0 (GPL, source: https://github.com/mpv-player/mpv), whisper.cpp 1.9.6 (MIT)
and Silero VAD (MIT). See the licenses folder.
