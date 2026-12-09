# Practice Sessions, Solve Breakdowns, and Rolling-Average History

Crubik organizes practice into named sessions, breaks down recorded solves by method stage, and shows the attempts behind each rolling average. This design describes the feature implemented in [PR #65](https://github.com/Hyponauts/Crubik/pull/65), building on the telemetry recording work in [#44](https://github.com/Hyponauts/Crubik/issues/44). See also the [product vision](crubik-product-vision.md), [architecture overview](architecture.md), and [device compatibility matrix](cube-device-compatibility.md).

## 1. Problem Statement and Requirements

Crubik could already time and save solves and, on supported smart cubes, retain the underlying telemetry. It did not give a cuber a way to separate practice sessions, see where time went inside a solve, or inspect the attempts behind a rolling average.

The feature must let users answer three questions: **Which session am I practicing in? Where did this solve spend its time? Which attempts explain this average?** It must do so without interrupting consecutive attempts or making local practice depend on an account or network.

- **Session isolation and historical context.** Users can keep separate histories for different practice goals. Renaming a session or changing its method must not rewrite the session name or method preset saved with previous attempts.
- **Evidence-based breakdowns.** Show recognition, execution, turns, TPS, and regrips when the recording supports them; do not infer a measured zero from missing telemetry. Timing and basic history must still work without a smart cube.
- **Explainable averages.** Maintain Last/Best and rolling Ao5, Ao12, and Ao100 per session. Show the window members and what was trimmed. Distinguish DNF/DNS from completed attempts with an unavailable time.
- **Backward compatibility and ownership.** Keep old solves and raw recordings intact, support deletion at solve and session level, and export the selected session in a versioned format.

**Out of scope:** accounts or sync, ruleset selection and manual penalties, case recognition, replay, a new scramble generator, and claiming hardware support beyond the compatibility matrix. The app recognizes stage boundaries in a recorded solve; it does not teach or generate a solution for each method.

**Terminology:** a *session* is a named history scope, a *method* is its ordered set of stage milestones, and an *attempt* is a saved solve record even if the result is DNF. An average's *anchor* is the newest attempt in its consecutive window. A *recording* is raw evidence; an *analysis* is a derived interpretation of that evidence.

### Why use separate sessions?

Sessions separate practice goals, not just solving methods. Useful examples are:

1. **Try a new solving method without mixing its results into established statistics.** Keep the existing CFOP history and create a separate session for Layer by Layer or another supported method. Each session has its own Last/Best and rolling-average histories.
2. **Practice algorithms that are still being learned.** Use familiar, memorized algorithms in the main session and allow newly learned algorithms in a training session. Both sessions can use the same method; their separation keeps learning-related pauses from obscuring regular performance.
3. **Let someone else try the cube.** Create a guest session so another person's attempts do not change the owner's practice statistics. No additional account or online setup is required.

Changing a method inside an existing session is also allowed, but does not create a fresh time history. Its rolling times can include attempts with different methods; the detailed breakdown filters to comparable method snapshots. Create another session when the time statistics themselves should remain separate.

## 2. User Flows, UX, and UI Changes

### Start or switch a practice session

Open **Session Settings** from the header, select an existing session or create a new one, and choose its method. For example, keep a SpeedSolving session on CFOP and a separate session on Layer by Layer. The session switch updates both Practice statistics and Analyze history. After a method change, old solves still show their original method in Info.

### Complete and review a solve

Follow the scramble and start an attempt. At completion, **Solve Complete** shows the result and analysis tabs while the next scramble is prepared. The user can review the result, dismiss the card without deleting the solve, or delete the result after confirmation. The next attempt does not require closing the review first.

During a timed solve, **Abort** offers **Cancel**, **Discard**, and **Save as DNF**. Cancel leaves the timer and recording running. Discard creates no history entry. Save as DNF retains the attempt, timer reading, and available evidence. If the cube finishes while the prompt is open, the completed result wins and the prompt closes. Cancelling readiness or inspection before timing starts does not create a result.

If Bluetooth drops during a timed solve on a native platform, the clock keeps running and Abort stays available. Crubik retries the same cube for up to two minutes. The attempt resumes only if the cube reports the same unsolved state it had before the drop. It can still contribute a verified time, but the incomplete move sequence does not contribute turns, TPS, or step data. If the cube reports a solved state, the solve has finished but its time is unverified. A different unsolved state, an expired reconnect window, a Web link loss, or an explicit disconnect preserves the partial recording as **Result unavailable**, with the cause in **Info → Issues**. These unavailable results do not count in Ao and are not DNFs. A drop before timing cancels inspection without saving a result.

### Inspect or export session history

Open **Analyze**, choose **Single** or an Ao tab, and expand an entry. In an Ao entry, use **Solves** to see included and trimmed attempts. Selecting a member opens its Single row; switching back restores the expanded Ao entry. In **Single** and **Ao → Solves**, a bright telemetry icon means the attempt has a verified finishing time and a usable full step analysis; a crossed-out icon means it is not eligible for step averages. Window-specific filters are independent: **Info → Step data from** counts actual contributors. The Single stopwatch shows eligibility for Ao windows, including confirmed failures that display **DNF** or **DNS**. An unknown outcome displays **Result unavailable**. A completed attempt without verified timing also displays **Result unavailable**, unless the evidence establishes an upper bound, in which case it displays a rounded-up **≤ time**. See **Info → Issues** for the known causes, regardless of whether the attempt counts in Ao windows. **Export Session** saves only the selected session. On Android it opens the system file picker; other platforms copy JSON to the clipboard.

In **Ao → Solves**, a cyan branch icon marks an attempt with a different preset or step order from the last attempt in the window. Its time can still contribute if it is not trimmed. **Best out** and **Worst out** remain separate markers to the left of the fixed telemetry and time columns.

History numbers reserve space for the largest number in the list and keep a consistent gap before the date. An Ao result of DNF still shows metrics from the verified finishes left after the same time-based trim. The panel names the size of that sample without presenting those metrics as a valid Ao finishing time.

**Overview** and **Steps** preserve confirmed steps for aborted attempts and recordings with missing moves. For a DNF, **Steps** shows `DNF` in Time and Total for a step with recorded moves that was interrupted, and dashes for later steps. Stopping between steps does not mark the next step as DNF. **Solution → Recorded moves** shows captured moves and warns about broken sequences. If the recording is unavailable, **Solution** can still show moves from cached steps. **Info → Issues** explains recording or timing problems even for a verified time; a device-clock reset can invalidate one timing interval without losing the step breakdown. **Info → Averages** explains why a DNF enters Ao windows but does not contribute to step averages.

Analyze retains a session selector on desktop as well as mobile, without adding a duplicate session-name heading. A solve review kept open under another active session shows a compact label for its saved session. Session Settings scrolls as a whole when the keyboard limits height; the custom stage list retains bounded scrolling and drag handles. The background practice layout does not shrink underneath a dialog's keyboard.

### UI surfaces

| Surface | What changes | Why |
|---|---|---|
| **Session Settings** | The header shows the active session name as entered, next to a Bluetooth status icon. Users can create, select, rename, and delete sessions, and change the method. Presets are CFOP, CFOP 2-look OLL, CFOP 4-look LL, Layer by Layer, and Custom. Custom offers selectable stages and drag handles to reorder them. Settings remain accessible during post-solve review, but not during an active attempt. The last remaining session cannot be deleted. | Separate practice histories without adding a separate setup step to every solve. |
| **Practice** | Portrait keeps Scramble, Live Cube or Solve Complete, and the Last/Best summary in three cards. Wide layouts place scramble and session statistics on the left and live cube or review on the right; short wide layouts compact the scramble and put demo controls beside the cube. Copy and New sit on the same row as scramble progress. A completed solve does not block preparation of the next scramble. | Make review available without interrupting consecutive attempts or duplicating history on screen. |
| **Solve Complete / Single history** | Both reuse the same Overview, Steps, Solution, Stats, TPS, and Info tabs. Practice has Dismiss and a confirmed delete action. In Analyze, one Single row at a time expands inline; the row already shows the solve number, date/time, result, turns, and TPS, so the expanded panel does not repeat the header. Info includes the saved session/method, input, protocol family when available, date, and copyable scramble. | Keep information and calculations consistent between live review and history. |
| **Ao5 / Ao12 / Ao100 history** | Each kind has its own list and retains the expanded result, inner tab, and scroll position while the user moves through Analyze. The average has Overview, Steps, Stats, TPS, Solves, and Info tabs. Solves distinguishes included attempts from those trimmed at either end; selecting one opens and focuses its Single row. Returning to the Ao tab restores the expanded result. Leaving Analyze for Practice resets that view state. | Make an average auditable rather than a number without context. |
| **Charts and summary** | Overview stacks recognition below execution. Overview and TPS use shared bar geometry, scales, gridlines, and tap details for Single and Ao views. Narrow, translucent bars in Single provide a recent-session comparison. The Last/Best grid shows Single, Ao5, Ao12, and Ao100 only in Practice. | Compare the same stages at a glance and inspect exact values when needed. |

The [Android screenshots in PR #65](https://github.com/Hyponauts/Crubik/pull/65) show the feature in use.

### Solving methods and stage terminology

The following sequences use the app's display labels. A “look” refers to a last-layer recognition/algorithm step, not the number of rows in a solve breakdown.

| Preset label | Recorded stage sequence | Interpretation |
|---|---|---|
| CFOP | Cross → F2L pairs 1–4 → OLL → PLL | Matches the standard Cross, First Two Layers, Orientation, Permutation structure. |
| CFOP 2-look OLL | Cross → F2L pairs 1–4 → EOLL → OCLL → PLL | Two-look OLL followed by full PLL: **three** looks for the complete last layer. |
| CFOP 4-look LL | Cross → F2L pairs 1–4 → EOLL → OCLL → CPLL → EPLL | Two-look OLL followed by two-look PLL: four looks for the last layer. |
| Layer by Layer | Cross → FL → SL → EOLL → OCLL → CPLL → EPLL | A valid beginner-style ordering, not a universal sequence for every Layer-by-Layer tutorial. Beginners' methods can order the last-layer tasks differently. |
| Custom | User-selected ordered milestones | Names describe checked states, not recognition of a particular algorithm or case. |

CubeSkills teaches [4-look last layer](https://www.cubeskills.com/tutorials/4-look-last-layer) as two-look OLL followed by two-look PLL. [J Perm's last-layer tutorial](https://www.jperm.net/3x3/cfop/ll) describes their constituent edge/corner tasks. Those conventions explain the distinction between a two-look **substep** and a three- or four-look **last layer**.

| Full label | Short label | Meaning in Crubik |
|---|---|---|
| Cross | CROSS | Four first-layer edges solved and aligned with side centers. |
| F2L pair 1 / 2 / 3 / 4 | F2L 1 / 2 / 3 / 4 | Cross plus at least that many solved corner–edge pairs; insertion order, not fixed slot identity. |
| First Layer (FL) | FL | Cross and first-layer corners solved. FL is understandable app shorthand, not a universally required abbreviation. |
| Second Layer (SL) | SL | First layer and middle-layer edges solved; a cumulative milestone equivalent to completed F2L. |
| Last-layer edges oriented (EOLL) | EOLL | First two layers solved and last-layer edges oriented. EOLL is understandable; resources also use EO or “2-look OLL: edges.” |
| Last-layer corners oriented (OCLL) | OCLL | First two layers solved and last-layer corners oriented. The predicate does not check corner permutation, or require last-layer edges to remain oriented in an arbitrary Custom sequence. |
| Orientation of the Last Layer (OLL) | OLL | First two layers solved and the entire last-layer face oriented. |
| Last-layer corners permuted (CPLL) | CPLL | OLL complete and corners in exact solved positions. A meaningful 2-look PLL substep; CP is another abbreviation. |
| Last-layer edges permuted (EPLL) | EPLL | First two layers and oriented last-layer edges solved, with those edges in exact solved positions. A meaningful edge-only PLL substep; EP is another abbreviation. |
| Permutation of the Last Layer (PLL) | PLL | Fully solved cube, including final face alignment. No separate final alignment row is recorded. |

**OCLL is not COLL.** In [J Perm's COLL material](https://www.jperm.net/algs/coll), COLL solves corner orientation and permutation together after edge orientation, leaving an edge-only PLL. CubeSkills uses OCLL for corner-orientation cases in its [2-look last-layer reference](https://www.cubeskills.com/uploads/pdf/tutorials/2-look-last-layer.pdf). Crubik's OCLL row measures corner orientation only; a future genuine COLL stage would need a different predicate.

The display-name changes retain serialized stage IDs (for example, `last_layer_corners_oriented`) and preset IDs (`two_look_cfop` and `four_look_cfop`). Stored history needs no migration or reanalysis. Changing predicate semantics is a different operation: it requires regression tests and an analyzer-version decision.

## 3. Architecture and Data Schema

### Components and data flow

| Layer | Owner and responsibility |
|---|---|
| Presentation | [Practice layout](../lib/features/practice/presentation/practice_layout.dart), [session settings](../lib/features/practice/presentation/widgets/session_settings.dart), [Analyze](../lib/features/practice/presentation/sessions_view.dart), and [analysis panels](../lib/features/practice/presentation/widgets/solve_analysis_panel.dart) handle layout, navigation, review state, and export feedback. Analysis tabs, chart primitives, and the Stats grid are shared across views. |
| Application | [PracticeController](../lib/features/practice/application/practice_controller.dart) owns the active attempt, selected session, review state, and on-demand analysis. [SolveHistory](../lib/features/practice/application/solve_history.dart) owns ordered summaries, rolling results, and the serialized persistence/export queue. [SolveAnalyzer](../lib/features/practice/application/solve_analyzer.dart) and [SolveStatistics](../lib/features/practice/application/solve_statistics.dart) turn recorded evidence into metrics. |
| Domain and storage | [Solve methods and predicates](../lib/features/practice/domain/solve_method.dart), [counted turns](../lib/features/practice/domain/countable_solve.dart), and [window rules](../lib/features/practice/domain/solve_average.dart) do not depend on Flutter widgets or SQLite. [Drift repositories](../lib/core/data/crubik_database.dart) implement the feature's storage contracts. The BLE adapter emits normalized events; it does not own analysis or history. |

```mermaid
flowchart LR
    Input["Manual/demo input or normalized cube events"] --> Practice["PracticeController"]
    Practice --> Record["SolveRecord + optional SolveRecording"]
    Record --> History["SolveHistory: new Ao windows and persistence queue"]
    History --> Store["Drift: summaries, recordings, averages"]
    Record --> Analyzer["SolveAnalyzer when recording is available"]
    Analyzer --> Cache["Versioned solve analysis"]
    Store --> Review["Practice review / Analyze"]
    Cache --> Review
    History --> Export["Selected-session JSON export"]
```

At attempt start the controller captures the displayed session ID, name, and method; completion saves that context into the solve. If settings finish loading during the attempt, restoring their selection waits until the attempt ends rather than silently changing its attribution. The history layer calculates up to three new average results for complete windows. The summary, optional recording, and new averages commit together; the derived analysis is saved separately and is safe to rebuild if that write fails. When details are opened, the controller checks its memory cache and then stored analysis. If the analysis is missing or outdated and there is a recording, it rebuilds it. An outdated result is visibly marked while rebuilding or if its evidence is unavailable. Concurrent requests for the same solve share one in-flight analysis request. Open comparison charts refresh on history revisions and discard superseded asynchronous results.

The data has three distinct lifetimes: a solve summary and recording are retained evidence; stage analysis is a versioned, rebuildable cache; and an Ao row is a persisted result anchored to an attempt. Last/Best values, window membership, and Ao stage details are derived rather than stored in additional tables. This avoids duplicating the same telemetry and stage arrays across many overlapping averages.

### Local storage and migration

The local database remains Drift/SQLite (SQLite Wasm with IndexedDB on web). In the list below, fields are required unless marked nullable. Drift maps date/time to SQLite integers in Unix seconds and booleans to 0 or 1. Duration fields include explicit units.

| Table | Columns and keys in v13 | Change from v4 |
|---|---|---|
| `solve_entries` | `id TEXT` PK; `scramble TEXT`; `elapsed_ms INTEGER`; nullable `elapsed_upper_bound_us INTEGER`; `move_count INTEGER`; `move_count_reliable INTEGER` default 1; `timing_reliable INTEGER` default 1; `timing_issue_mask INTEGER` default 0; `created_at INTEGER`; `created_at_microseconds INTEGER` default 0; `input_source TEXT`; nullable `inspection_elapsed_ms INTEGER` and `start_trigger TEXT`; `session_id TEXT`; `session_name TEXT`; `method_json TEXT`; `outcome TEXT`. | v5 adds the session/method fields, v6 adds the outcome, and v8 preserves exact timestamps for stable ordering. v9 recognizes the `unknown` outcome. v10 adds timing issue flags without guessing causes for old rows. v11 adds an optional bound separate from elapsed time. v13 marks incomplete move counts independently of timing, using available evidence. `elapsed_ms` remains non-null in storage; readers must respect the reliability/outcome fields. Newly recorded turn counts use face turns. |
| `app_settings` | `key TEXT` PK; `value TEXT`. | No column changes. New `practice_sessions_v1` value stores `selected_id` and `sessions[]`, each with `id`, `name`, and `method`. Remembered cube and scramble-pool keys are unchanged. Session IDs are application-level references, not foreign keys into a sessions table. |
| `solve_recordings` | `solve_id TEXT` PK and FK to `solve_entries.id`, cascade delete; `payload BLOB`. | No column or compression changes. The payload remains versioned gzip JSON; the event schema recognizes the additional `recovery_timeout` gap reason. |
| `solve_analyses` | `solve_id TEXT` PK and cascading FK; `analyzer_version INTEGER`; `is_complete INTEGER` default 0; `payload TEXT`. | Added in v5. v12 backfills completion from cached JSON so history can show eligibility without loading the payload. Still a rebuildable cache with at most one row per solve. |
| `solve_averages` | `kind TEXT`; `end_solve_id TEXT` cascading FK; `session_id TEXT`; `created_at INTEGER`; `status TEXT`; nullable `elapsed_ms INTEGER`. Composite PK `(kind, end_solve_id)`. | Added in v6. v7 adds `solve_averages_end_solve_id` so SQLite can find dependent rows by the FK without scanning unrelated average histories during each cascade. |

`method_json` stores `preset` and an ordered `stages` array. Custom stage order is restored from the snapshot; built-in presets use their definitions in code. Editing a session does not rewrite previous solves, but a future change to a built-in preset definition would need an explicit compatibility decision. Legacy stage ID `solved` is accepted as PLL. Analysis JSON contains `analyzer_version`, `method`, `protocol_family`, `created_at` (analysis timestamp), `complete`, `failure_reason`, and `stages`. Each stage contains `stage`, `recognition_us`, `execution_us`, `total_us` (cumulative host time, not step duration), `moves`, `regrips`, and `skipped`.

The raw-recording payload keeps its format version, protocol family, timestamp/orientation availability, reduction identifier, and ordered move/state/orientation/gap events. It does not duplicate move intervals or store device MAC addresses or packets. Info's cube label is the protocol family when available, not the name of the user's exact physical cube.

**Migration and transaction boundaries:**

- v4 solves get default session ID `speedsolving`, display name `SpeedSolving`, CFOP, and outcome `completed`; existing timing flags and evidence are not rewritten. Derived averages are backfilled from summaries during initialization. No missing recording is synthesized. Normal startup reads and checks the saved average anchors rather than recomputing all values.
- A history write failure stays in the ordered queue for retry. Deletion of one solve replaces affected average rows in the same transaction as the delete; recording and analysis rows cascade. Deleting a session removes its solves and averages and saves the new session selection in one transaction, without recomputing other sessions.
- The transactional session-deletion contract accepts the replacement session list and selected ID as data, not a settings-write callback. Drift performs both mutations on its own connection; in-memory adapters use the separate settings store through the same ordered history queue.
- v8 backfills exact-timestamp storage from the precision actually retained in older rows and clears only the derived average cache for a one-time rebuild. Both in-memory and persisted history sort by descending creation time and then descending ID. Equal legacy timestamps remain deterministic, although lost subsecond precision cannot be reconstructed. An insertion with an older or tied timestamp updates only affected windows; average display order follows the anchor solve.
- Detailed telemetry is not loaded on startup. The app does load solve summaries and average rows into memory. Keeping individual recordings lazy reduces startup work, but does **not** make all history operations independent of session size.
- Changes made during startup invalidate cached average values even when their anchor IDs still match. A rebuilt average cache is written through the retryable history queue; a temporary failure does not reject initialization permanently or poison subsequent saves and exports.

Settings and summaries preserve different contexts: `practice_sessions_v1` describes what the user will practice next, while the session name and method on a solve describe that attempt. A method edit changes neither previous Ao times nor old solve summaries. The v9 migration clears only cached Ao rows so they rebuild from eligible attempts; it does not rewrite recorded evidence or legacy outcomes. Analyzer changes can refresh cached metrics when the recording exists. Raw-recording format version, SQLite schema version, analyzer version, and JSON export version are independent contracts.

Session creation is unavailable until settings and history have loaded and during an active attempt; the name dialog rechecks this after closing. If the saved selection points to a missing ID, the existing session list is retained and its first entry is selected. Sessions missing from settings are recovered from their newest solve's name and method snapshot. Empty sessions without a historical snapshot cannot be reconstructed from damaged settings. Unknown kinds or statuses in the derived average cache are skipped, allowing startup validation to rebuild the cache without blocking access to solves.

New average rows serialize `kind` as `ao5`, `ao12`, or `ao100` and `status` as `completed` or `dnf`. Last refers to the newest eligible result, including DNF/DNS, whereas Best considers verified times. Single history retains attempts excluded from Ao.

## 4. Implementation Details and Analysis Logic

### From telemetry to stage metrics

1. **Keep the evidence intact.** The recording retains raw events. After stage boundaries have been identified, `CountableSolve` folds adjacent, identical quarter turns within each stage into one half turn (including `R' R'` → `R2`). It does not cancel inverse moves or fold across stage boundaries. Each counted move retains the raw indices it represents, so timing still uses the original timestamps.
2. **Replay and segment.** Apply the saved scramble to a solved cube, replay every raw move, and evaluate the method's state predicates in order. The state between two identical quarter turns can complete a milestone and must not be skipped. When no Cross face is fixed, compare U/D Cross segmentations; prefer more non-skipped stages, then a shorter first stage. The four F2L stages are cumulative pair-count milestones, not four fixed slot positions. A stage already satisfied or completed at the same move as its predecessor can be marked skipped. A later move breaking an earlier milestone does not move its boundary. The final configured stage must also reach a fully solved cube; no synthetic “Solved” row is displayed. Analyzer v9 retains partial evidence before a broken move sequence and keeps segments across a clock-only reset. Complete v7 and v8 analyses remain valid; older incomplete cache rows can be rebuilt lazily.
3. **Measure the stage.** Recognition is the interval before its first move, not an independent observation of a user's thought process. Execution sums the raw intervals within the stage; cumulative time uses the last raw move's host offset. Step time is recognition plus execution when both exist. Stage TPS divides counted turns by that full step time. Whole-solve TPS uses reliable elapsed solve time, not the sum of per-stage TPS. A complete analysis supplies the sum of stage turn counts for new summaries. A current, complete analysis can correct the displayed turn count of an older solve without rewriting its saved summary.
4. **Distinguish unavailable values.** A telemetry gap, invalid scramble, missing recorded moves, or replay that does not reach the configured solved endpoint can make analysis unavailable while preserving the solve summary. Regrips are inferred orientation-change episodes, not a count of sensor samples or direct hand tracking. The detector crosses a 30° threshold and waits for two settling samples at or below 2° between samples before starting a new episode. Without sufficient orientation data the count is unavailable, not zero.

| Metric | Definition and interpretation |
|---|---|
| Recognition | Before the first counted move of a stage: from solve start for the first stage, or from the previous raw move for a later stage. This is a pause estimate; lookahead during a preceding algorithm is not observable from this value. |
| Execution | Sum of intervals after the stage's first raw move through its final raw move, including both quarter turns represented by a counted half turn. It is not the sum of isolated turning bursts with every pause removed. |
| Step / Total | Step = recognition + execution. Total = the stage's final host offset from solve start. They are not interchangeable; cube-clock intervals and host offsets may differ. Unknown input intervals propagate as unavailable. |
| Turns / TPS | Counted face turns, with half turns counting once. Stage TPS = stage turns / full step seconds; overall TPS = whole-solve turns / reliable elapsed seconds. These are derived metrics, not raw BLE event counts. |
| Skipped | A configured milestone already achieved initially or together with an earlier milestone. It does not prove that the user deliberately skipped a specific algorithm. Skipped stages are omitted from per-stage means rather than inserted as zero-duration observations. |
| Regrips | Orientation-change episodes assigned to stages by host time. Cubes without usable orientation return no measured regrip value; a physical grip change without a detectable cube rotation is not measured. |

Custom stages are ordered cumulative state checks, not freely composable algorithm definitions. Most last-layer checks require solved F2L; CPLL additionally requires OLL. Checks use exact center-relative solved positions rather than equivalence under an unperformed final U-face alignment (AUF). Consequently, alignment turns can be assigned to CPLL or the final stage. The final-stage solved requirement also means a Custom method ending at Cross measures the rest of the full solve under its final Cross row; it is not a Cross-only drill.

### Smart-cube recovery and state reset

For GAN Gen3/Gen4, a state report ahead of the received move history can wait for recovery. If the pending recovery expires after two minutes, the adapter emits a recovery-timeout gap and releases the pending state. An active solve receiving that timeout is saved with unknown outcome and unverified timing, not DNF. Historical DNF records are not silently reclassified. This is not a time limit for normal attempts. Recovery continues if a newer buffered suffix still has missing moves, even after the snapshot is reached. Live counters retain all 16 bits; low-byte history counters are resolved only within an unambiguous bounded interval. A larger gap triggers explicit state resynchronization rather than guessing which turns belong to it. Timeout fallback dispatches both events and follow-up commands through the notification path's serialized write/error handling.

Separately, supported GAN adapters expose a state-reset capability outside an active attempt. It requires confirmation that the physical cube is solved. Success requires a fresh solved-state report requested after the reset write, not merely a successful write or an older solved notification arriving while it is queued. Confirmation is armed immediately before the fresh request is dispatched, so a fast reply can arrive before that write completes. The device matrix distinguishes packet coverage from physical validation.

MoYu reset is not exposed without protocol evidence: the [MoYu32 reference](https://github.com/cs0x7f/cstimer/blob/22a6aedde88fd59255ab6a8ae8c06180e7a55d64/src/js/hardware/moyu32cube.js) specifies reading state but not writing a solved state. MoYu AI 2023's shared GAN-family transport is not proof of reset support. Resetting only Crubik's local display would not correct a cube reporting the wrong internal state.

### Rolling averages and comparison bars

| Result | Attempts in window | Fastest and slowest discarded | DNF/DNS tolerated |
|---|---:|---:|---:|
| Ao5 | 5 | 1 each | 1 |
| Ao12 | 12 | 1 each | 1 |
| Ao100 | 100 | 5 each | 5 |

Each eligible attempt can anchor one result per complete window in **the same session**. Skip unknown outcomes and completed attempts without verified timing before selecting the newest eligible attempts. Rank verified times in centiseconds, treat DNF and DNS as worst regardless of timing evidence, then trim both ends. If DNF/DNS exceeds the worst-end trim, the result is DNF. A valid result is the arithmetic mean of retained centisecond times, rounded to the nearest centisecond.

The stored row does not contain member IDs, trimmed-member flags, or a per-stage aggregate. Opening it reconstructs the window at its anchor. Deleting a solve drops its anchored averages, if any, and refreshes nearby newer windows that could include it; an oldest window may disappear if it is no longer full. The current implementation batches the union of affected anchor IDs across kinds, so it can also refresh an unchanged smaller window at a touched anchor. The rewrite is bounded by the largest supported window, though finding those anchors and updating in-memory collections still involves scans.

**Overall result vs. stage breakdown:** the elapsed average uses the whole session window regardless of method changes. After trimming, the stage breakdown only uses retained solves whose preset and ordered stages match the anchor's method and whose analysis is complete and current. For example, if 20 of the last 100 solves use the anchor's CFOP method, those 20 are the candidates for CFOP stage statistics *before* excluding any of them trimmed by time or missing evidence. Whole-solve turns and TPS can use retained solves from other methods. Each metric uses its own available sample count; average TPS is the mean of individual TPS values, not total turns divided by total time.

| Detail value | Population after the window's time-based trim |
|---|---|
| Inspection | Retained solves with an inspection duration, regardless of method. |
| Whole-solve turns / TPS | Retained solves regardless of method; use available turn counts and reliable TPS. Manual timing without any observed moves is unavailable, not a zero sample, but remains in the time-based window. A current analysis can supply the corrected turn count for an older solve. |
| Recognition / execution / skipped-stage count | Retained solves with the anchor's method and a complete, current analysis. |
| Whole-solve regrips | The same-method, complete analyses for which every stage has a regrip count. Missing orientation does not enter the denominator. |
| Per-stage values | Same-method, complete analyses where the stage was not skipped. Recognition, execution, step time, TPS, and regrips each omit missing values separately. |

The trim is chosen by **whole-solve time once**, not by independently removing the best and worst recognition, TPS, or individual-stage results. Thus “Ao stage detail” means a mean over the retained, comparable attempts; it is not a separate rolling Ao for that metric. The eligible-solve count is not necessarily the sample count of every field.

For example, an Ao5 window with 20, 21, 22, 23, and 40 seconds retains 21, 22, and 23, producing 22.00 seconds. If only the 21- and 23-second attempts match the anchor's method, their stage data supplies the breakdown while the 22-second attempt still contributes to the overall result. The same time-based inclusion rule applies to every stage; it does not trim each stage again.

**Translucent comparison bars:** take up to the session's latest 100 Ao-eligible attempts when the solve is viewed, trim 5% from each end by result, rounded to whole attempts (five per end for 100), then apply the method, analysis, and metric filters. These bars show the session's current form, so they can change even for an old solve. The viewed solve may contribute if it is in the window, survives trimming, and provides the metric. Unlike an Ao history entry, this comparison is neither anchored to the viewed solve nor saved as an Ao100 result. Both views share the same stage aggregation code.

### Session export

Export JSON advances from v5 to v6. The header carries `format`, `version`, and `exported_at`; the payload contains `averages` and `solves`. Each solve includes the saved session/method and outcome, optional `timing_issues` codes, and nested `recording` and `analysis` when present. Recording JSON is decompressed and includes derived intervals and their timing sources. Unreliable or non-completed solve time exports as `elapsed_ms: null`, not a fabricated time. `recorded_elapsed_ms` preserves the timer reading up to completion, interruption, or abort. A proved bound exports separately as `elapsed_upper_bound_us`; it never contributes to rolling averages, Last/Best, or overall TPS. An unreadable recording fails the export rather than silently omitting its evidence.

On Android the app captures the selected **session ID** before opening the system destination picker. After selection, `SolveHistory` captures that session's data for the export, flushes earlier writes, and holds later mutations only behind its snapshot reads. `SolveExportRepository` lets Drift read recordings and analysis in batches of 200 IDs within one transaction. The snapshot retains compressed recording payloads and analysis JSON; decoding and writing run outside the persistence queue, yielding between solves. This avoids 2N detail queries and allows new saves while the export is being encoded, but the compressed snapshot still uses memory proportional to the selected session's evidence.

Dart writes one solve at a time to a temporary JSON file in the cache directory explicitly supplied by Android. This avoids the `code_cache` vs. `cache` mismatch and avoids sending the JSON through Flutter's platform channel. Native code copies the completed file to the selected document URI on a background thread. Cancellation avoids preparing JSON; temporary files are cleaned up and an incomplete destination is removed on a best-effort basis. If the export Activity is destroyed, pending callbacks fail with an interruption error so the user can retry; export is not resumed across Activity replacement. Late picker results and abandoned writes also attempt destination cleanup. Other platforms currently copy the JSON to the clipboard.

### Current limitations

- **Export latency:** a real Android session with 77 solves exported successfully after the cache fix, but export was still slow and has not been profiled by phase. Successful file creation is not evidence of acceptable throughput.
- **Legacy timestamp precision:** v8 makes ordering stable with exact timestamps and an ID tie-breaker. Subsecond precision already lost in older rows cannot be recovered.
- **Pending deletion and export cleanup:** a deleted session is hidden immediately while its atomic database write is queued. If storage remains unavailable and the app exits before a retry succeeds, it can reappear on restart. Android export removes an incomplete destination on a best-effort basis; a provider that refuses deletion or a terminated process can leave a partial document.
- **Analysis scope:** only the two opposite U/D Cross orientations are candidates. Recognition and regrip counts are telemetry-derived estimates. Custom describes full-solve segmentation, not an arbitrary partial-solve training target.
- **Outcome controls:** the user can save a timed abort as DNF, but there are no general controls to assign penalties, record DNS, or edit outcomes after an attempt. A recovery timeout records an interrupted attempt, not an automatic DNF.

### Possible future development: stage-range training sessions

This is a future extension, **not functionality implemented by this PR**. A session could define an initial and a final cube-state milestone in addition to its method. For example, **completed F2L → completed OLL** would start with the first two layers already solved and finish when last-layer orientation is complete, without requiring PLL.

The session would generate scrambles that produce an appropriate starting state, time only the selected range, and show statistics for the stages within that range. With CFOP 4-look LL, this example would measure EOLL and OCLL; with ordinary CFOP it would measure OLL. F2L is the starting condition, not an extra timed stage in this example. Available start/end milestones and valid ranges would depend on the selected method rather than presenting unrelated phases.

Such a feature needs an explicit range contract, a corresponding constrained-state scramble generator, and completion checks that accept the selected endpoint. The range would also need to be saved with each attempt and considered when grouping averages and comparisons, so full solves and partial drills are not silently mixed. The existing Custom method only changes full-solve segmentation: its last configured stage still requires a fully solved cube. Selecting fewer Custom rows does not currently create this drill.

## 5. Automated Testing

| Area | What the tests cover |
|---|---|
| **Storage and migration** | [Database tests](../test/core/data/crubik_database_test.dart) exercise upgrades from historical schema versions, existing recording retention, session settings round-trips and stale selections, invalid average-cache entries, atomic recording and average writes, batched export snapshots surviving later deletion, and deletion that cascades only within the selected session. |
| **Stage analysis** | [Analyzer tests](../test/features/practice/solve_analyzer_test.dart) and [counted-turn tests](../test/features/practice/countable_solve_test.dart) exercise stage boundaries, missing telemetry, orientation-based regrips, and half-turn normalization while preserving the mapping to raw moves. |
| **Statistics and history** | [Average tests](../test/features/practice/solve_average_test.dart), [statistics tests](../test/features/practice/solve_statistics_test.dart), and [history tests](../test/features/practice/solve_history_test.dart) cover trimming, DNF/DNS, unreliable timing, missing-value aggregation, recalculation after deletion, and isolation of export snapshots from later writes. |
| **UI and session workflow** | [Session and Analyze widget tests](../test/features/practice/session_analysis_ui_test.dart) cover session setup, Custom reordering, inline expansion, confirmation on delete, and navigation from an Ao window to Single history. [Scramble widget tests](../test/features/practice/scramble_panel_test.dart) cover copy, layout, and token alignment across screen sizes and text scales. |
| **Android export** | [Export tests](../test/features/practice/solve_controls_test.dart) use SQLite and real JSON generation to export 77 recorded solves from the selected session, even if the selection changes while the picker is open. They also cover cancellation, an interruption error followed by retry, and cleanup on failure. The system picker and native destination write are mocked, so these tests do not verify Activity recreation or measure provider latency. |
| **Smart-cube behavior** | [GAN protocol tests](../test/features/cube/gan_cube_protocol_test.dart), [adapter tests](../test/features/cube/gan_cube_adapter_test.dart), and [connection tests](../test/features/cube/cube_connection_controller_test.dart) test reset commands, state confirmation, and move-history recovery. These tests do not establish new physical-device compatibility. |
| **Timing evidence** | [Practice controller tests](../test/features/practice/practice_controller_test.dart) cover a state-confirmed finish after a scheduled start, rejection after a known telemetry gap, and the difference between a delayed first move and an automatic start. [Widget tests](../test/features/practice/session_analysis_ui_test.dart) check rounding up on a compact screen and the exclusion indicator. Database tests check that the bound survives reload and export separately from verified time. |
| **Partial breakdowns and eligibility** | Analyzer tests cover DNF before or during a step, a broken move sequence, and a cube-clock reset with intact moves. Widget tests cover DNF cells, raw moves, Issues for verified results, fixed alignment, and distinct trim and method markers. Migration tests cover compatible complete analyses and invalid cache payloads. |

Regression tests also cover precise and tied history ordering, cache rebuilding through v8 migration, buffered GAN turns retained after fallback (including serial wrap), reset confirmation races and blocked attempt startup, partially available chart components, keyboard insets in landscape settings, and the desktop session switcher. The scope of physical validation is documented separately in the [device compatibility matrix](cube-device-compatibility.md).

A future genuine COLL predicate, AUF-independent milestone, or Cross-only training mode would need separate state-boundary tests rather than reusing a renamed existing stage.
