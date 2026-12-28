# Inner

A private iPhone journal for iOS 17 and later. The included project runs offline without a server or credentials.

## Run

Open [Inner.xcodeproj](Inner.xcodeproj) on a Mac with Xcode 16 or newer. Choose the shared **Inner** scheme and an iPhone simulator with iOS 17+. Press ⌘R. On a physical phone, choose your development team under Signing & Capabilities and use a unique bundle identifier. The deployment target covers iPhone 12. The interface is portrait.

**Explore demo** launches 21 synthetic days for Tigran. Try Library → Episodes to browse podcasts and videos. Choose **Demo data · Exit** to return to the private store. The sample data starts fresh on each visit.

The Xcode project is included. To regenerate after changing the file list, run `brew install xcodegen` once and `xcodegen generate` from this directory. The project links a bundled static TinyASR XCFramework. Normal builds require no Rust installation or package downloads.

## Implemented flows

- Onboarding collects optional personal details, working hours, goals, challenges, interests and language. Today includes local day check-ins, personalized suggestions, evening prompts and a shortcut to the weekend plan.
- Expand More about me in onboarding or Settings to describe work, hobbies, ways to relax and favorite things. Weekend suggestions use the latter three locally. Add optional context under What happened? when checking in. Reopen it on Today or browse past notes under Insights. JSON includes these fields.
- Journal supports writing, recording mono AAC, metering, pause, resume, playback, drafts, editing, search, date, topics, favorites and mood filters. Transcription is optional and runs locally on demand. An audio-only entry always keeps its recording.
- New freeform journal entries offer optional questions and small suggestions in English and Russian. On-device rules use today's and yesterday's check-ins, recent saved entries, focus goals and relaxation preferences. “Ask another question” considers the latest draft text. These prompts never upload drafts or insert generated text into entries.
- Use Reflect on a saved text entry to get a labeled local example. Review suggested memories in the entry or My User Manual. Only confirmed items inform future prompts. Removing an entry also invalidates dependent reports and legacy transcripts.
- Insights shows 7, 30 and 90 day summaries, sleep bars, counts, and rolling seven-day reports. Generate a report any day. Reports are written summaries. Sunday notifications are opt-in.
- Experiments track one trial at a time, daily logs, notes, before and during means with sample counts, decisions and lessons. The before window matches the trial length. Early completion uses elapsed calendar days. Weekend plans are available every day with editable activities and feedback.
- Episodes in Library and Insights includes two example links, bookmarks, custom podcast or video URLs and a related journal prompt. Opening a link requires internet access.
- Library contains ten original short reads, source links where supplied, bookmarks, read state, journal prompts and trials. Personal items store pasted text or URLs. Links open only by user action.
- Settings includes English and Russian, system/light/dark appearance, profile, goals, device authentication, reminders, audio preferences, JSON and Markdown exports and confirmed deletion.

## Architecture and data flow

SwiftUI views use the Observation-based Store injected from the root, SwiftData queries and feature-specific state. Core/Models.swift defines the schema, calendar helpers, exports and cascade rules. Core/AI.swift defines the AIService boundary. Recording and playback keep media outside the model store. Episodes are external links. Bookmarks use KnowledgeItem. Previous generated scripts are preserved in JSON exports. The recorder samples levels eight times per second while recording. Charts read at most 90 days. The journal currently searches local entries in memory.

The private SwiftData store and media live in the app's Application Support/Private directory with complete directory protection and backup exclusion. CloudKit is disabled. Authentication uses LocalAuthentication and the device passcode fallback. The demo has a separate in-memory database and separate temporary media directory. No analytics, advertising, automatic scraping, or background uploads.

JSON contains structured records, transcripts and audio filenames. It excludes media bytes and the Keychain credential. Markdown contains journal text including drafts. Exported copies are controlled by the destination. Deletion clears local models, audio, generated files, saved reflections, reminders and the proxy token. External exports and previously transmitted data remain under their respective providers' control.

## Verification

Run the following from the project root. Replace the destination name with a simulator from the first command. The recording UI test uses a simulator named Inner12 with microphone permission and a working host audio input.

```sh
xcrun simctl list devices available
xcodebuild -project Inner.xcodeproj -scheme Inner -destination 'platform=iOS Simulator,name=Inner12' -parallel-testing-enabled NO test
PYTHONPATH=Backend Backend/.venv/bin/python -m unittest discover -s Backend/tests
```

The backend tests use mocked provider responses. See [simulator captures](Screenshots).

### Earlier simulator results before TinyASR

Xcode 26.6 built Debug and Release for the iPhone 12 simulator on iOS 26.5. Six unit tests, three UI flows and four backend tests passed across the runs. The recording UI test checked that the editor could close while microphone startup was pending, then skipped capture because the host input was unavailable. The revised episode library and its tests were compiled without launching another simulator.

The Release simulator bundle occupied 3.0 MB. One idle Release sample on the demo Today view showed 0.0% CPU and about 254 MiB resident memory on the Mac. Simulator RSS includes shared runtime pages. Physical iPhone 12 energy and peak memory, iOS 17 runtime behavior, actual audio capture, biometric authentication, live notifications, the system export picker and live OpenAI requests remain unverified.

## Limits

Local reflections quote excerpts and use simple prompts. The safety response is a limited keyword fallback. Weekly themes use tags and keyword matches and may miss context. Transcription may miss words, especially at segment boundaries or with background noise. System permission prompts follow iOS language preferences. Changing the app language preserves previously saved text. Current analytics are descriptive. No causal inference or medical assessment is performed.

## Offline transcription

Finish recording or edit an entry with retained audio. Choose English or Russian and tap **Transcribe**. Review the appended text before saving. Cancelling leaves the original audio and text intact. No Apple Speech service, account or model download is needed.

The default Store injects TinyASRService. A serial Swift actor loads the bundled INT4 model on demand and frees it after each job. Core Audio converts mono AAC to 16 kHz Float32. We decode independent windows of up to 15 seconds, splitting near quiet intervals to preserve the tail of continuous speech. PCM buffering stays bounded as recordings grow. The returned text grows with the recording.

[Upstream TinyASR](https://github.com/dkaraush/tinyasr/tree/39021c5372df3d311c9968583c60331e03ab097b) supplies the Rust source under Vendor/TinyASR and the en-ru-uk model under Inner/Resources/ASR. Review GPL-3.0-or-later distribution terms for the library and weights before shipping. Silero VAD is MIT licensed. License texts ship in the app.

To rebuild the static library with Xcode and Rust installed, run

```sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios
bash Scripts/build-tinyasr.sh
```

For a macOS smoke test install FFmpeg and the Samantha and Milena system voices, then run `bash Scripts/check-tinyasr.sh` with Rust and Xcode available. This generates temporary synthetic fixtures for English, Russian, silence, cancellation, missing input, repeated sentences and a longer story. It does not open a simulator or read journal data.

## Online discussion

Vent connects only after a user joins a community. Enter the community HTTPS base address on that tab. To prefill it in a distributed build, supply CommunityBaseURL in the application Info.plist. Each installation keeps a private ownership key in Keychain for each configured server. Readers see anonymous text. Server operators can associate requests to their service. The server receives text composed in the discussion and never receives journal entries, check-ins, or recordings. To remove an online post or reply, use its Delete action while connected to that server.
