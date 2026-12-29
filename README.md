# Visibility Manager (`v6.12-beta`) for MuseScore Studio 4.7.7+

## Beta testing

Please test on a **copy** of your score. We’d appreciate more beta testing before submitting a fully verified version to the MuseScore community.

Found a problem or have feedback? [Open an issue](https://github.com/syntereo/MuseScore-Visibility-Manager/issues) with your MuseScore version, steps to reproduce, and what you expected versus what happened.

# Why three plugins?
* Visibility_v6_12_beta.qml is the actual Visibility Manager plugin
* Visibility_TestSuite_v1_9.qml tests shared playback, visibility, score-identity, and file-handling logic
* VisibilityCore.js contains shared helpers required by the main plugin and test suite; keep it in the same folder as both QML files
* Visibility_DevLauncher_v2.qml is for development purposes and may help to debug edits of the Visibility Manager plugin. Note that it is not included in the zip file. With edits this may help debug other plugins.

# Purpose - Why a Visibility Manager?: 
* Part viewing and part playback are important parts of score management.
* Being able to solo a part/staff without touching the mixer, being able to view a part or parts while hearing all the parts, or some combination of the two.
* In larger scores this can become cumbersome as one must touch the visibility icons (eyes) for instruments and staves. Moving from one setup to another requires retouching the eyes.
* This plugin allows the user to create a "preset" that stores the setup - which parts/staves are in view, and which parts are played.

Save, manage, reorder, import, and restore per-score **Part** and **Staff** visibility presets in **MuseScore Studio 4.7.7+** with **Mixer playback state synchronization**, **truth-table status badges**, **non-destructive pre-muted note preservation**, and a **Live Object Inspector**.

Note that operations like "Show All" and "Hide All" on large scores may take several seconds. The interface may look like the plugin is froze. Wait please.

Development note: Google Gemini, GitHub Copilot, and Strata/swift-iq2_xs were used as AI-assisted development tools. The project maintainer reviewed and tested the resulting changes.

---

## Key Features

### 1. Per-Score Named Visibility Presets
* Save unlimited visibility snapshots per score (for example: *Full Score*, *Strings Only*, *Choir + Piano*, *Playback Only*).
* Presets are stored as human-readable JSON files inside `Plugins/VisibilityPresets/<ScoreName>_visibility.json`.
* **Transactional Save Safety:** Save, update, delete, reorder, and import operations write to disk *first* (`writePresetsToFile(candidateList)`) and commit changes to memory only after `FileIO.write()` succeeds—preventing UI/disk desynchronization if a write fails.
* **Resilient Instrument Matching:** Saved presets match Parts by `longName` and `partName` first (falling back to `partIndex`), so adding, deleting, or reordering instruments does not break existing presets.

### 2. Predictable 3-State Visibility & Playback Truth Table
Every Part and Staff row displays an explicit parentheses tag showing both its visual state and audio playback state:

| Mode | Part State & Badge | Staff State & Badge | Visual Result | Audio Result |
| :--- | :--- | :--- | :--- | :--- |
| **Show + Play** | Visible `(P=v, play)` | Visible `(S=v, play)` | Shown on page | Audible in Mixer |
| **Hide + Play** (*Playback Only*) | Visible `(P=v, play)` | Hidden `(S=h, play)` | Hidden from page | Audible in Mixer (ghost track) |
| **Hide + No Play** | Hidden `(P=h, no play)` | Hidden `(S=h, no play)` | Hidden from page | Silenced (`note.play = false`) |

### 3. Non-Destructive Pre-Muted Note & Double-Hide Protection
* **Preserves Pre-Muted Notes (`mutedNoteCache`):** Before hiding a Part, any chord, note, or grace note that was already set to `play = false` (such as muted cue notes or dead notes) is cached and restored to `play = false` when the Part is shown again.
* **Double-Hide Protection (`hiddenTracks`):** Hiding an already-hidden Part a second time does not overwrite `mutedNoteCache`, ensuring active notes still unmute properly when shown later.
* **Persistent Engine-ID Score Switch Detection (`getScoreIdentityKey()`):** Uses MuseScore 4's persistent C++ Engine ID (`curScore.eid` / `firstMeasure.eid`) so mid-session measure or instrument edits on the *same* score preserve your active mute cache, while switching to a *different* score tab (even one with the exact same `"Untitled"` name and structure) cleanly resets `mutedNoteCache` and `hiddenTracks`. Clicking **Reload List** on the same score preserves active mute caches.

### 4. Multi-Staff Mapping & Fast Single-Pass Batching
* **Accurate Multi-Staff Mapping:** Slices staves via `Math.floor(p.startTrack / 4) .. Math.floor(p.endTrack / 4)` so multi-staff instruments (Piano, Harp, Organ) align cleanly without shifting subsequent instruments.
* **Fast 30+ Staff Performance:** **Show All**, **Hide All**, **Playback Only**, and **Load Selected** batch mutations into minimal transactions with live `[Progress] Beginning / Running / Finished` timing logs.

### 5. Live Object Inspector & Score Diagnostics
* **Score Overview (Nothing Selected):** Press `Esc` in the score and click **Inspect Selected** to view total Parts, Staves, Segments, Score Items, loaded Preset count, and JSON file size.
* **Indented Object Hierarchy (Element Selected):** Select any note, rest, or marking and click **Inspect Selected** to view an indented tree of `Selected Element`, `Parent Staff`, `Staff[X] Items`, `Parent Part`, `Instrument`, and `Channel` properties (with a `120,000`-character auto-trim guardrail).

---

## Installation

1. Copy **`Visibility_v6_12_beta.qml`** and **`VisibilityCore.js`** into your MuseScore 4 `Plugins` directory, keeping them together:
   * **Windows:** `C:\Users\<YourName>\Documents\MuseScore4\Plugins\`
   * **macOS:** `~/Documents/MuseScore4/Plugins/`
   * **Linux:** `~/Documents/MuseScore4/Plugins/`
2. Inside that `Plugins` folder, create a subfolder named **`VisibilityPresets`**.
3. Open MuseScore Studio, go to **Plugins > Manage Plugins**, enable **Visibility Manager (v6.12-beta)**, and launch it from **Plugins > Visibility Manager (v6.12-beta)**.

---

## Companion Automated Test Suite (`Visibility_TestSuite_v.qml` `v1.7`)

An optional non-destructive test runner (**`Visibility_TestSuite_v1_9.qml` `v1.7`**) is included for verification and bug reporting. Copy it into the same `Plugins` directory as **`VisibilityCore.js`**, which contains the helper and playback-cache logic shared with the main plugin.
* **Suite 1 (Shared Logic & Score-Identity Lifecycle):** Verifies filename sanitization, multi-staff track slicing, truth-table tags, `eid`-based identity differentiation across same-name/same-structure scores, mid-session edit cache preservation, score-switch cache clearing, and shared chord/note/grace-note mute restoration after repeated hides.
* **Suite 2 (Real `FileIO` Rollback & Round-Trip):** Verifies failed `FileIO.write()` calls leave in-memory presets untouched, then validates JSON write/read round-trips.
* **Suite 3 (Live Score Truth Table & Double-Hide Preservation):** Uses the shared playback logic to test all three truth-table states (`v/v`, `v/h`, `h/h`) and multi-note double-hide preservation on Part #1, then verifies and restores `Part.show`, `Staff.visible`, `playbackVoice1..4`, and element, note, and grace-note `play` flags. Displays an amber `SKIPPED` banner if run without an open score and saves a structured report to `VisibilityPresets/Test_Visibility_results.json`.

---

## Companion development plugin (`Visibility_DevLauncher_v2.qml` `v2`)
Also an optional tool to launch the Visibility Manager plugin - or any musescore qml plugin file. Edit this file as needed.

---
## Change Log

### Safety & correctness fixes (merged to main, all 45 suite tests pass in MuseScore Studio 4.7.7)

**VisibilityCore.js**
* **Reserved-name guard** — `sanitizeFilename` now rejects Windows reserved names (`CON`, `PRN`, `AUX`, `NUL`, `COM0-9`, `LPT0-9`), which would crash `FileIO.write()` (e.g. a score named `CON`).
* **Measure-segment walk** — `applyTrackMapPlayState` skips non-measure segments (Tempo/Beam/Harmony) before `elementAt()`, preventing crashes on segments that don't support element lookup.
* **Stale-cache guard** — on show, a note the user manually unmuted (`play === true`) while hidden is deleted from `mutedNoteCache` before restore, so the plugin cannot re-mute a deliberately restored note on a later cycle.
* **eid-stable cache keys** — mute-cache keys moved from `tick:track:index` to each element's stable `eid` (element/note/grace/grace-child helpers, with index-key fallback). MuseScore re-tiles voices on `Staff.playbackVoice` toggles, so the old positional keys landed on the wrong note: a pre-muted note was restored to `play=true` and a neighbor got silenced. This fixed the last failing test.

---

**Structure (8 functions, `.pragma library`):**

| Function | Purpose |
|---|---|
| `getCollectionLength(col)` | Normalizes Qt collection access (`.length` vs `.count`) |
| `sanitizeFilename(rawName)` | Strips illegal chars, guards Windows reserved names |
| `getScoreBaseName(scoreObj)` | scoreName → title → "Untitled_Score" fallback chain |
| `getPartStaffSlice(p, partIdx, totalStaves)` | Converts track range to staff range (`track/4`), falls back to partIdx |
| `elementCacheKey` / `noteCacheKey` / `graceNoteCacheKey` / `graceChildCacheKey` | **eid-preferred** cache keys, positional fallback |
| `formatPartStateTag` / `formatStaffStateTag` | Human-readable state labels |
| `buildScoreIdentityKey(scoreObj)` | eid → firstMeasure.eid → firstSegment.eid → structural fingerprint |
| `applyTrackMapPlayState(score, trackPlayMap, mutedNoteCache, hiddenTracks)` | Core mute/restore engine |

---

**`applyTrackMapPlayState` — the most important function:**

The algorithm:

1. **Iterates all segments**, skipping non-measure segments (`isMeasure !== true`) to avoid cache-key collisions with Tempo/TimeSignature/etc.
2. **Per track in `trackPlayMap`:**
   - **Hide** (`shouldPlay=false`): If the track wasn't already plugin-hidden, *pre-muted* states (play=false elements, notes, grace notes, grace children) are recorded in `mutedNoteCache`. Then **all** play states on the track are set to false.
   - **Show** (`shouldPlay=true`): Each element/note/grace is restored to `!mutedNoteCache[key]` — cached entries restore as muted, uncached restore as active. The `alreadyHiddenByPlugin && el.play === true` guard detects voice re-tile (notes merged from disabled voices) and deletes stale cache entries. Cache entries are consumed (deleted) after restore.
3. **Updates `hiddenTracks`** for each track in the map.

**Correctness checks I walked through:**

- **Double-hide (hide→hide→show):** First hide records pre-muted entries and mutes. Second hide sees `alreadyHiddenByPlugin=true` for the track, so it skips cache recording (prevents overwriting the cache with entries from the already-muted state). Show restores from cache correctly. ✓
- **Voice re-tile:** The `eid`-based cache keys survive `playbackVoice` toggles that merge notes across tracks. The positional fallback keys don't survive, which is why eid is preferred. ✓
- **Double-show (show→show):** First show clears `hiddenTracks` and cache. Second show has `alreadyHiddenByPlugin=false` and empty cache → `!undefined = true` → play stays true. No harm. ✓
- **Pre-muted notes:** Notes that were `play=false` before the plugin hid the track are cached, then restored to `false` on show. ✓

---
**Visibility_v6_12_beta.qml**
* **Unsaved-score preset paths** — in-memory (unsaved) scores get a filename suffix derived from a hash of the score's `eid`, so two "Untitled" tabs never share and overwrite the same preset file; saved scores keep the plain name-based path.
* **Null-staff fallback** — staff lookup in `toggleBadgeItem` corrected (`true` → `false`), removing a null-staff access on a single-staff instrument at the slice end.

**Visibility_TestSuite_v1_9.qml**
* **Per-layer commands** — `setSuitePartState` split into two `startCmd`/`endCmd` blocks (visibility + voices, then playback restore), so the voice re-enable flush at `endCmd` no longer overwrites the cached mute restore; version/title bumped to 1.9.

---

**What it is:** An automated non-destructive test suite (v1.9) for the MuseScore 4 Visibility plugin. It runs as a `MuseScore { pluginType: "dialog" }` that self-runs on `Component.onCompleted` and `onRun`, displays results in a scrollable log area, and writes a JSON report to disk.

**Three test suites:**

| Suite | What it tests | Requires a score? |
|---|---|---|
| **1 – Shared Logic & Score-Identity Helpers** | `sanitizeFilename`, `getPartStaffSlice` (single- and multi-staff), `formatPartStateTag`/`formatStaffStateTag`, `buildScoreIdentityKey` (eid uniqueness, structural-edit stability, fallback key), `applyTrackMapPlayState` (mute/restore of chords, notes, grace notes; cache lifecycle) | No |
| **2 – Real FileIO Rollback Safety & JSON Round-Trip** | `FileIO.write()` to a nonexistent dir returns false (rollback safe), valid write + parse round-trip preserves preset data | No |
| **3 – Live Score Truth Table, Double-Hide & Playback Preservation** | 3-row truth table for `Part.show` / `Staff.visible` / `playbackVoice1..4`; pre-muted notes stay muted through double-hide→show; active notes restore; all original states are restored and verified at the end | Yes |

**Key architecture details:**

- All logic helpers delegate to `VisibilityCore.js`.
- `assertEqual` / `assertTrue` record PASS/FAIL to `testRecords` and the log area.
- Suite 3 snapshots every part/staff voice flag and every element/note/grace-note `play` state before mutating, then restores them in a `finally` block and asserts zero mismatches — the "non-destructive" guarantee.
- `setSuitePartState` uses two separate `startCmd()/endCmd()` pairs (visibility+voices first, then `applyTrackMapPlayState` in its own command), mirroring the production plugin's "golden rule #4."
- Results banner color-codes: green (all pass), amber (skipped), red (any fail).
- A structured JSON report is written to `VisibilityPresets/Test_Visibility_results.json`.

**Observations worth noting:**

1. **Suite 3 skip guard** — if no score is open, Suite 3 is skipped cleanly, so the suite is runnable standalone.
2. **FileIO error handler** — `onError` appends to the log; the nonexistent-directory write test relies on `FileIO.write()` returning `false`, which is the documented MuseScore behavior.
3. **Double-hide test** — intentionally calls `setSuitePartState(false, false)` twice consecutively to verify the mute cache survives the second hide, then un-hides once.


---

## Images

![MuseScore plugin manager showing Visibility Manager enabled](docs/images/enabled8.png)
* *All three plugins Enabled in MuseScore Studio manage plugins*
* You will only need the Visibility Manager to use its features. Visibility Manager v6.12-beta
* If you are a beta tester you may find the other two plugins helpful

![Visibility Manager screenshot of sample test suite run](docs/images/test_suite_run45.png)
* *A sample successful test suite run*

![Visibility Manager screenshot preset to show and play all parts/staves](docs/images/all_preset.png)
* *Plugin with all staves showing and playing*

![Visibility Manager screenshot to play all parts but only show the bass part/staff](docs/images/bass_part.png)
* *A preset for showing only the bass part but allowing all staves to play*

![Visibility Manager screenshot of the "Layout" eyes for controlling visibility and playback](docs/images/eyes.png)
* *Toggling the eyes for part/staff visibility and playback*


![Visibility Manager screenshot showing inspector dump of selected bass note](docs/images/Inspect_Selected_Bass_Note.png)
* *Selecting the first note of the bass line and then clicking "Inspect Selected" for the Live Object Inspector TextArea.*
* *This is currently set to show the first 120k characters. See the "appendToInspector(msg)" function in the qml.*

![Visibility Manager screenshot showing inspector dump of "nothing selected"](docs/images/nothing_selected.png)
* *Nothing selected returns the basic score part/staff list.*

---

## Visibility Manager and MuseScore Parts - Feature & Workflow Comparison  

| Dimension	| MuseScore Studio 4 Built-In Parts	| Visibility Manager (v6.12-beta) |
| :--- | :--- | :--- |
| Core Purpose | Generate print-ready sheet music for individual players or sections. | Switch rehearsal/editing views and playback rapidly inside the main score. |
| File & Score Architecture | Creates separate score tabs stored inside the .mscz container, each with its own independent layout, page breaks, and staff sizing. | Operates live on the single main score without duplicating staves or creating extra score tabs. |
| Switching Speed | Opens a separate tab that must be generated and laid out first (can lag on 30+ staff scores). | Switches views in-place in ~0.3 seconds via single-pass batching, keeping your exact scroll position and zoom. |
| Audio Playback ("Ghost Tracks") | Opening a Flute part plays only the Flute unless you manually open the Mixer and unmute other instruments. | Supports Hide + Play (S=h, play) out of the box—letting you look at just the Flute or Bass staff while still hearing the full ensemble. |
| Pre-Muted Note Safety | Tied to the part's layout and Mixer state. | Preserves intentionally muted cue/dead notes (mutedNoteCache) across hide/show cycles and supports full Ctrl+Z undo. |
| Portability & Reuse | Part layouts are locked inside that specific .mscz file and cannot easily be transferred to a new revision. | Stores presets as portable JSON files (VisibilityPresets/) that can be imported into new score revisions or templates. |
| Independent Engraving | Yes—supports custom system breaks, multimeasure rests, and transposition per part without affecting the full score. | No—hiding staves reflows the main score's vertical spacing rather than maintaining separate page-turn layouts. |

---
## License

Visibility Manager is distributed under the GNU General Public License, version 3.0. See [LICENSE](LICENSE).
