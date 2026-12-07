<div align="center">

<img src="docs/logo.png" width="96" alt="Retrace logo">

# Retrace

**Ask about any moment of your life. Get it back as a timeline, with proof.**

Submission for **SpectoV National Hackathon SNH'26**, App Development track
Problem **AD-05: LifeCache, Personal Experience Reconstruction Engine**

![Flutter](https://img.shields.io/badge/Flutter-3.41-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.11-0175C2?logo=dart&logoColor=white)
![Android](https://img.shields.io/badge/Android-on--device-3DDC84?logo=android&logoColor=white)
![Gemini](https://img.shields.io/badge/Gemini-3.5%20Flash-FF653F?logo=googlegemini&logoColor=white)
![Tests](https://img.shields.io/badge/tests-48%20passing-3730AA)

</div>

<br>

<table>
<tr>
<td width="33%" align="center"><img src="docs/screens/ask.png" alt="Ask screen"><br><sub><b>Ask</b> by typing, tapping a suggestion or speaking in English, Hindi or Marathi</sub></td>
<td width="33%" align="center"><img src="docs/screens/timeline.png" alt="Timeline with answer card"><br><sub><b>Timeline</b> with a direct answer on top and every claim linked to its evidence</sub></td>
<td width="33%" align="center"><img src="docs/screens/sources.png" alt="Sources screen"><br><sub><b>Sources</b> read from the phone itself, nothing uploaded</sub></td>
</tr>
</table>

---

## The problem

Our phones remember almost everything we do, but in pieces. A photo here, a voice note there, a calendar invite, a location ping, a WhatsApp message, an hour on an app. Each one sits in its own folder with its own clock, and none of them know about each other.

AD-05 asks for an **on-device system that rebuilds an event from those fragments**:

> *"What happened during my college presentation last Thursday?"*

The answer has to be a timeline, and it has to be honest about which parts were **recorded** and which parts were **worked out**.

## The solution

Retrace reads the date and topic out of the question, gathers every signal around it, and runs a five-pass engine on the phone:

```mermaid
flowchart LR
    A[Photos, recordings,<br>calendar, location,<br>chats, screen time] --> B[1. Align clocks]
    B --> C[2. Cluster into moments]
    C --> D[3. Score confidence]
    D --> E[4. Infer missing steps]
    E --> F[5. Resolve conflicts]
    F --> G[Timeline<br>+ answer]
```

For the example question it produces something like this, with every row traceable back to the files behind it:

| Time | Entry | Basis |
|---|---|---|
| 08:41 | Left Home | **Recorded** (location history) |
| 08:41 to 09:12 | Travelled to VIT Pune campus | Worked out, 75% |
| 09:12 | Arrived at VIT Pune campus | **Recorded** |
| 10:00 to 10:45 | Final-year project presentation | Planned (calendar) |
| 10:03 | Recorded a voice note | **Recorded** |
| ~10:03 | Presentation began | Worked out from the first recording |
| 10:24 | Friend's photo, EXIF said 04:54 | Conflict: camera clock in UTC, corrected |
| 11:30 | Debrief with project guide | Planned, **contested**: location puts you 6.9 km away |

Tap any row to see the source files, both clocks and the reasoning.

## What it covers

| AD-05 asks for | How Retrace does it |
|---|---|
| **Multimodal data ingestion** | Photo library (EXIF time and GPS, screenshots detected), recordings and voice notes, the phone calendar (Google and Outlook calendars sync into it), screen time per app, `.ics` files, WhatsApp chat exports, Google Maps Timeline JSON, any document |
| **Temporal event alignment** | Every signal carries its clock source and a reliability score (recorder 98%, EXIF 95% … file date 50%). Time-zone offsets in camera clocks are detected and corrected before anything else runs |
| **Event clustering** | A new moment starts after a 30 min gap (unless a location stay bridges it) or a move of more than 500 m. Moments are named after the place, or the part of the day |
| **Evidence confidence** | Starts from clock reliability and drops with every conflict. Shown as a percentage on each entry |
| **Missing-event inference** | Departures, travel (with a speed sanity check), arrivals and event starts. An inference is always capped below the evidence it rests on |
| **Contradiction handling** | Clocks that disagree, calendar vs location, impossible travel. Each conflict is shown with how it was resolved |
| **Timeline reconstruction** | Recorded, planned, worked-out and conflict entries on one rail. Silent stretches are shown as gaps and never filled in |

## Answers in plain words

Above the timeline, an answer card replies to the question directly.

- **Gemini looks at the moment, not just the text.** It gets the timeline plus up to 10 small photos spread across the day (about two each for morning, afternoon, evening and night) and up to 2 short recordings.
- **Recorded or worked out, on every point.** Each point links to the photos, recordings or events behind it.
- **Any language.** Ask in Hindi, Marathi, Hinglish or English, typed or spoken, and the answer comes back in the same language.
- **Guardrails.** Inappropriate questions are declined on the phone before anything is sent. Questions about self-harm get a caring reply with the Tele-MANAS helpline.
- **No raw errors.** Offline, over the limit or a bad key, the card quietly falls back to an answer written on the phone.
- **Saved answers.** Ask the same thing again and the saved answer shows at once, as long as the evidence has not changed.
- **Bring your own model.** Settings, Answers takes your own key and model for Gemini or any OpenAI-compatible provider (OpenRouter, OpenAI, Groq, a local Ollama), or keeps answers on the phone only.

While Gemini works, a small catch-the-moments game plays instead of a spinner, and if you have scrolled away, a pill tells you the answer is ready.

## Also in the app

- **Moments** as full-screen stories, with a route map and photo gallery for each one
- **The day in short**: a colour-coded summary by part of the day, and phone use by app
- **Search** inside a timeline, and **Export** as a designed PDF report
- **Guided tours** that point at the real screen, for first launch and for each part of the app
- Light and dark themes

## Privacy

Everything except the answer card happens on the phone. Signals are parsed, stored and reconstructed locally, and the engine is pure Dart with no network access. The answer card only sends the small sample described above, and it can be set to text only or switched off in Settings. Deleting signals in Retrace never touches your original photos or files.

## Tech stack

| Layer | Technology |
|---|---|
| App | Flutter 3.41, Dart 3.11, Material 3 |
| Engine | Pure Dart: query parser (English, Hindi, Marathi dates), 5-pass reconstructor, place book |
| Device data | Kotlin platform channel for `CalendarContract` and `UsageStatsManager`; `photo_manager` for photos and audio; `exif` |
| Imports | `file_picker` for `.ics`, WhatsApp exports, Maps Timeline JSON and documents |
| Voice | `speech_to_text` (platform recogniser, en-IN, hi-IN, mr-IN) |
| Answers | Gemini API (`gemini-3.5-flash`, falling back to `gemini-3.5-flash-lite`) over REST with `http`, or any OpenAI-compatible API; `image` to shrink photos |
| Maps | `google_maps_flutter` |
| Report | `pdf` and `printing` |
| Feel | `flutter_animate`, `mesh_gradient`, `siri_wave`, `audioplayers` |
| Type | Plus Jakarta Sans (OFL) |

## Run it

Keys go in `android/local.properties`, which is git-ignored:

```properties
MAPS_API_KEY=...          # route map
GEMINI_API_KEY=...        # answers
GEMINI_API_KEY_DEMO=...   # optional, used with -PdemoKey
```

```bash
flutter pub get
flutter test                              # engine, parser, AI and screen tests
flutter run                               # Android
flutter build apk --release -PdemoKey     # release build with the demo key
```

Without a Gemini key the app still works, and answers are written on the phone. On first launch, tap **Load sample day** to see a full reconstruction straight away.

## Project layout

```
lib/
  engine/   query parser, reconstructor (5 passes), place book, narrator
  ai/       answerer, prompt and media sampling, guardrail, on-device answers, LLM client, saved answers
  ingest/   parsers (ics, WhatsApp, Timeline, EXIF), device importers, sample day
  model/    Signal, TimelineEntry, Contradiction, EventCluster, Gap
  ui/       ask, timeline, moments, sources, settings, tours, PDF report
  theme/    tokens (8 px spacing, palette, type) and theme
android/    MainActivity.kt: calendar, screen time and key channels
test/       engine, AI and golden screen tests
```

## Future work

- **Gmail and Outlook mail.** Tickets, invites and receipts are strong evidence of where you were. Reading mail needs Google's restricted `gmail.readonly` scope, which requires a security review, and a Microsoft Graph app for Outlook, so it was left out of the prototype. The plan is to fetch only matching messages and read them on the phone.
- **More sources.** Health Connect (steps, workouts, sleep), Spotify history, payment SMS, Telegram and Instagram exports.
- **Calendar accounts by name.** Show which Google and Outlook accounts are syncing into the phone calendar.
- **Fully on-device answers** with Gemini Nano where the phone supports it.
- **Background capture**, so a day can be rebuilt without importing anything.
- **The whole app in other languages.** Answers and voice already are; buttons and labels are next.
- **iOS.** The engine and UI are Flutter; the calendar, recordings and screen time bridges are Android-only today.

---

<div align="center">
<sub>Built by <b>Kabir Singh Khanuja</b> for SNH'26</sub>
</div>
