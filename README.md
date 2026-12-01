# Retrace

Submission for SNH'26, App Development track, **AD-05: LifeCache (Personal Experience Reconstruction Engine)**.

Retrace is an on-device engine that reconstructs a moment from scattered phone data (photos, screenshots, voice notes, calendar, location history, chat exports and files) and shows which parts are **direct evidence** and which are **inference**.

> "What happened during my college presentation last Thursday?"

Retrace reads the date and topic from the question, matches it to a calendar slot, and rebuilds the window around it:

| Time | Entry | Basis |
|---|---|---|
| 08:41 | Left Home | Evidence (location history) |
| 08:41–09:12 | Travelled to VIT Pune campus | Inferred, 75% |
| 09:12 | Arrived at VIT Pune campus | Evidence |
| 10:00–10:45 | Final-year project presentation | Planned (calendar) |
| 10:03 | Recorded a voice note | Evidence |
| ~10:03 | Presentation began | Inferred from the first recording |
| 10:24 | Friend's photo, EXIF said 04:54 | Conflict: UTC camera clock, corrected |
| 11:30 | Debrief with project guide | Planned, **contested**: location puts you 6.9 km away |

## What the prototype covers

| Requirement | How |
|---|---|
| Multimodal ingestion | Photo library scan (EXIF time + GPS, screenshot detection), dictated voice notes, `.ics` calendars, WhatsApp chat exports, Google Maps Timeline JSON, any file |
| Temporal alignment | Every signal carries its clock source with a reliability score; clocks are reconciled before anything else |
| Event clustering | Splits on time gaps over 30 min (unless a location stay bridges them) or movement over 500 m |
| Evidence confidence | Starts from clock reliability (recorder 98%, EXIF 95% … file date 50%), lowered by conflicts |
| Missing-event inference | Departures, travel (with speed sanity check), arrivals and event starts. Capped below the evidence they rest on |
| Contradiction handling | Clock disagreements (time-zone offsets detected), calendar vs location, impossible travel. Each one shows its resolution |
| Timeline reconstruction | Evidence, planned, inferred and conflict entries on one rail; silent gaps are shown, never filled |

Tap any entry to see the files, both clocks and the reasoning behind it.

## Privacy

Signals are parsed and stored on the phone (`lifecache.json` in app storage). The engine is pure Dart with no network access. The optional Gemini summary sends only the finished timeline as text, never media, and only if you build with a key:

```
flutter run --dart-define=GEMINI_API_KEY=your_key
```

## Run

```
flutter pub get
flutter test                 # 17 engine/parser tests + screen renders
flutter run                  # Android
```

On first launch, tap **Load sample day** to see a full reconstruction.

## Structure

```
lib/engine/     reconstructor (5 passes), query parser, place book, narrator
lib/ingest/     parsers (ics, WhatsApp, Timeline, EXIF), device importers, sample day
lib/model/      Signal, TimelineEntry, Contradiction, EventCluster, Gap
lib/ui/         home, reconstruction, provenance sheet, voice note
lib/theme/      tokens (8px spacing, palette, type) and Material 3 theme
```

## Third-party technology

Flutter and Material 3 · `photo_manager` · `exif` · `file_picker` · `speech_to_text` (platform recogniser) · optional Gemini API (`gemini-2.5-flash`) for the summary. Fonts: Newsreader, IBM Plex Sans, IBM Plex Mono (OFL).
