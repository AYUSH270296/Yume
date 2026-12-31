# Which model understands Japanese best?

This compares ways of getting English subtitles from Japanese speech, so that Yume's defaults rest on measurements.

- **One step:** Whisper listens and writes English directly.
- **Two steps:** Whisper writes down the Japanese, then a small translation model turns it into English.

The recordings are 60 sentences from [FLEURS](https://huggingface.co/datasets/google/fleurs) (CC BY 4.0), which has human translations. Each is tested as it is, 1.3 times as fast, and with music and a crowd mixed in. These are read sentences, not real television, so real shows will do worse. The order of the models matters more than the numbers.

Run it from the Actions tab: **Accuracy test**. Scores: COMET (meaning, higher is better), chrF and BLEU (wording, higher is better).
