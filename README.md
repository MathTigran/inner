<div align="center">

<img src="docs/assets/icon.png" width="90" alt="Inner">

# Inner

**A private journal and mood tracker for iPhone with voice notes and weekly reflections.**

**[Visit the Inner website and try a journal prompt →](https://mathtigran.github.io/inner/)**

[Get started](#get-started) · [Developer guide](DEVELOPMENT.md) · [Feedback](https://github.com/MathTigran/inner/issues)

iOS 17+ &nbsp; · &nbsp; SwiftUI &nbsp; · &nbsp; SwiftData &nbsp; · &nbsp; English and Russian

</div>

---

> Yesterday’s check-in looked tough. How are you feeling today? Has anything eased?

Inner draws on recent entries and check-ins to ask a question that fits your day. Record a voice note, write a few lines, or dismiss the prompt and start wherever you like. At the end of the week, bring your observations together in a written reflection.

<p align="center">
  <img src="Screenshots/Today.png" width="23%" alt="Today with voice recording and check-in scores">
  <img src="Screenshots/Journal.png" width="23%" alt="Journal timeline">
  <img src="Screenshots/Insights.png" width="23%" alt="Weekly averages and sleep chart">
  <img src="Screenshots/TodayDark.png" width="23%" alt="Today in dark mode">
</p>

<p align="center"><sub>iPhone 12 Simulator · 21 days of fictional entries in demo mode</sub></p>

## Why I built Inner

My interest in mental health inspired me to build Inner. I wanted a place to reflect on my day and track how I feel over time. A mood score can tell me it was a hard day. A few words about what happened can help me understand why.

— Tigran, creator of Inner

## A week with Inner

| Tab | What you can do |
| --- | --- |
| **Today** | Rate your mood, energy, stress and focus. Log your sleep and add a little context under “What happened?” |
| **Journal** | Write or record an entry, ask for a follow-up question and find past entries by date, topic or mood. |
| **Insights** | Review 7, 30 or 90 days of check-ins. Generate a weekly report and decide which observations belong in My User Manual. |
| **Library** | Save articles, podcasts and videos. Open an episode at its source and write down what you’d like to try. |

### Try one small experiment

Suppose you find it hard to switch off after work. For one week, try taking a ten-minute walk before dinner. Log each walk and check in on your energy. Inner shows your average scores before and during the experiment, along with the number of observations. You decide whether the walk is worth keeping in your routine.

The weekend planner starts with a question. *How would you like to feel on Monday?* Your hobbies and favorite ways to unwind help shape the suggestions.

[Explore daily tips on attention, motivation and sleep](https://mathtigran.github.io/inner/#ideas)

## Get started

This early version requires a Mac with Xcode. You can try it in an iPhone simulator or install it on an iPhone running iOS 17 or later.

```bash
git clone https://github.com/MathTigran/inner.git
cd inner
open Inner.xcodeproj
```

1. Select the **Inner** scheme and an iPhone simulator. Each simulator has its own local database.
2. Press **⌘R**. For a physical iPhone, first select your team in **Signing & Capabilities** and set a unique bundle identifier.
3. Choose **Explore demo** for sample data or **Get started** to set up your private journal.

The Xcode project is included. The journal works offline. The optional Vent tab connects to a community server after you join. Write a separate public post or reply there. Your journal, check-ins and recordings stay on your device.

## Privacy

- Your journal, profile and recordings stay on your device by default. You can lock Inner with Face ID or your device passcode.
- Journal prompts use on-device rules. The app labels demo reflections so you can tell how they were generated.
- Transcription, journal prompts and weekly reflections run entirely on your iPhone.
- Settings lets you export structured data as JSON, export your journal as Markdown or delete your data. Audio files are excluded from exports.

## Project status

After recording, choose English or Russian and tap **Transcribe**. [TinyASR](DEVELOPMENT.md#offline-transcription) runs on your iPhone, even in airplane mode. Review the text before saving. You can also transcribe an existing recording by editing its entry. External episode links open in your browser and require internet access.

Browse the [iOS app](Inner), [optional FastAPI backend](Backend) and [website](docs). The [developer guide](DEVELOPMENT.md) covers architecture, tests, known limitations and server setup.

[Report an issue or suggest an idea](https://github.com/MathTigran/inner/issues). Please use fictional journal entries in public reports.
