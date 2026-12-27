# Visibility Manager (`v6.12-beta`) for MuseScore Studio 4.7.7+

## Beta testing

Please test on a **copy** of your score. We’d appreciate more beta testing before submitting a fully verified version to the MuseScore community.

Found a problem or have feedback? [Open an issue](https://github.com/syntereo/MuseScore-Visibility-Manager/issues) with your MuseScore version, steps to reproduce, and what you expected versus what happened.

# Why three plugins?
* Visibility_v6_12_beta.qml is the actual Visibility Manager plugin
* Visibility_TestSuite_v1_8.qml tests shared playback, visibility, score-identity, and file-handling logic
* VisibilityCore.js contains shared helpers required by the main plugin and test suite; keep it in the same folder as both QML files
* Visibility_DevLauncher_v2.qml is for development purposes and may help to debug edits of the Visibility Manager plugin. With edits this may help debug other plugins.

# Purpose - Why a Visibility Manager?: 
* Part viewing and part playback are important parts of score management.
* Being able to solo a part/staff without touching the mixer, being able to view a part or parts while hearing all the parts, or some combination of the two.
* In larger scores this can become cumbersome as one must touch the visibility icons (eyes) for instruments and staves. Moving from one setup to another requires retouching the eyes.
* This plugin allows the user to create a "preset" that stores the setup - which parts/staves are in view, and which parts are played.

Save, manage, reorder, import, and restore per-score **Part** and **Staff** visibility presets in **MuseScore Studio 4.7.7+** with **Mixer playback state synchronization**, **truth-table status badges**, **non-destructive pre-muted note preservation**, and a **Live Object Inspector**.

Note that operations like "Show All" and "Hide All" on large scores may take several seconds. The interface may look like the plugin is frozen. Wait please.

Development note: Google Gemini and GitHub Copilot were used as AI-assisted development tools. The project maintainer reviewed and tested the resulting changes.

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

> **Note on Mixer Sync:** Because MuseScore Studio 4's modern audio Mixer (`M` / `S` buttons) is disconnected from the plugin API's legacy MIDI `Channel.mute` property, Visibility Manager silences hidden parts via `note.play` and `Staff.playbackVoice1..4`—meaning hidden parts will be silenced in playback across Muse Sounds, VSTs, and SoundFonts without lighting up the Mixer's `M` button (and changes remain fully undoable via `Ctrl+Z`).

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


### 6. How Visibility Manager Differs from MuseScore Parts
* MuseScore Studio's built-in Parts feature and Visibility Manager solve two different problems:
* MuseScore Built-In Parts (Best for Printing & Engraving): Generates separate sub-score tabs inside your .mscz file with independent page breaks, multimeasure rests, and staff scaling for individual musicians. However, opening a single Part mutes the rest of the ensemble unless you manually adjust the Mixer, and part layouts stay locked inside that specific score file.
* Visibility Manager (Best for Composing, Arranging & Rehearsal): Works in-place on your main score without creating extra tabs or duplicating staves. You can switch between instrument groups in one click, view a single part while still hearing the full ensemble (Hide + Play ghost tracks), preserve intentionally muted notes across toggles, and import your saved JSON presets into new score revisions.
In short: use Visibility Manager while writing, orchestrating, and proofreading, and use MuseScore Parts when preparing final sheet music for players.

---

## Installation

1.Remove any previous older versions from the plugins folder.
2. Copy **`Visibility_v6_12_beta.qml`** and **`VisibilityCore.js`** into your MuseScore 4 `Plugins` directory, keeping them together:
   * **Windows:** `C:\Users\<YourName>\Documents\MuseScore4\Plugins\`
   * **macOS:** `~/Documents/MuseScore4/Plugins/`
   * **Linux:** `~/Documents/MuseScore4/Plugins/`
3. Inside that `Plugins` folder, create a subfolder named **`VisibilityPresets`**.
4. Open MuseScore Studio, go to **Plugins > Manage Plugins**, enable **Visibility Manager (v6.12-beta)**, and launch it from **Plugins > Visibility Manager (v6.12-beta)**.

---

## Companion Automated Test Suite (`Visibility_TestSuite_v1_8.qml` `v1.8`)

An optional non-destructive test runner (**`Visibility_TestSuite_v1_8.qml` `v1.8`**) is included for verification and bug reporting. Copy it into the same `Plugins` directory as **`VisibilityCore.js`**, which contains the helper and playback-cache logic shared with the main plugin.
* **Suite 1 (Shared Logic & Score-Identity Lifecycle):** Verifies filename sanitization, multi-staff track slicing, truth-table tags, `eid`-based identity differentiation across same-name/same-structure scores, mid-session edit cache preservation, score-switch cache clearing, and shared chord/note/grace-note mute restoration after repeated hides.
* **Suite 2 (Real `FileIO` Rollback & Round-Trip):** Verifies failed `FileIO.write()` calls leave in-memory presets untouched, then validates JSON write/read round-trips.
* **Suite 3 (Live Score Truth Table & Double-Hide Preservation):** Uses the shared playback logic to test all three truth-table states (`v/v`, `v/h`, `h/h`) and multi-note double-hide preservation on Part #1, then verifies and restores `Part.show`, `Staff.visible`, `playbackVoice1..4`, and element, note, and grace-note `play` flags. Displays an amber `SKIPPED` banner if run without an open score and saves a structured report to `VisibilityPresets/Test_Visibility_results.json`.

---

## Companion development plugin (`Visibility_DevLauncher_v2.qml` `v2`)
Also an optional tool to launch the Visibility Manager plugin - or any musescore qml plugin file. Edit this file as needed.

---
## Changelog (`v6.12-beta`)
* **Persistent Engine ID (`eid`) Score Identity (`getScoreIdentityKey()`):** Prevents 1.5s timer false-positives and mid-session edit cache wipes while resetting stale mute caches when switching to another score tab with matching metadata.
* **Single-Source-of-Truth `root.version` & Idempotent `initPlugin()`:** Binds title, header badge, and startup logs to `root.version` and guards initialization across both `onRun` and `Component.onCompleted`.
* **Companion Test Suite `v1.8`:** Extracts the tested playback/cache, score-identity, staff-slicing, filename, and state-tag helpers into `VisibilityCore.js`; verifies grace-note preservation and reports specific objects if live-score restoration mismatches occur.

---
## Images

![MuseScore plugin manager showing Visibility Manager enabled](docs/images/enabled8.png)
* *All three plugins Enabled in MuseScore Studio manage plugins*
* You will only need the Visibility Manager (and VisibilityCore.js) to use its features. Visibility Manager v6.12-beta
* If you are a beta tester you may find the other two plugins helpful  

<br>

![Visibility Manager screenshot of sample test suite run](docs/images/test_suite_run45.png)
* *A sample successful test suite run*  

<br>

![Visibility Manager screenshot preset to show and play all parts/staves](docs/images/all_preset.png)
* *Plugin with all staves showing and playing*
* *See in the "Layout" tab all of the instruments or parts and their staff or staves along with the visibility "eyes"*  

<br>

![Visibility Manager screenshot to play all parts but only show the bass part/staff](docs/images/bass_part.png)
* *A preset for showing only the bass part but allowing all staves to play*  

<br>

![Visibility Manager screenshot of the "Layout" eyes for controlling visibility and playback](docs/images/eyes.png)
* *Toggling the eyes for part/staff visibility and playback*  

<br>

![Visibility Manager screenshot showing inspector dump of selected bass note](docs/images/Inspect_Selected_Bass_Note.png)
* *Selecting the first note of the bass line and then clicking "Inspect Selected" for the Live Object Inspector TextArea.*
* *This is currently set to show the first 120k characters. See the "appendToInspector(msg)" function in the qml.*  

<br>

![Visibility Manager screenshot showing inspector dump of "nothing selected"](docs/images/nothing_selected.png)
* *Nothing selected returns the basic score part/staff list.*  

 <br>
 
![Visibility Manager screenshot showing staff eye not toggled](docs/images/eye_not_toggled.png)
* *The MuseScore plugin API does not give access to the layout's staff "eye" icon*
* *So, toggling the plugin's staff visibility does not toggle the MuseScore Layout eye icon for the associated staff or staves - even though the part is hidden as if the staff eye is toggled closed*
* *Note that the "Alto Saxophone" staff is hidden but still plays*
* *This is unfortunate as it does not fully synchronize the plugin and the layout views*  

<br>

![Visibility Manager screenshot showing both part and staff eyes toggled](docs/images/both_eyes_toggled.png)
* *The MuseScore plugin API does give access to the layout's instrument "eye" icon and associated staff/staves icons*
* *So, toggling the plugin's part/instrument visibility does toggle the MuseScore Layout eye icon for the part/instrument and associated staff or staves*  
  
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
