# Crubik glossary

Shared terms used in the [architecture overview](architecture.md) and [cube device compatibility](cube-device-compatibility.md). Compatibility test levels and release requirements are defined in the compatibility document.

## Rubik's Cube Domain

These terms describe the puzzle, solving methods, and practice statistics used in Crubik. The [feature design](practice-sessions-solve-breakdowns-and-rolling-average-history.md#solving-methods-and-stage-terminology) specifies the exact state predicates behind the stage names; a label alone does not imply recognition of a particular algorithm or case.

### Puzzle, notation, and scrambling

| Term | Meaning |
| --- | --- |
| 3×3 / 3×3×3 | The three-layer Rubik's Cube puzzle currently modeled by Crubik. |
| Face | One of the cube's six outer sides, made up of nine visible facelets. |
| Layer | A slice of pieces through the cube. A face turn rotates the outer layer behind that face; the middle layer lies between two opposite outer layers. |
| Piece / cubie | Two names for the same physical part of the puzzle: a center, an edge, or a corner. A 3×3 has six centers, twelve edges, and eight corners. |
| Facelet | One visible colored square on a piece. A center has one facelet, an edge has two, and a corner has three. A facelet is not a piece. |
| Cube state | The arrangement and orientation of the puzzle's pieces, distinct from how the whole cube is held. |
| Solved state | The cube state where every piece agrees with the center-defined color scheme. |
| Cubie coordinates | A representation using corner/edge permutations and orientations instead of all 54 facelets. Crubik validates these coordinates when converting generated or reported states. |
| Piece orientation | The twist of a corner or the flip of an edge, distinct from the whole cube's orientation in space. |
| Permutation | The assignment of pieces to positions, separate from their twists or flips. |
| Reachable state | A state obtainable from a solved cube using legal face turns. Corner twists must sum to 0 modulo 3, edge flips to 0 modulo 2, and corner and edge permutations must have equal parity. These constraints rule out states such as a single flipped edge. |
| Parity | Whether a permutation takes an even or odd number of swaps. In a reachable 3×3 state, the corner and edge permutations must both be even or both be odd. |
| Move notation | `U`, `R`, `F`, `D`, `L`, and `B` name the up, right, front, down, left, and back face turns, clockwise when looking directly at that face. A prime reverses the turn (`R'`); `2` means a half turn (`R2`). |
| Quarter turn | A 90° turn of a face. |
| Half turn | A 180° turn of a face. Devices may report it as two consecutive quarter turns. |
| Algorithm | An ordered sequence of moves. |
| Solution | A move sequence that takes a given cube state to solved. It need not be the shortest possible sequence. |
| Scramble | A move sequence that takes a solved cube to the state from which an attempt begins. |
| Target state | The intended state after applying the scramble, not the solved state reached at the end of the attempt. |
| Random-state scramble | Choose a reachable target state first, solve it, then reverse and invert that solution to obtain a scramble. This differs from simply choosing a fixed number of random moves. |
| World Cube Association (WCA) | The organization that governs official speedcubing competitions. |
| TNoodle | The WCA's scrambling software. |
| WCA-style scramble | A Crubik practice scramble generated locally using TNoodle's 3×3 random-state approach and distance filter. It is not official competition material, and the approach does not require a 20-move minimum. |
| Face-turn metric (FTM) / half-turn metric (HTM) | Two names for counting each face turn as one move, whether it is a quarter turn or a half turn. |
| Turns | Crubik's displayed face-turn count for a solve or stage. |
| Countable solve | A move sequence prepared for counting. `CountableSolve` pairs adjacent identical quarter turns (`R R` or `R' R'` → `R2`) without changing raw evidence. Analysis folds within a stage, not across stage boundaries; it does not cancel inverse turns or optimize the algorithm. |
| AUF | Adjustment of the U face, usually a final alignment turn. Crubik's solved-position checks include alignment; there is no separate AUF statistics row. |

### Methods and steps

| Term | Meaning |
| --- | --- |
| Method | A solving approach represented in Crubik by an ordered sequence of milestones. |
| Preset | A built-in sequence of milestones for a solving method. |
| Custom | A method configuration where the user selects and reorders supported milestones. The final stage still requires a fully solved cube. |
| Solve step | The part of a solve ending at a configured cube-state milestone. The Steps table shows the recorded intervals for each step. The code calls this a stage. |
| Milestone | A cube-state condition that marks progress. It identifies an achieved state, not the algorithm the cuber used. |
| Cross | Four first-layer edges solved and aligned with the side centers. Crubik currently evaluates only the U/D Cross faces: U is white and D is yellow in the model's fixed color scheme, regardless of how the cuber holds the cube. |
| F2L | First Two Layers: solving the first-layer corners and middle-layer edges, commonly by pairing and inserting them. |
| F2L pair | A matching first-layer corner and middle-layer edge. Crubik's F2L 1–4 rows show when the first through fourth pairs were completed, not which slots they occupy. |
| F2L slot | One of the four positions where a matching corner–edge pair belongs. |
| First Layer (FL) | The milestone reached when the Cross and first-layer corners are solved. |
| Second Layer (SL) | The milestone reached when the first two layers are solved, equivalent to completed F2L. |
| Last Layer (LL) | The remaining outer layer opposite the first-layer Cross. Its edges and corners can be oriented and permuted in separate steps. |
| Orientation of the Last Layer (OLL) | Orient all last-layer pieces so that its outer face is one color while preserving solved F2L. Positions within the last layer need not yet be solved. |
| Permutation of the Last Layer (PLL) | Move the last-layer pieces to their solved positions. Crubik's PLL endpoint is the fully solved, aligned cube. |
| EOLL | Last-layer edges oriented: solved F2L plus an oriented edge cross on the last layer. |
| OCLL | Last-layer corners oriented: solved F2L plus oriented last-layer corners. Unlike COLL, this does not test corner permutation. In a built-in preset it follows EOLL; a Custom OCLL check does not itself require the edges to remain oriented. |
| CPLL | Last-layer corners permuted: Crubik requires OLL complete and corners in exact solved positions. |
| EPLL | Last-layer edges permuted: Crubik requires solved F2L and oriented last-layer edges in exact solved positions. It does not independently require corner permutation. |
| COLL | Corners of the Last Layer: an algorithm set that orients and permutes corners while preserving edge orientation. Not a current selectable Crubik stage; it must not be used as another name for OCLL. |
| CFOP | Cross → F2L → OLL → PLL. Crubik records each of the four F2L pairs separately. Also known as the Fridrich method. |
| Look | A step in which the cuber recognizes a case and applies an algorithm. |
| CFOP 2-look OLL | A preset with EOLL → OCLL → full PLL: two looks for orientation and three looks for the last layer overall. |
| CFOP 4-look LL | A preset with EOLL → OCLL → CPLL → EPLL: four looks for the last layer. |
| Layer by Layer (LBL) | A family of beginner methods solving layers successively. Crubik's preset is Cross → FL → SL → EOLL → OCLL → CPLL → EPLL; other tutorials may use different last-layer orders. |
| Case | A recognizable arrangement addressed by an algorithm. Crubik does not currently identify cases. |
| Skipped step | A step whose milestone is already satisfied initially or at the same move as an earlier milestone. This does not prove the cuber intentionally skipped an algorithm. |

### Attempts and statistics

| Term | Meaning |
| --- | --- |
| Session | A named practice history with a current method. Each solve saves its session ID, name, and method so later settings changes do not rewrite its context. |
| Attempt | One effort to solve the puzzle, regardless of outcome. |
| Solve record | The saved result and context for an attempt, including its time when available. |
| Single | The history view and result for an individual attempt, including unsuccessful outcomes. |
| Inspection | Time to examine the scrambled cube before the timed solve. It is recorded separately when observed. |
| Recognition | A telemetry-based estimate of the pause before a stage's first move, not a direct measure of how long the cuber spends thinking. |
| Execution | The elapsed intervals from a stage's first move through its final move, including any pauses between those moves. |
| Step time | The duration of one step: recognition plus execution. |
| Total time | In the Steps table, the cumulative time on the host clock from solve start to the end of that stage. |
| TPS | Turns per second. Stage TPS uses the full step duration, including recognition; whole-solve TPS uses reliable elapsed solve time. Aggregate TPS is a mean of available individual TPS values, not total turns divided by total duration. |
| Regrip | A change of hand grip in cubing. Crubik estimates distinct whole-cube orientation-change episodes, not actual hand contacts; a grip change with no sensed rotation cannot be counted. Without usable orientation telemetry this value is unavailable, not zero. |
| Rolling average | An average over consecutive eligible attempts in one session (verified finishing time, DNF, or DNS). A full window is required for a history entry. |
| Anchor | The newest attempt in a rolling-average window. |
| Trimming | Dropping the best and worst results by whole-solve result before computing the mean. Individual stage metrics are not trimmed independently. |
| Ao5 | Average of five consecutive eligible attempts, dropping one result from each end and averaging the remaining three. |
| Ao12 | Average of twelve consecutive eligible attempts, dropping one result from each end and averaging the remaining ten. |
| Ao100 | Average of one hundred consecutive eligible attempts, dropping five results from each end and averaging the remaining ninety. |
| Did Not Finish (DNF) | The result of an unfinished or disqualified attempt. Loss of telemetry does not establish a DNF. DNF and DNS rank as worst during trimming. More than one such result makes Ao5 or Ao12 DNF; more than five makes Ao100 DNF. |
| Did Not Start (DNS) | A result for an attempt that did not start. It is treated like DNF when computing rolling averages. |
| Unavailable | Missing or unreliable timing or telemetry, not a zero. An unverified solve time does not occupy an Ao slot. A verified time can count even when stage analysis is unavailable. |
| Time upper bound | A duration that the timed attempt did not exceed, shown with `≤` when supported by evidence. It is not a verified finishing time and does not enter statistics. |
| Last | The newest eligible result in the session for the given statistic, including a confirmed DNF or DNS. |
| Best | The fastest valid result in the session for the given statistic. |
| Ao stage breakdown | An expanded Ao entry uses its time-trimmed members. Stage averages use current, complete analyses from the anchor's method and omit missing values per metric. |
| Ao100 comparison bars | Use up to 100 of the session's latest Ao-eligible attempts, not a window anchored to the viewed solve. Trim 5% from each end, rounded to whole attempts, then filter by method and available analysis. The viewed solve may contribute if it survives trimming and has data for that metric. This comparison is not a saved Ao100 result. |

## Evidence and compatibility

| Term | Meaning |
| --- | --- |
| Evidence | Recorded facts that support a conclusion. For compatibility, these include automated test results and observations from real-cube tests. Recognizing a Bluetooth service alone does not prove hardware compatibility. For a solve, evidence includes received moves, states, orientation samples, timestamps, and known gaps. |
| Observation | One received event or sample. |
| Device combination | The exact cube model, firmware, operating-system platform and version, and Crubik version tested together. |
| Firmware | The software running inside the cube. |
| Authoritative state | The state used as the source of truth. For a connected cube, this is the cube-reported state; for saved practice data, it is the local database. |

## Device communication

| Term | Meaning |
| --- | --- |
| Protocol | The packet formats and commands Crubik uses to communicate with a cube. |
| Packet | A block of data sent by a cube. |
| Fixture | Fixed test data, such as a sample packet with an expected decoding result. |
| Bluetooth Low Energy (BLE) | The wireless technology Crubik uses to discover and connect to supported smart cubes. |
| Advertisement | A broadcast used to discover nearby devices before connecting. |
| Bluetooth service | A group of functions offered by a device, such as sending moves or reporting battery level. |
| Adapter | Translates a vendor's packets into common app events. |
| Gateway | Provides the app's interface for finding and connecting to devices. |
| Normalized event | An event in the app's common format for moves, states, orientation, features, or gaps. |
| Vendor-neutral | Independent of a specific vendor. Vendor-neutral code can process normalized events without knowing which vendor sent the packet. |
| AES | The encryption algorithm used by the cube protocols. |
| MAC address | A device's Bluetooth address. Some cube protocols use it when creating an encryption key. |
| Capability | A feature a cube reports or demonstrates, such as orientation sensing. |
| Data gap | A marker for missing or unreliable observations, so later analysis does not assume the recording is complete. |
| Recovery | Retrieving missed moves so they can be applied or recorded. |
| Resynchronization | Using a fresh cube-state report to correct the app's view of the cube. This does not reconstruct the missed moves. |
| Sequence counter | A packet or move number used to track order and detect missing data. |
| Rollover | When a sequence counter wraps from its maximum value back to zero. |

## Orientation, timing, and practice

| Term | Meaning |
| --- | --- |
| Cube orientation | How the whole cube is rotated in space, separate from turns of its faces. |
| Pose sample | A sample of the whole cube's orientation at a particular time. |
| Quaternion | Four numbers used to describe a 3D orientation without relying on three separate rotation angles. Equivalent quaternions can have opposite signs; consistent signs avoid artificial jumps between samples. |
| Keyframe | An orientation sample kept for later replay or analysis. |
| ODR-step velocity | A rotation-speed value expressed per sensor sampling step. ODR means output data rate: how often the sensor produces a sample. |
| Monotonic clock | A clock that measures elapsed time without jumping when the system's date or time changes. |
| Host timestamp | The time on the app's clock when it received data, which is not necessarily when the physical turn happened. |
| Cube timestamp | A time measured by the cube's own clock and reported to the app. |
| Offset | A time relative to solve start. A negative offset means before the start. |
| Derived data | Values calculated from recorded observations, such as move intervals, rather than stored as original evidence. |
| Clock regression | A way to estimate how the cube's clock relates to the host clock without replacing the original timestamps. |

## Code structure and storage

| Term | Meaning |
| --- | --- |
| Domain model | A representation of a cube, move, solve, or other practice concept that does not depend on UI, Bluetooth, or database code. |
| Contract | What callers can rely on a component to do, including its behavioral guarantees. |
| Interface | The set of operations a component exposes. Different implementations, including test fakes, can provide the same interface. |
| State machine | A model of phases and allowed transitions, such as inspection to solving. |
| Lifecycle | How a component or recording starts, runs, and finishes. |
| Persistence | Keeping data across app restarts. |
| Repository | An interface for reading and writing saved records. |
| Drift | The Dart library Crubik uses to work with SQLite. |
| Schema | The structure of a database, including its tables, fields, and constraints. |
| Migration | An update that brings an older database to a newer schema. |
| Transaction | A set of database changes that succeeds or fails as a unit. |
| Data serialization | Converting data into a format such as JSON. |
| Serialized operations | Operations run in order instead of concurrently. |
| Lazy loading | Reading data only when it is needed. |
