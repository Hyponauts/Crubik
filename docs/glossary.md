# Crubik glossary

Shared terms used in the [architecture overview](architecture.md) and [cube device compatibility](cube-device-compatibility.md). Compatibility test levels and release requirements are defined in the compatibility document.

## Rubik's Cube Domain

These terms describe the puzzle, solving methods, and practice statistics used in Crubik. The [feature design](practice-sessions-solve-breakdowns-and-rolling-average-history.md#solving-methods-and-stage-terminology) specifies the exact state predicates behind the stage names; a label alone does not imply recognition of a particular algorithm or case.

### Puzzle, notation, and scrambling

| Term | Meaning |
| --- | --- |
| 3×3 / 3×3×3 | The three-layer Rubik's Cube puzzle currently modeled by Crubik. |
| Face / layer | A face is one of the cube's six outer sides. A layer is the set of pieces moved together by a face turn; the middle layer lies between opposite outer layers. |
| Piece / cubie | Two names for the same physical part of the puzzle: a center, an edge, or a corner. A 3×3 has six centers, twelve edges, and eight corners. |
| Facelet | One visible colored square on a piece. A center has one facelet, an edge has two, and a corner has three. A facelet is not a piece. |
| Cube state / solved state | The arrangement and orientation of the puzzle's pieces, distinct from how the whole cube is held. In the solved state every piece agrees with the center-defined color scheme. |
| Cubie coordinates | A representation using corner/edge permutations and orientations instead of all 54 facelets. Crubik validates these coordinates when converting generated or reported states. |
| Piece orientation / permutation | Orientation describes a piece's twist or flip; permutation describes which position each piece occupies. Neither is the whole cube's pose in space. |
| Reachable state / parity | A reachable state can be obtained from a solved cube using legal face turns. Corner twists must sum to 0 modulo 3, edge flips to 0 modulo 2, and corner and edge permutations must have equal parity (both even or both odd). These constraints prevent impossible states such as a single flipped edge. |
| Move notation | `U`, `R`, `F`, `D`, `L`, and `B` name the up, right, front, down, left, and back face turns, clockwise when looking directly at that face. A prime reverses the turn (`R'`); `2` means a half turn (`R2`). |
| Quarter turn / half turn | A 90° / 180° face turn. Devices may report a half turn as two consecutive quarter-turn observations. |
| Algorithm / solution | An algorithm is an ordered move sequence. A solution is a sequence taking a given state to solved; it need not be the shortest possible sequence. |
| Scramble / target state | A scramble takes a solved cube to the state from which an attempt begins. The target state is that intended starting arrangement; it is not the eventual solved state. |
| Random-state scramble | Choose a reachable target state first, solve it, then reverse and invert that solution to obtain a scramble. This differs from simply choosing a fixed number of random moves. |
| WCA / TNoodle / WCA-style | WCA is the World Cube Association; TNoodle is its scrambling software. Crubik's local generator follows TNoodle's 3×3 random-state approach and distance filter, but its output is practice data, not official competition scramble material. A 20-move minimum is not a property of that approach. |
| Turns / face-turn count / countable solve | Crubik counts a half turn as one turn, as in the face-turn or half-turn metric (FTM/HTM). `CountableSolve` pairs adjacent identical quarter turns (`R R` or `R' R'` → `R2`) without changing raw evidence. Analysis folds within a stage, not across stage boundaries; it does not cancel inverse turns or optimize the algorithm. |
| AUF | Adjustment of the U face, usually a final alignment turn. Crubik's solved-position checks include alignment; there is no separate AUF statistics row. |

### Methods and stages

| Term | Meaning |
| --- | --- |
| Method / preset / Custom | A solving method defines ordered milestones. A preset supplies a built-in sequence; Custom selects and reorders supported milestones. Current Custom methods still end only when the cube is fully solved. |
| Stage / step / milestone | A stage is the recorded interval ending at a configured cube-state milestone. Steps is the table showing these intervals. A milestone identifies an achieved state, not which algorithm the cuber used. |
| Cross | Four first-layer edges solved and aligned with the side centers. Crubik currently evaluates only the U/D Cross faces: U is white and D is yellow in the model's fixed color scheme, regardless of how the cuber holds the cube. |
| F2L | First Two Layers: solving the first-layer corners and middle-layer edges, commonly by pairing and inserting them. |
| F2L pair / slot | A corner–edge pair belongs in one of four slots. Crubik's F2L 1–4 rows represent the first through fourth pair completed, not four fixed slot identities. |
| First Layer (FL) / Second Layer (SL) | FL means the Cross and first-layer corners are solved. SL means the first two layers are complete. These are cumulative checks; SL is equivalent to completed F2L. |
| Last Layer (LL) | The remaining outer layer opposite the first-layer Cross. Its edges and corners can be oriented and permuted in separate steps. |
| Orientation of the Last Layer (OLL) | Orient all last-layer pieces so that its outer face is one color while preserving solved F2L. Positions within the last layer need not yet be solved. |
| Permutation of the Last Layer (PLL) | Move the last-layer pieces to their solved positions. Crubik's PLL endpoint is the fully solved, aligned cube. |
| EOLL | Last-layer edges oriented: solved F2L plus an oriented edge cross on the last layer. |
| OCLL | Last-layer corners oriented: solved F2L plus oriented last-layer corners. Unlike COLL, this does not test corner permutation. In a built-in preset it follows EOLL; a Custom OCLL check does not itself require the edges to remain oriented. |
| CPLL | Last-layer corners permuted: Crubik requires OLL complete and corners in exact solved positions. |
| EPLL | Last-layer edges permuted: Crubik requires solved F2L and oriented last-layer edges in exact solved positions. It does not independently require corner permutation. |
| COLL | Corners of the Last Layer: an algorithm set that orients and permutes corners while preserving edge orientation. Not a current selectable Crubik stage; it must not be used as another name for OCLL. |
| CFOP | Cross → F2L → OLL → PLL. Crubik records each of the four F2L pairs separately. Also known as the Fridrich method. |
| Look / CFOP 2-look OLL / CFOP 4-look LL | A look is a recognition/algorithm step. CFOP 2-look OLL uses EOLL → OCLL → full PLL (three last-layer looks overall). CFOP 4-look LL uses EOLL → OCLL → CPLL → EPLL. |
| Layer by Layer (LBL) | A family of beginner methods solving layers successively. Crubik's preset is Cross → FL → SL → EOLL → OCLL → CPLL → EPLL; other tutorials may use different last-layer orders. |
| Case / skipped stage | A case is a recognizable arrangement addressed by an algorithm; Crubik does not currently identify cases. A skipped stage is a milestone already satisfied initially or at the same move as an earlier milestone, not proof of an intentionally skipped algorithm. |

### Attempts and statistics

| Term | Meaning |
| --- | --- |
| Session | A named practice history with a current method. Each solve saves its session ID, name, and method so later settings changes do not rewrite its context. |
| Solve / attempt / Single | One attempt to solve the puzzle; Single is the history and result for an individual attempt, including unsuccessful outcomes. |
| Inspection | Time to examine the scrambled cube before the timed solve. It is recorded separately when observed. |
| Recognition / execution | Recognition estimates the pause before a stage's first move. Execution covers the intervals from its first through final move. These are telemetry-derived timings, not direct measurements of thought or uninterrupted turning. |
| Step time / total time | Step time is recognition plus execution. In Steps, total time is cumulative elapsed host time at the stage boundary, not another name for step duration. |
| TPS | Turns per second. Stage TPS uses the full step duration, including recognition; whole-solve TPS uses reliable elapsed solve time. Aggregate TPS is a mean of available individual TPS values, not total turns divided by total duration. |
| Regrip | A change of hand grip in cubing. Crubik estimates distinct whole-cube orientation-change episodes, not actual hand contacts; a grip change with no sensed rotation cannot be counted. Without usable orientation telemetry this value is unavailable, not zero. |
| Rolling average / anchor / trimming | An average over consecutive attempts in one session, anchored to its newest member. Trimming drops the fastest and slowest members by whole-solve time before computing the mean; individual stage metrics are not trimmed independently. |
| Ao5 / Ao12 / Ao100 | Average of 5 / 12 / 100 consecutive attempts after discarding 1 / 1 / 5 results from each end. The mean uses 3 / 10 / 90 retained attempts. A full window is required for a history entry. |
| DNF / DNS / unavailable | Did Not Finish / Did Not Start are outcomes ranked as worst for trimming. More than 1 DNF/DNS makes Ao5/Ao12 DNF; more than 5 makes Ao100 DNF. Unavailable timing or telemetry is missing evidence, not a zero or an automatic DNF. |
| Last / Best | Last is the newest result, including DNF or unavailable. Best is the fastest valid result in that session. |
| Ao stage breakdown | An expanded Ao entry uses its time-trimmed members. Stage averages use current, complete analyses from the anchor's method and omit missing values per metric. |
| Ao100 comparison bars | Use up to 100 of the session's latest attempts, not a window anchored to the viewed solve. Trim 5% from each end, rounded to whole attempts, then filter by method and available analysis. The viewed solve may contribute if it survives trimming and has data for that metric. This comparison is not a saved Ao100 result. |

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
| Packet / fixture | A packet is a block of data sent by a cube. A fixture is fixed test data, such as a sample packet with an expected decoding result. |
| BLE / advertisement | BLE is Bluetooth Low Energy. An advertisement is a broadcast used to discover nearby devices before connecting. |
| Bluetooth service | A group of functions offered by a device, such as sending moves or reporting battery level. |
| Adapter / gateway | An adapter translates a vendor's packets into common app events. A gateway provides the app's interface for finding and connecting to devices. |
| Normalized event / vendor-neutral | A normalized event uses the app's common format for moves, states, orientation, features, or gaps. Vendor-neutral code can use that format without knowing which vendor sent the packet. |
| AES / MAC address | AES is the encryption algorithm used by the cube protocols. A MAC address is a device's Bluetooth address; some protocols use it when creating an encryption key. |
| Capability | A feature a cube reports or demonstrates, such as orientation sensing. |
| Data gap | A marker for missing or unreliable observations, so later analysis does not assume the recording is complete. |
| Recovery / resynchronization | Recovery retrieves missed moves. Resynchronization uses a fresh cube-state report to correct the app's view of the cube. |
| Sequence counter / rollover | A packet or move number used to track order and detect missing data. Rollover is when it reaches its maximum value and wraps to zero. |

## Orientation, timing, and practice

| Term | Meaning |
| --- | --- |
| Orientation / pose | How the whole cube is rotated in space, separate from turns of its faces. Pose samples record this orientation over time. |
| Quaternion | Four numbers used to describe a 3D orientation without relying on three separate rotation angles. Equivalent quaternions can have opposite signs; consistent signs avoid artificial jumps between samples. |
| Keyframe | An orientation sample kept for later replay or analysis. |
| ODR-step velocity | A rotation-speed value expressed per sensor sampling step. ODR means output data rate: how often the sensor produces a sample. |
| Monotonic clock | A clock that measures elapsed time without jumping when the system's date or time changes. |
| Host timestamp / cube timestamp | A host timestamp records when the app received data; it is not necessarily when the physical turn happened. A cube timestamp comes from the device's own clock. |
| Offset | A time relative to solve start. A negative offset means before the start. |
| Derived data / clock regression | Derived data is calculated from recorded observations, such as move intervals. Clock regression estimates how the cube's clock relates to the host clock. It does not replace the original timestamps. Cube-specific metrics are defined in Rubik's Cube Domain above. |

## Code structure and storage

| Term | Meaning |
| --- | --- |
| Domain model | A representation of a cube, move, solve, or other practice concept that does not depend on UI, Bluetooth, or database code. |
| Contract / interface | The operations and behavior a component promises to provide. Different implementations, including test fakes, can provide the same interface. |
| State machine / lifecycle | A state machine defines phases and allowed transitions, such as inspection to solving. A lifecycle covers how a component or recording starts, runs, and finishes. |
| Persistence / repository / Drift | Persistence saves data across app restarts. A repository provides access to saved records. Drift is the library used to work with Crubik's SQLite database. |
| Schema / migration / transaction | A schema defines database tables and fields. A migration updates an older database. A transaction saves related changes together: either all succeed or none do. |
| Serialization / lazy loading | Serializing operations means running them in order. Serializing data means converting it into a format such as JSON. Lazy loading means reading data only when it is needed. |
