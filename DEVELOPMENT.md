# theinner

A private iPhone journal for iOS 17 and later. The included project runs offline without a server or credentials.

## Release 1.0.0 (16)

The visible feed and comment list support pull-to-refresh even when short. The loopback test exercises report confirmation, cancellation and withdrawal. Withdrawal receipts live in the current Feed session only. A dismissed banner or app restart loses that shortcut. Release the community API with DELETE support before the iOS update. A previous client can still submit reports but cannot withdraw them. Experiment scheduling is independent of notification consent.

## Release 1.0.0 (15)

The iOS client joins the public feed only after consent. Run the synthetic service with the backend environment active using `python3 Scripts/test-feed.py` from the repository root before running the loopback test. A failed check must leave the draft editable. The test verifies refusal of a contact handle, resubmission, immediate visibility and ownership labels. Deploy the backend before updating clients. See [the publishing contract](Backend/COMMUNITY.md).

## Personal memory · build 10

PersonalRecall checks up to 120 earlier journal roots on device. It uses two distinct shared words or normalized concepts from a short English/Russian vocabulary, within the first 250 action and 1,500 body characters. It gives completed situations a ranking bonus. Similarity is tentative. It does not infer a mood or causal effect. A confirmed link loads by UUID even outside the search window. The card shows at most one eligible follow-up predating the new entry. Follow-ups, drafts and private-only entries cannot be suggested as roots. No transcript index, network request or copy of the old text is created.

Optional SwiftData fields keep confirmed and rejected IDs and per-entry suppression across restarts and journal backups. The automatic suggestion preference is local to the device and defaults off. Unlink rejects that pair for automatic matching. Manual selection overrides a rejection. Deleting the source clears links.

## Run

Open [Inner.xcodeproj](Inner.xcodeproj) on a Mac with Xcode 16 or newer. Choose the shared **Inner** scheme and an iPhone simulator with iOS 17+. Press ⌘R. On a physical phone, choose your development team under Signing & Capabilities and use a unique bundle identifier. The deployment target covers iPhone 12. The interface is portrait.

**Explore demo** launches 21 synthetic days for Tigran. Try Discover → Supporting entries to review a four-attempt experiment. Legacy features are under Capture → More tools on a configured profile. Choose **Demo data · Exit** to return to the private store. The sample data starts fresh on each visit.

The Xcode project is included. To regenerate after changing the file list, run `brew install xcodegen` once and `xcodegen generate` from this directory. The app uses on-device Apple Speech. Legacy TinyASR files are excluded from the app target.

## Journal and one pinned goal · build 8

Journal is the first native tab, including before profile setup. My Manual opens from Discover. Capture reads one recent entry via a bounded SwiftData query. After a successful save, an in-memory UUID opens that exact item. On backgrounding, the shortcut returns to the latest creation date. Drafts and journal-only entries show a generic label. No preview text is cached.

One optional goal ID and title belong to UserProfile. JournalEntry stores an optional ID, original title and explicit step, obstacle or thought category. Edits to the goal preserve its ID. Unpinning retains journal context and a new goal receives a new ID, even with identical wording. Excluded and draft entries stay out of goal history. The counts describe user choices and do not estimate completion. Goal data stays local and is included in JSON and encrypted transfers. Older snapshots decode missing fields as nil.

## My day · build 7

Capture and the no-profile landing offer the most recent eligible day from today or yesterday. For earlier dates use Journal → Filters → Date. Open **My day** for a calendar, a short review and a chronological list. Existing audio and photos stay on the original entries. A day is generated locally when viewed. It never writes a second copy, changes the original, grants permission or contacts a server.

- DayReview reads a calendar day, its preceding seven days and scheduled returns for the next day. It excludes drafts, journal-only and future entries. A word needs two distinct notes on that day. At equal counts the alphabetically first matching word is shown. Earlier sources match the same token. This is literal matching with the WordWeek exclusions.
- The optional next step creates an ordinary experiment scheduled for 18:00 local time tomorrow with notifications off. It can be changed through the existing return picker. It is not inferred from sensitive journal text.
- JournalEntry.broughtJoy is optional for migration. It is independent of stars, mood and inferred sentiment. JSON and encrypted journal snapshots include it. Unmarked historical entries stay unmarked. JoyReview counts distinct marked dates per word, reports one recurring word across at least two dates, and links to matching notes. Unmarking, hiding, deleting or editing changes the live result.
- Insights compares consecutive 7, 30 or 90 calendar days using explicit check-in mood ratings only. Counts show both tails (1–2 and 4–5) and coverage. Missing days have no score. The on-device history fetch is bounded to 180 days.
- UI smoke tests are Flows/testDayLoop and Flows/testRussianDay. Use synthetic data only. See DayReviewTests for eligibility, backup compatibility, repetition thresholds, scheduling and missing-day behavior.

## Seven writing days · build 6

Capture offers a private invitation on the seventh distinct local date with journal text. Opening the app alone never counts. After viewing, the home invitation waits for seven newer writing dates. The seven-day view of Discover always offers the rolling report once eligible. The date range printed on the word report may be longer than the calendar week shown on Discover.

WritingDays reads SwiftData in batches of 32. It excludes future entries, drafts, hidden entries, empty text and the generated recording placeholder. The sheet passes plain values for at most 14 writing dates to WordWeek. It ignores case, common English and Russian fillers, tokens outside 3–40 letters and chunks with digits, @ signs or slashes. It ranks repeated exact forms by count, then by distinct days and alphabetical order. Equal first-place counts are labelled as ties. The chart and source links distinguish repeated mentions within one day from repetition across days. No topic, sentiment or diagnosis is inferred. The prompt invites the user to interpret the word.

The system stores only the most recent review date in local settings. It recomputes from eligible entries on opening the sheet and after visiting a source. The date is not transferred. No private text or word counts go to a server. An isolated debug fixture with six dates supports the end-to-end unlock test.

## Pilot architecture

Capture, Discover, Experiments and My Manual each own a navigation stack. Capture opens without a profile. Daily check-ins also work without a profile. Settings can hide the separate Feed tab. Ordinary notes may become experiments without copying the note.

- **Storage.** Optional fields extend JournalEntry. A saved top-level action supplies the expectation, source, return date and optional final comparison. Each attempt is a separate dated entry linked by followUpTo. Rating-only children are valid. Deleting a root retains independently written follow-ups, clears their experiment metadata and removes dependent empty ratings. JSON includes identifiers and decision metadata. Markdown includes the same links in text.
- **Evidence.** Decisions.swift groups attempts by original UUID. Each attempt counts once in its local calendar window. The denominator includes only helped and unhelpful. Unsure and skipped remain visible. Comparison totals count explicit conclusions by completion date, once per situation. The previous window appears only with at least three distinct rated days in each window. This display rule cannot establish statistical significance. Missing and selectively recorded days limit interpretation.
- **Interpretation.** ReflectionLens offers questions suited to eligible counts. On iOS 26 with an available system model and a compatible build, opting in under Settings and expanding the question may invoke FoundationModels with anonymous counts and an allowlist of question keys. Unsupported responses and older devices use the deterministic local selection. Discover can read the seven-day summary aloud on demand. No audio file is generated. A lesson needs explicit confirmation. Changing evidence returns it to review.
- **Privacy.** Reminders use a neutral body and an opaque UUID. Pausing an experiment clears its return date and reminder while retaining its outcomes. Resuming requires a new opt-in to schedule another reminder. Demo mode never schedules them. Private capture stays in memory with protected temporary media until explicit save or discard. Locking can return the interrupted editor during the same process lifetime. Force quitting loses an unsaved private note. A leftover temporary recording is swept on next presentation of the private controls. Saved journal and experiment data survive relaunch.

### Capture, return and transfer

A situation uses a single dated follow-up with an optional user comparison. An experiment records separate attempts with their own helpfulness ratings. A situation without an expectation accepts an account of the outcome and contributes no comparison. Removing an outcome reopens the situation. TopicPattern groups explicitly saved labels by distinct calendar day within the selected period. Two days qualify for display, with links back to the entries. Drafts and excluded entries are filtered out.

Private note offers explicit draft saving on close. Journal reopens a draft directly in the editor. PhotosPicker supplies one user-selected image per new note. ImageIO resizes it to at most 1280 pixels on the longest edge and the result is re-encoded as JPEG. The original in Photos remains untouched.

JournalSnapshot v1 maps persisted records to Codable values. BackupFile wraps the manifest (32 MiB maximum) and 512 KiB media blocks using CryptoKit AES-GCM with a fresh 256-bit key per export. Authenticated data includes the file header, attachment identity and block index. The reader verifies end markers before installation. Media uses a protected temporary directory. Normal completion cleans it up and the next launch sweeps interrupted workspaces. Restoration checks for a blank destination again immediately before moving files and committing the model context. Catchable installation errors roll back the context and remove transferred media. There is no merge, account recovery or automatic sync.

Keep the recovery key outside the backup. The optional local pasteboard copy expires after two minutes. Public posts, credentials, lock configuration and notification permissions are device-specific. Re-enable notifications and model use explicitly. External copies persist after in-app deletion. Test a real Files round trip before distribution.

### On-device podcast

WeekStory builds a timeline in memory from saved journal text and ratings over seven local days. Drafts, statistics opt-outs and unselected records are excluded before linking outcomes or counting ratings. It uses localized narration templates and attributed quotes. Journal text is quoted verbatim, including first-person language and any transcription errors. No gender, feelings or motivation are inferred. Users can inspect the complete script before playing it. The optional alias and manual removals are temporary. Revisit older weeks by choosing another end date.

NarrationPlayer uses AVSpeechSynthesizer and one active passage at a time. Playback speed changes restart the current passage. Progress indicates passage number rather than elapsed time. Changing the script, leaving the view, losing the audio route or moving to the background stops playback. Voice availability and quality depend on installed iOS voices. There is no model download by the app, hosted inference, remote speech API, persistent audio render or new episode database. Earlier episode exports remain supported. CPU use, battery life and real headphone routing still require hardware testing.

## Other available flows

- Onboarding collects optional personal details, working hours, goals, challenges, interests and language. The personalized Capture screen includes daily check-ins and a shortcut to the weekend plan.
- Expand More about me in onboarding or Settings to describe work, hobbies, ways to relax and favorite things. Weekend suggestions use the latter three locally. Add optional context under What happened? when checking in. Reopen it on Today or browse past notes under Insights. JSON includes these fields.
- Journal supports writing, recording mono AAC, metering, pause, resume, playback, drafts, editing, search, date, topics, favorites and mood filters. Transcription is optional and runs locally on demand. An audio-only entry always keeps its recording.
- New freeform journal entries offer optional questions and small suggestions in English and Russian. On-device rules use today's and yesterday's check-ins, recent saved entries, focus goals and relaxation preferences. “Ask another question” considers the latest draft text. These prompts never upload drafts or insert generated text into entries.
- Use Reflect on a saved text entry to get a labeled local example. Review suggested memories in the entry or My User Manual. Only confirmed items inform future prompts. Removing an entry also invalidates dependent reports and legacy transcripts.
- Insights shows 7, 30 and 90 day summaries, sleep bars, counts, and rolling seven-day reports. Generate a report any day. Reports are written summaries. Sunday notifications are opt-in.
- The older habit tracker under More tools tracks one trial at a time, daily logs, notes, before and during means with sample counts, decisions and lessons. The before window matches the trial length. Early completion uses elapsed calendar days. Weekend plans are available every day with editable activities and feedback.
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
xcodebuild -project Inner.xcodeproj -scheme Inner -destination 'platform=iOS Simulator,name=InnerPilot' -parallel-testing-enabled NO test
PYTHONPATH=Backend Backend/.venv/bin/python -m unittest discover -s Backend/tests
```

For the synthetic suite, run the app once on a simulator named InnerPilot, then stop it. Run **bash Scripts/prepare-pilot-tests.sh** on the Mac with the simulator still booted, FFmpeg and the Samantha and Milena voices installed. It copies only missing test fixtures into the pilot app container. Scripts/Fixtures/legacy-v1.gz holds an empty-profile pre-change SQLite fixture with two invented notes and a fictional audio filename. The migration test works on a temporary copy. Without the fixtures the migration and speech fixture tests skip. Then run the command above with name=InnerPilot. The live microphone test skips on this destination. Use fictional content only.

The backend tests use mocked provider responses. See [current captures](README.md) and [historical captures](Screenshots).

### Build 5 verification

On 30 December 2026, the full InnerPilot simulator suite found a draft navigation failure. After the fix, a targeted rerun passed all 36 unit tests and five UI tests covering draft recovery, visibility of the feed, feeling-only capture, first entry and situation comparison. Across the two runs, 19 distinct UI tests passed. The microphone UI test requires a separate permissioned Inner12 simulator and was skipped. Synthetic English and Russian speech fixtures passed. All 12 local Python tests passed. The signed iPhone development archive built successfully. Physical-device testing, including restoring via Files, remains outstanding.

### Earlier simulator results before TinyASR

Xcode 26.6 built Debug and Release for the iPhone 12 simulator on iOS 26.5. Six unit tests, three UI flows and four backend tests passed across the runs. The recording UI test checked that the editor could close while microphone startup was pending, then skipped capture because the host input was unavailable. The revised episode library and its tests were compiled without launching another simulator.

The Release simulator bundle occupied 3.0 MB. One idle Release sample on the demo Today view showed 0.0% CPU and about 254 MiB resident memory on the Mac. Simulator RSS includes shared runtime pages. Physical iPhone 12 energy and peak memory, iOS 17 runtime behavior, actual audio capture, biometric authentication, live notifications, the system export picker and live OpenAI requests remain unverified.

## Limits

Local reflections quote excerpts and use simple prompts. The safety response is a limited keyword fallback. Weekly themes use tags and keyword matches and may miss context. Transcription may miss words, especially at segment boundaries or with background noise. System permission prompts follow iOS language preferences. Changing the app language preserves previously saved text. Current analytics are descriptive. No causal inference or medical assessment is performed.

## Offline transcription

Build 11 uses Apple Speech with on-device recognition required. Unsupported languages fall back to manual entry and audio retention. Historical TinyASR vendor files and weights are excluded from the target.

## Optional public feed

The separate Feed tab opens on fictional offline stories. Demo mode stays offline. A live installation can connect after an explicit action. It needs a separately provisioned HTTPS service at /api/community/. The server checks each comment and nested reply synchronously. A moderator reviews top-level posts. See [moderation and deletion](Backend/COMMUNITY.md). Deleting local journal data does not by itself erase server records. Delete online posts while the installation still has the matching Keychain key.

## Local product website

Run `bash "Open The Inner.command"` from the repository root. The preview binds to 127.0.0.1:8765, serves only docs and the feedback endpoints, and sets noindex. The two static documents share page.js and style.css. Keep canonical links, reciprocal language links and sitemap.xml in sync. The first visit uses navigator.languages[0] with navigator.language as fallback. The EN / RU links set a manual preference in localStorage. Direct /ru/ links retain their language. A blocked storage API still permits explicit language links.

Preview checks include the interactive example, six feature previews, pilot and feedback forms, manual language selection, deep links, mobile widths and blocked storage. Use fictional form data. The local SQLite database has separate interest and feedback tables. No mailing service is configured.
