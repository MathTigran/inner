<div align="center">

<img src="docs/assets/icon.png" width="90" alt="theinner">

# theinner

**You’ve been here before. Remember what helped.**

A private iPhone journal for finding out what actually works for you.

[Website](https://theinner.online/) · [Get started](#get-started) · [Developer guide](DEVELOPMENT.md) · [Feedback](https://github.com/MathTigran/inner/issues)

iOS 17+ &nbsp; · &nbsp; SwiftUI &nbsp; · &nbsp; SwiftData &nbsp; · &nbsp; English and Russian

</div>

---

## Free iPhone pilot · 1.0.0 (16)

**New in build 16.** Schedule a time to record an experiment’s result, with a separate optional notification. Pull down to refresh the feed or comments. Contact the team at the top of the feed. A flag opens a confirmation. After sending, tap **Withdraw report** on the banner to undo your own report while it is active.

**New in build 15.** Public comments and replies appear as soon as they pass the server’s automatic checks. If a comment is declined, edit the draft and try again. A moderator reviews each new top-level post. Active reports hide a message for review. The [feed guide](Backend/COMMUNITY.md) explains the limits of these safeguards and what the operator can see.

**What happened last time?** Save a thought and tap the question below your saved entry, or open a past entry in Journal. Compare an earlier situation with its last recorded follow-up at the time, open either source and decide whether to link them. Choose an entry manually if the suggestion misses. You can unlink or reject a match. Settings → Suggest similar entries after saving enables a closed hint with no past text.

**Try it in English demo mode.** Save “Walk for ten minutes after work” and open the question. The earlier experiment has several attempts. The card shows the latest recorded one before your new note. Open the source for the other attempts.

**Where did my thought go?** Open **Journal**, the leftmost tab. A successful save also leaves a shortcut on Capture. Tap it to reopen the exact entry. Private-only notes and drafts have no text preview on Capture.

**Keep one goal in sight.** Choose **Set a personal goal** in Capture or Journal. Tap the pinned goal to reflect or look back. Link a thought as a step forward, an obstacle or a reflection. Your choices determine what appears in the history. You can rename or unpin the goal at any time. The original wording stays with the linked notes.

**Start with one sentence.** Add a few voice or text notes throughout the day. Open **My day** to see them together, follow a repeated word back to what you said and choose one thing to try tomorrow. Tap a sun to mark a moment of joy. **Discover** brings those moments back with links to the originals. Skipping days is fine.

[How to test the pilot](PILOT.md)

Someone recommends a ten-minute walk after work. You expect it will help you switch off. A week later, can you remember which evenings it helped, which it didn’t, or what was different?

1. **Capture** the idea once, in your own words. Add a source, expectation or return date if useful. No account or questionnaire required.
2. **Experiments** keeps the original beside each outcome. You can try it again, pause it, leave a voice note or just rate it.
3. **Discover** shows the actual counts. Two helpful attempts, one unhelpful and one uncertain give **2 of 3 rated attempts**. Open the sources and see which one is still undecided.
4. **Discover → My Manual** keeps the lessons you confirm. Revisit the evidence or withdraw confirmation without losing your words.

<p align="center">
  <img src="docs/assets/Capture.webp" width="23%" alt="Create an experiment or write privately">
  <img src="docs/assets/Outcome.webp" width="23%" alt="Expectation beside a first result">
  <img src="docs/assets/Discover.webp" width="23%" alt="Weekly ratings and their sources">
  <img src="docs/assets/Manual.webp" width="23%" alt="A confirmed lesson linked to its two entries">
</p>

<p align="center"><sub>iPhone 17 Pro simulator · iOS 26.5 · fictional data</sub></p>

[First-week pilot plan and release checks](PILOT.md)

## Start with a moment

- **Private note** lets you save just a feeling. Add a word of your own, a photo, text or a voice recording. On closing a simple note you can choose **Save draft**. Open it again in **Journal**. Save before quitting.
- **Revisit a situation** lets you record something coming up, such as a difficult conversation. Add an expectation and choose a time to come back. When you return, compare the outcome with your expectation. A better-than-expected conversation never counts as a successful attempt at a habit.
- **Discover** groups repeated tags by distinct days. Tap a topic to read the entries behind it. Use **Only in my journal** to leave a private note out of suggestions and reviews.
- **Daily check-in** works even if you skip the profile. You can hide the public Feed in Settings.

## Which words keep coming back?

Write or save a transcript on seven different days to unlock **In your own words**. The invitation on Capture keeps the word private until you open it. Look in **Discover → 7 Days** to find it again. The review uses your latest seven writing dates, even if they span more than one week.

See separate counts for mentions, entries and days. Pick another recurring word, read its sources, or write a reflection. After fourteen writing days you can compare the current seven with the previous seven. All counting happens on the phone. A frequent word can be mundane or important. You decide what it means.

## Hear your week from the outside

Open **Discover → 7 Days → My week from the outside**. A narrator follows your week in the third person, quoting your original words and connecting ideas to outcomes. Choose the seven-day period, change the name or leave it blank, and remove entries before listening. The transcript links back to each entry. Voice notes need a saved transcription first.

Narration uses the system voice on the phone. There is no per-minute API charge or extra audio archive. A new listening session starts with the eligible entries for the selected week. Review the selection each time. For lasting exclusion of an experiment, switch off **Include in observations** in its detail view.

[English player](docs/assets/Podcast.webp) · [Russian player](docs/assets/RU-Podcast.webp)

## Why I built theinner

My interest in mental health inspired me to build theinner. I wanted a place to reflect on my day and track how I feel over time. A mood score can tell me it was a hard day. A few words about what happened can help me understand why.

— Tigran, creator of theinner

## Preview the website on a Mac

Double-click **Open The Inner.command** in the project root. The first run may need internet access to install the Python server dependencies. Keep its Terminal window open. The [local homepage](http://127.0.0.1:8765/) selects Russian for browsers with Russian as the primary language and English otherwise. Use **EN / RU** to remember a preference in this browser.

[Russian page](http://127.0.0.1:8765/ru/) · [Choose English](http://127.0.0.1:8765/?lang=en) · [Choose Russian](http://127.0.0.1:8765/ru/?lang=ru)

The website explains the product and collects pilot requests and feedback. The local preview stores test submissions in `.inner-pilot/local-preview/feedback.sqlite` and sends no email. Use fictional addresses only. The site has no discussion interface.

## Get started

Open the supplied local project in Xcode. This project uses on-device Apple Speech and HealthKit. Enable HealthKit for the selected app identifier before signing for a device.

```bash
open Inner.xcodeproj
```

Choose the **Inner** scheme and an iPhone simulator on iOS 17 or later. Press **⌘R**. On a physical phone choose your team in **Signing & Capabilities** first. Press **⌘U** to run tests.

- Choose **Try an idea** to begin immediately. **Private note** also lets you write freely and turn your note into an experiment later.
- Choose **Explore demo** for 21 fictional days. Open **Discover** and expand the supporting entries. Demo changes disappear on exit.
- For a persistence check use fictional content outside the demo. Try saving an expectation, quitting, returning to the experiment, recording a result and saving a lesson.

## Privacy

- Your journal, profile and recordings stay on your device by default. You can lock theinner with Face ID or your device passcode.
- Calculations run locally. With explicit opt-in on compatible devices an on-device model can choose a follow-up question using counts alone. Each rating comes from you.
- Transcription, journal prompts and weekly reflections run entirely on your iPhone.
- Settings lets you export structured data as JSON, export your journal as Markdown or delete your data. These readable exports omit photos and audio. Protect them like your journal.
- **Settings → Backup and restore** creates an encrypted .inner file including saved photos, recordings and drafts. Store the recovery key separately. Each backup uses a new key and we cannot recover it for you. Restore on a clean installation before adding a profile or entry. Check your restored journal before removing the original. There is no automatic cloud backup.

## Project status

After recording, choose English or Russian and tap **Transcribe**. Apple Speech runs only on device when the language is supported and installed. Otherwise keep the audio or type. Review the text before saving. You can also transcribe an existing recording by editing its entry. Joining Feed and opening external links require internet access.

Browse the [iOS app](Inner), [optional FastAPI backend](Backend) and [website](docs). The [developer guide](DEVELOPMENT.md) covers architecture, tests and known limitations. The journal works offline. A separate Feed tab shows fictional posts offline and supports moderated public discussions when a community server is available. The private journal is never published automatically.

[Report an issue or suggest an idea](https://github.com/MathTigran/inner/issues). Please use fictional journal entries in public reports.
