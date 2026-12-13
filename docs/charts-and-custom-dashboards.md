# Charts and Custom Dashboards

**Status:** Proposed feature design, not shipped behavior. **Related:** [Advanced Statistics and Fluid Charts (#8)](https://github.com/Hyponauts/Crubik/issues/8). This proposal covers single-session dashboards and Explore, not the entire issue.

## 1. Problem and requirements

History answers “what happened in this attempt or average?” Charts should answer “am I getting faster, where is my time going, and how consistently am I practicing?” A solver should be able to answer those questions without learning a chart editor. A solver investigating a narrower question, such as “is my F2L recognition improving on sub-40 solves with no skips?”, should not need a new app feature.

- Provide a useful starting dashboard. Every starter card, including its interactive controls, must also be buildable from a blank Explore card.
- Keep range, measurement and averaging independent: viewing a year does not imply averaging by day; choosing Ao5 does not mean “the last five days.”
- Every mark must explain what it measures, how many observations contributed and which records they came from. A missing measurement, a confirmed zero and a DNF are different.
- Work offline with existing session history. Editing a dashboard must never edit solves, official rolling averages or another user's data. Follow the [product principles](crubik-product-vision.md) and existing [History evidence rules](practice-sessions-solve-breakdowns-and-rolling-average-history.md).

## 2. User flows and interface

**Analyze → Charts** opens the dashboard. **Analyze → History → Single / Ao5 / Ao12 / Ao100** keeps the existing lists and solve details. History tabs do not filter Charts. Above the cards there is one shared range picker (initially **Last 12 months**) and no summary banner. If the session has less than a year of history, the range starts at its first saved attempt. A card with its own range shows that range next to its title.

### The starting dashboard, as five Explore recipes

| Card and question | Data and aggregation | Presentation and quick controls |
| --- | --- | --- |
| **Solve Time** — am I getting faster? | Time · Entire solve · Full; one point per attempt or ending window. | Lines by solve number. Compare Single, Ao5, Ao12 and Ao100; initially muted Single and prominent Ao5. Mark session personal bests (PBs) on Single. |
| **TPS** — am I turning faster? | TPS · Entire solve · Full; one point per attempt or ending window. | Same four comparable sources; initially Ao5. Before five eligible attempts, show progress and an explicit **Show Single** action rather than relabeling Single as Ao5. |
| **Recognition & Execution** — which part of the solve is changing? | Two series: Time · Entire solve · Recognition and Execution. Sum each component across steps **within one solve**; for Ao, average those two totals over the same retained solves. | One stacked column per solve or window. Recognition below execution. One source switch changes both series together; Single initially. |
| **Step Time** — where do I spend my time? | Time · Steps of current method · Entire range. Single initially. Use one common sample for all slices; use the last ending window if an Ao source is selected. | Pie by step, with a data list. Switch all slices between Full (initial), Recognition and Execution. CFOP shows four F2L pairs in completion order, not four fixed cube slots. |
| **Practice Volume** — how often am I practicing? | Attempt count · Single · Week · Attempts per calendar day. Own range: **Last 12 calendar weeks**, including this week. | Columns, one per week. Tooltip: saved attempts, calendar days in denominator, active training days and whether the period is partial. |

Tap a point or slice for value, units, range and sample size. **Open in History** opens the exact Single or official Ao entry; a day, distribution bin or filtered window opens its contributor list with links to Single. For periods or bins of official windows, list windows first, then their members. Returning restores the card, range, active controls and scroll position.

On a phone, cards use one column. Under the last card, **Edit layout** changes order/width and **Explore** starts a new card. A wide dashboard may use two columns or full-width cards. Each card menu offers Edit, Duplicate and Remove. Provide Move up/down as alternatives to dragging. Removing a card never deletes observations.

**Whose dashboard changes?** Sessions inherit the user dashboard until the user chooses **Customize for this session**. This creates an independent copy. The editor always says **Editing user dashboard** or **Only this session**. **Use user dashboard** removes only the override; later changes to the user dashboard reach inheriting sessions, not independent copies. Allow adding a starter card again without resetting unrelated cards.

### Explore on a phone

Open Explore to see a live preview and four expandable sections in order: **Data → Filters → Aggregation → Presentation**. A new card starts with Time · Entire solve · Full, no conditions, Single by attempt, Line. Each closed section summarizes its selections. The preview uses the same controls and calculations as the saved card. **Add to dashboard** saves a new card; editing an existing card offers **Save changes** or **Save as new**. Cancel discards the draft, not the original.

### Explore field map

![Explore field map: choose what to measure, filter source attempts, aggregate the remaining observations, then choose a chart and its controls. The example builds a one-second solve-time histogram for sub-40 attempts with no skipped steps.](diagrams/explore-field-map.svg)

The field reference below is the text equivalent of the map and defines which combinations are valid. Invalid combinations are explained in the editor; do not silently substitute another metric, step or averaging method.

#### Data — what is measured?

| Field | Choices and dependencies |
| --- | --- |
| Series | Add, name, duplicate or remove a series. Each series has one metric and one segment unless the presentation explicitly breaks a metric down by step. All series use the active session. |
| Card range | Use dashboard range; Last 12 months; All time; Last N attempts; Since date; Inclusive date range; Last N calendar days, training days or calendar weeks. N is a positive integer. Last N attempts counts saved attempts before series filters; a training day has at least one saved attempt. |
| Metric | Time (s), TPS (turns/s), Turns, Regrips, Steps skipped, Attempt count. Steps skipped counts confirmed skips in a complete breakdown. Attempt count counts saved records, not only successful finishes. |
| Solve segment | Entire solve, Inspection, a step, a method-defined group (e.g. All F2L pairs), or Steps of current method for a breakdown. For CFOP: Cross, F2L pairs 1–4, OLL, PLL. Resolve Custom steps by identity and order, not display name. |
| Component | Time: Full, Recognition, Execution. Inspection: Time · Full only. Turns and Regrips: Full only where recorded. TPS: Full, or Execution when turns and positive execution duration are known; never Recognition TPS. Steps skipped and Attempt count are whole-attempt counts with no component picker. |

#### Filters — which attempts qualify?

**Add condition → Field → Operator → Value → Apply.** Add as many conditions as needed, including repeated fields; edit, disable or remove any row. A “No skipped steps” shortcut creates the visible, editable condition **Steps skipped = 0**. Canceling a rule does not apply it.

| Field | Choices and dependencies |
| --- | --- |
| Applies to / Match | Whole chart or This series. Each group uses All (AND) or Any (OR). The two groups are combined with AND. An empty or entirely disabled group passes every attempt, including in Any mode. No nested groups in v1. |
| Numeric field | Solve time, Inspection time, TPS, Turns, Regrips, Steps skipped, or a supported metric/component for a selected step or group. The filter field is independent of the plotted field. |
| Numeric operator / value | =, ≠, <, ≤, >, ≥, Between (both bounds inclusive). Enter a number in the displayed unit, integer for counts; Between requires two ordered values. |
| Category | Method, Cube, Input or Result. Is, Is not or Is one of; choose recorded values, e.g. Completed or DNF. “Completed” alone does not establish trusted time. |
| Evidence or missing field | Verified time, Usable telemetry, or Selected step skipped: Is true / Is false. Nullable fields also support Is missing / Is available. These operators take no value. Unknown fails ordinary comparisons, even ≠ or Is false. |

Rules select **input attempts**, never finished chart points. There is no separate “Result condition.” To compare trends with and without skips, duplicate the series and enable **Steps skipped = 0** on just one copy. To include solves that skipped other steps but performed PLL, use **Selected step skipped: PLL → Is false** instead.

#### Aggregation — what does one mark represent?

| Field | Choices and dependencies |
| --- | --- |
| Source | Single, Ao5, Ao12, Ao100. An official Ao uses History membership. An enabled attempt condition produces a **Filtered Ao**; see the window rules below. Attempt count uses Single. |
| Group by | Attempt, Day, Week, Month, Entire range or Value bins. An attempt point may be placed by solve number or timestamp; neither changes the measurement. |
| Statistic | Attempt: observed value. Calendar/entire range: Mean of numeric Singles, Sum for additive values only, or Last ending window for Ao. Attempt count: Count or Attempts per calendar day over a calendar range. Value bins: Frequency. No sum of TPS or mean of overlapping Ao windows. |
| Bin width | Value bins only. A positive width in the chosen metric's units: defaults 1 s for Time and 0.25 turns/s for TPS. A Single count metric requires an integer width ≥ 1; an Ao mean of counts may be fractional. Attempt count measures volume, not a histogram of identical ones. |

#### Presentation — how is it displayed?

| Field | Choices and dependencies |
| --- | --- |
| Chart type | Line, Columns or Grouped columns for comparable series; Stacked columns for additive parts measured on a common sample; Pie for non-overlapping parts of one whole; Histogram for Value bins. Selecting Histogram sets Value bins and exposes the same bin-width field, not a second one. |
| Axis / breakdown | Solve number, timestamp, calendar period, value interval, or method steps as appropriate. All simultaneous numeric series share compatible units and a common x-axis. A pie cannot contain both All F2L pairs and their individual pairs. |
| Show bins as | Count or Percent of plotted values. Series in a comparison share bin edges but have their own denominators. Label observations as **solves** for Single and **windows** for Ao. |
| Labels and annotations | Card/series names; units follow the metric. Optional session PBs and DNF markers for solve time. A PB is a strictly better verified Single than all earlier eligible times in the session, not just the fastest visible point. An annotation never changes membership. |
| Quick controls on the card | Optional; configured below. Without controls the card displays its fixed query. |

### How to add quick controls to a custom card

In **Presentation → Quick controls on the card → Add control**, choose:

1. **Change:** Source, Metric, Solve segment, Component, Group by, Bin width or Series visibility.
2. **Applies to:** one series, selected series or the whole card. Bin width and Group by are card-wide.
3. **Mode:** **Compare** permits independently visible options on compatible axes; **Switch** selects exactly one option and updates the units, labels and contributor links together. Fixed fields need no control.
4. **Options, label and default selection:** name the control and choose which options appear and which start selected. A saved Compare must start with at least one selection. Interacting with the preview does **not** overwrite the configured defaults.

For **Solve Time**, add one Time series, then **Change: Source → Applies to: Time → Compare → Single, Ao5, Ao12, Ao100 → Defaults: Single + Ao5**. Tapping Ao12 adds a third line; turning Single off leaves both Ao lines. This requires neither four hand-built cards nor four copies of the series. For **Step Time**, use **Component → Whole card → Switch → Full / Recognition / Execution → Default: Full**; all slices and the denominator change together.

Use the control as the legend when it already identifies the series. On narrow screens use **Series: 2 of 4** (checkbox list) or **Component: Full** (single-choice list) instead of clipping labels. Temporarily hiding all lines shows **Select a series** and leaves the control available. In v1, allow one Compare dimension per series and reject two controls writing the same field on overlapping targets. A Switch between seconds and TPS is valid only if the resulting visible chart has compatible units. If an option has no data, keep the selection and explain why. Runtime choices survive a trip to History, not a session switch or restart; change defaults through Edit.

## 3. Architecture and data model

Build on the [existing architecture](architecture.md), not a parallel statistics store. History owns solve summaries, versioned step analyses and official average anchors. Charts reads them. The query evaluator decides membership, availability, units and group values; rendering consumes its results. Explore validation and the evaluator share one catalogue of valid metric/segment/component combinations.

| Proposed model | Stored or derived? | Contents |
| --- | --- | --- |
| Dashboard definition | Persist, versioned | User default or override keyed by stable session ID; ordered cards, layout, shared range. An inherited dashboard has no separate session copy. |
| Card definition | Persist within dashboard | Stable card/series IDs, optional range override, metric/segment/component, typed common and per-series rules, source/group/statistic/width, presentation, control bindings, options and defaults. Store step identifiers, not translated labels. |
| Chart result | Derived, disposable | Exact values or missing reasons, units, anchor or interval, sample counts, contributor lookup and display labels. No new solve, recording or Ao rows. Resolve large contributor lists on demand from the same query revision. |
| View state | Transient | Draft, live control selections, scroll, selected mark and return destination. Never persist these as measured results. |

Read summary projections in batches. Request compatible analysis only for queries that need it; do not replay every compressed recording when opening Charts. Cache by session, query, method, data/analysis revision and calendar context. Invalidate after a solve addition/deletion, analysis replacement, relevant method change, local zone change or date rollover for relative ranges. On a session/range change discard late results of the previous query. Compute exact values before reducing the number of marks drawn; preserve endpoints, gaps, PBs and extremes. Tooltips and drill-down use original values. No chart payload, device identity or solve history belongs in production logs.

## 4. Calculation rules and worked examples

**Order of operations:** establish session and visible range → apply attempt rules to candidate history → select Singles or form eligible windows → retain observations whose anchor is in range → group → render. The first visible Ao may need members **before** the selected range. A date picker is not an implicit participant filter. Use History's deterministic ordering for tied timestamps. A Single point keeps its original solve number, not its rank after filtering.

**Official and filtered windows.** For official Ao, reuse History's eligibility, time precision, tie breaking and trimming. Verified completed attempts and confirmed DNF/DNS enter the window; untrusted completions and unknown results do not. Trim one best and one worst in Ao5/Ao12, five of each in Ao100; too many DNF/DNS yield a DNF time, not zero. Without five eligible attempts there is no Ao5. With an enabled participant rule, build the window from consecutive qualifying eligible attempts and label it **Filtered Ao5/12/100**, even if members happen to match History. Never persist it as official. Example: 25, 30, 35, 45, 50 s gives official Ao5 **36.67 s**. With **Solve time < 40 s**, only three attempts qualify; there is no Filtered Ao5 yet. This does not answer “which official Ao5 results were below 40 s?”

**Metric eligibility.** Trim by whole-solve result once, never separately by TPS or step time. A trusted timer without telemetry contributes solve time. Whole-solve TPS needs turns and positive trusted full duration; mean TPS is the arithmetic mean of individual rates. For a step group, first divide the sum of its turns by the sum of its durations *inside each solve*. A regrip count needs orientation evidence. Missing is not zero. Keep the retained sample and the number actually measured visible. A DNF window may still have usable telemetry from retained completed members. A partial Single breakdown is useful in History but not a complete comparative breakdown.

**Method and skips.** Step details of an Ao require compatible complete analyses matching the anchor's method (preset and ordered steps), even when the anchor was trimmed. The Step Time card additionally requires the current session method: if the latest window in range is incompatible, explain why; do not silently substitute an older window. Changing a session method never reinterprets old recordings. A confirmed skip contributes **0 s** to a Charts duration question; an unobserved step has no numeric observation. For PLL values 4 s, skip, unknown, the mean is **2 s (2 of 3)**; filtering out skipped PLL gives **4 s (1 of 3)**. This differs deliberately from History's mean time *when the step was performed*. Membership and trim are the same; the metric answers a different question. Zero-duration TPS is undefined. For Steps skipped values 0, 2, unknown, weekly Mean is **1** (two measured solves) and Sum is **2**.

**Compositions.** Recognition & Execution needs both complete totals for each contributor; a tooltip such as “8.4 s recognition + 16.2 s execution; 7 contributing solves” describes the stack, not the official Ao time. For the pie, use one sample measured for every selected step. Slice share = sum of that step's seconds / sum of all steps' seconds for the selected component. Label seconds as the mean per contributing solve. A zero denominator has no pie. Full solve time is the trusted timer duration excluding inspection; do not manufacture recognition/execution by subtracting one clock from another.

**The default year range.** End on today's local date. Start on the later of the date 12 calendar months earlier and the date of the first surviving saved attempt in the session, before any series filters. When the month lacks the matching day, use its last day (e.g. February 29 becomes February 28 in a non-leap year). An empty session has no observations. This changes neither any card's own range nor the eligibility rules of a rolling window.

**Calendar and gaps.** Use the current local time zone for display; date ranges include both boundary dates. Weeks start Monday. Group by local dates, not elapsed blocks of 24 hours. A daily Single mean uses numeric results for that date. A daily Ao uses the **last window ending that day**, including a DNF, never the last successful window. For time series, show a gap for missing/DNF time, not a line through it. Optional DNF markers sit off the numeric scale. If there are 32 eligible attempts for Ao100, show **32 of 100 eligible attempts**. Lack of telemetry alone does not hide Solve Time.

**Practice volume.** Count each saved attempt once (including DNF and unavailable results); exclude deleted/unsaved attempts. Divide by calendar days within the displayed part of each week, including inactive days; do not divide by training days. Thus 42 attempts on three training days in a full week = **6 per day**, not 14. For the current week, count through today, never future days. Session settings have no creation timestamp: in v1 use the local date of the earliest surviving saved attempt as the start of known coverage, before applying result filters. Show earlier weeks as **No history**; clip the first week's denominator to covered dates and label it partial. A later completed week with no entries is zero *recorded attempts*. An empty session has no rate. Changing a result filter changes the numerator and label, not the calendar denominator. For this statistic require a contiguous calendar range; offer to replace a last-N-attempt or training-day range explicitly.

**Histograms.** For width w, anchor bins at zero and use [k·w, (k+1)·w). Compare in measurement units **before display rounding**. With width 1 s, 22.99, 23.00, 23.99, 24.00, 24.80 and 25.00 give counts **1, 2, 2, 1** in bins beginning at 22, 23, 24 and 25. DNF and unknown time contribute to none; show how many were excluded. Keep empty internal bins visible. A source Ao contributes one numerical observation **per window**, not one per member. Percent divides by that series' numeric observations after filtering. If the requested width creates too many bins, suggest a wider bin or narrower range; never silently change boundaries.

## 5. Validation and delivery

These are acceptance criteria for implementation, not claims that Charts or its tests exist today.

| Check | Evidence required |
| --- | --- |
| Starter parity | Build all five cards from a blank Explore draft. Compare saved definitions, defaults, values and contributor IDs against the templates after reopening. |
| Novel questions | Build weekly mean F2L recognition with and without skips; a shared segment switch changes both series without losing their filters. Build a TPS histogram for skip-free solves and drill from one bin to precisely its members. |
| Calculation regression | Use the numeric fixtures above plus equal-time trims, excess DNF, untrusted timing, sparse regrips, mixed Custom step orders, a trimmed anchor, and a range starting mid-window. Official time points and IDs must match History. |
| Calendar and samples | Check the default range for sessions shorter and longer than a year, an empty session, a leap-day cutoff and a filter that excludes the first attempt. Also check a DST boundary, empty day, partial week, known zero vs no coverage, last-of-day DNF, stacked components with different missing members, and a zero-denominator pie. |
| Interaction and accessibility | At 320 logical pixels with 150% text and on wide desktop: every option is reachable without horizontal clipping; selection is not color-only. Test keyboard, screen reader, reduced motion, return from History, empty session, no telemetry and all lines hidden. Provide a textual data view. |
| Persistence and performance | Round-trip typed rules/defaults and overrides, test cancel/reset/session deletion, stale-result cancellation and analysis refresh. Benchmark cold and warm dashboards on 1k and 10k attempts with and without telemetry; record latency, memory and recordings read. Opening summary-only charts must read no raw recordings. |

**Review decisions.** Keep one attempt-filter layer; do not add an ambiguous post-Ao filter. Keep missing evidence distinct from a measured skip. Expose one Compare dimension per series before introducing combinations the user cannot inspect. For a usability check, ask solvers to identify a trend, their largest time component and practice frequency using only the starter dashboard; target at least eight of ten completing those tasks without Explore. Use the result to revise defaults rather than expanding the editor by default.

**Delivery boundary.** First validate the query model against the five recipes and independent fixtures; then ship Charts/History navigation and starter cards; then expose Explore and dashboard persistence using that same model. Ao50, cross-session comparison, heatmaps and exportable chart snapshots remain follow-ups to #8. This design PR changes no app UI, database schema, dependencies or supported devices.
