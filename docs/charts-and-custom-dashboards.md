# Charts and Custom Dashboards

This document describes the addition of charts to Analyze. Charts let the solver track changes in solve times, identify which parts of a solve need work, and understand their practice patterns. History, by contrast, allows detailed analysis of an individual solve or an Ao5, Ao12 or Ao100 result.

This feature covers one session at a time. Session comparison, heatmaps, chart export and Ao50 from [issue #8](https://github.com/Hyponauts/Crubik/issues/8) are out of scope here.

## Analyze structure

Analyze has two independent top-level sections: **Charts** and **History**. History contains Single, Ao5, Ao12 and Ao100 for detailed analysis of solves and their averages. Charts contains a dashboard with charts that help the solver understand how their performance has changed over time.

At the top of the dashboard, the solver can select a date range or a range by number of attempts. This is the **Dashboard period**. It defaults to **Last 12 months**, ending today in the local time zone or starting at the first saved attempt if the session is less than a year old. A chart can inherit the dashboard period or override it with its own range. The override is displayed on the chart. The period determines which part of history is visible, independently of aggregation.

### Default dashboard

The six charts appear in the following order. The first three work without step telemetry; the last three require the recorded data needed for their metrics.

| Chart | What it shows | Controls on the chart |
| --- | --- | --- |
| **1. Solve Time** | Lines showing individual solve times and rolling averages. | Toggle Single, Ao5, Ao12 and Ao100 independently. Switch between solve number and daily values. |
| **2. Adaptive Solve Time Buckets** | Distribution of individual solve times: the number of solves in each time interval. The intervals adapt to the solver's results. | Time interval boundaries are determined automatically by default. In the editor, the solver can choose a fixed interval duration, e.g. 0.5, 1 or 2 seconds. |
| **3. Practice Volume** | One column per week: the average number of saved attempts per calendar day, including days without practice. | Use the dashboard period or configure a separate period in the editor. |
| **4. TPS** | Lines showing the number of face turns per second, for individual solves and rolling averages. | Toggle Single, Ao5, Ao12 and Ao100 independently. Switch between solve number and daily values. |
| **5. Step Time** | Stacked columns showing average time per step of the current method. Daily or weekly grouping is selected automatically based on practice frequency. Each color represents a step; the four F2L pairs are combined into one F2L segment. | Full / Recognition / Execution. Change grouping (Auto / Day / Week / Month) in the editor. |
| **6. Recognition & Execution** | Stacked columns showing average total recognition and execution time per solve, with recognition below execution. Daily or weekly grouping is selected automatically based on practice frequency. Unlike Step Time, the parts describe the whole solve. | No separate controls. Change grouping or source in the editor. |

TPS needs a verified time and reliable turn count. Step Time and Recognition & Execution need usable step analysis. Solves without the required evidence are not treated as zeros. If a session has no suitable telemetry, the first three charts still work; the affected telemetry charts have no data.

Tap a point, bar or slice to see its values, units and contributing results. Select a result to open its entry in History. Returning to Charts preserves the current view.

**Add chart** and **Settings** sit below the charts. On a phone the charts stack in one column. Settings controls layout and chart order. Each chart can be edited or removed. Every default chart must be reproducible in the editor.

Sessions use the **profile dashboard** by default and always display their own data. **Customize for this session** creates an independent copy. **Reset to profile dashboard** copies the current profile settings once. **Remove session dashboard** restores inheritance, including future profile changes. **Reset to defaults** restores the defaults for the dashboard being edited.

Period presets include **1 day**, **1 week**, **30 days**, **12 months**, **1000 solves** and **All time**. Day and week presets count today. A period based on attempt count spans the dates of the selected attempts, including inactive days between them. The first and last day may be partial.

## Chart editor

Choose Add chart to create a chart or Edit chart to change one. Valid edits update the preview immediately. Only saving changes the dashboard. Switching to Practice or another session keeps the draft until you return. The editor has four sections: Data, Filters, Aggregation and Presentation. The preview uses the same calculation as the saved chart.

A chart can contain one or more data series. A **series** is a set of values drawn together, for example the line showing Single solve times. Selecting several sources for the same metric creates several series. For Solve Time, select Time and the four sources Single, Ao5, Ao12 and Ao100; the chart gets four lines. Multiple series can also compare different metrics with compatible units, such as Cross time and PLL time.

For example, to answer **“Is my F2L recognition improving on solves under 40 seconds without skips?”**, choose **Single → Time → All F2L pairs → Recognition**, add **Solve time < 40 s** and **Steps skipped = 0**, then select **Week → Mean → Line**. To compare with the unfiltered trend, duplicate the series and remove its two conditions. Both lines still mean seconds of F2L recognition per solve.

### Field map

#### 1. Data

| Field | Choices |
| --- | --- |
| Period | Dashboard period (default), all time, last N attempts, last N calendar days/weeks/months, since a date or a date range. Shared by the chart. |
| Source | Single, Ao5, Ao12, Ao100. Select one or more sources from History. Attempt count uses Single. |
| Metric | Time, TPS, Turns, Regrips, Steps skipped, Attempt count. |
| Segment | Entire solve, Inspection, a specific step, a group of steps such as all F2L pairs, or a breakdown into the current session method's steps. Attempt count and skipped-step count are solve-level metrics. |
| Component | Full, Recognition, Execution. For Time where a breakdown exists; Inspection is time only. TPS uses full time as in History. Counts do not have a component. |
| Series | One series per selected source by default. Optionally add or duplicate series with different metrics, segments, components or filters. |

#### 2. Filters

**Exclude DNF**, **With telemetry**, **With verified time** and **No skipped steps** are independent shortcuts for ordinary filter rules. Verified time follows the History stopwatch: a confirmed DNF is eligible but has no numeric solve time. Telemetry requires usable step data.

Quick filters combine with AND. Enable **Filter per series** to add conditions to individual series; each series must also pass the common filters. A custom series name identifies it in the editor, legend and details.

**Exclude worst 5%** and **Exclude best 5%** are alternative shortcuts. After the period and other conditions are applied, rank each series’ numeric results before grouping. Lower is better for time and move counts; higher is better for TPS. Exclude the slowest or fastest 5% respectively, rounding the number removed down and retaining ties at the edge of the kept range. For 100 distinct times, the first keeps the 95 fastest and the second keeps the 95 slowest. Each Ao is ranked as one existing result; attempt counts have no ranking.

| Field | Choices |
| --- | --- |
| Applies to | Whole chart or this series. The series can narrow the chart's selection. |
| Match | All (AND) or Any (OR). An empty group accepts every result. |
| Target | Result (default), or All window members for an Ao source. The latter tests every attempt in the original Ao window, including trimmed attempts. On Single, both targets refer to the same attempt. |
| Field | A metric, the skip status of a specific step or the recorded outcome. Independent of the plotted metric. The recorded method is also available as a filter for whole-solve metrics. |
| Operator | For numbers: comparisons and inclusive ranges; for categories: equality or selection. For nullable fields: Is missing / Is available. |
| Value | Number in the metric's units, category or Boolean, depending on the field. Missing-value tests need no value. |

Add, edit or remove any number of rules. Missing values do not pass numeric comparisons. **Solve time < 40 s** checks the full solve time or official Ao time, depending on the source. To test the solves inside an Ao, select All window members. With Single, **Steps skipped = 0** excludes both known skips and attempts for which the skip count is unknown. To require an Ao with no skipped steps in any member, apply that rule to All window members. To exclude only PLL skips, test that step's skip status.

#### 3. Aggregation

| Field | Choices |
| --- | --- |
| Group by | Attempt, Auto (Day/Week), Day, Week, Month, Entire period, Value buckets. |
| Statistic | Per attempt: observed value. Calendar/entire period: mean or sum of Single values where additive (never sum TPS). Each rolling series uses its last ending Ao. Attempt count: count or attempts per calendar day. Value buckets: count of observations. |
| Bucket width | For Value buckets only: Auto or a fixed positive width in the metric's units. Automatic width follows the algorithm below; fixed widths remain the same when filters change. |

#### 4. Presentation

| Field | Choices |
| --- | --- |
| Chart type | Line, columns, stacked columns, pie or histogram. Stacked columns and pies require non-overlapping parts of the same measurement that can be added together. A pie shows one breakdown over the period; a histogram requires Value buckets. |
| Axis | Solve number, calendar period or value ranges, depending on grouping. Simultaneously visible series share compatible axes and units. |
| Quick controls | Optional Compare series or Switch one setting. Configure the affected series, available choices and starting selection. |

### Quick controls

**Presentation → Quick controls** exposes choices on the saved chart.

- **Compare series.** For Solve Time, select the four sources Single, Ao5, Ao12 and Ao100 in Data. Expose the resulting four series' visibility as a control and choose which lines start visible. Each toggle affects only its own line.
- **Switch one setting.** For Step Time, expose **Component** with Full, Recognition and Execution. One choice applies to every part of every column. Its grouping is configured in the editor, not as a quick control on the default chart. The same kind of control can change the scope of two custom F2L lines from the whole group to a particular pair while leaving their filters intact.

A control can expose source, metric, segment, component or grouping when appropriate for the chart. A switch that changes units changes the whole view and its axis label. Validate the offered choices in the editor. Trying a control in the preview does not rewrite the saved starting choice.

## How to read the numbers

### Time, windows and dates

**Single** uses one attempt. A numeric solve time requires a verified result; a verified time can be used without step telemetry. **Ao5, Ao12 and Ao100** use [the same windows and trim rules as History](practice-sessions-solve-breakdowns-and-rolling-average-history.md#rolling-averages-and-comparison-bars). For a non-time metric such as TPS, take the mean of the available measurements from the retained solves. Do not rank and trim a second time by TPS. Whole-solve TPS uses turns divided by verified solve duration; for an F2L group, divide the group's turns by its full time *within each solve* before averaging across solves.

Filters select **existing results** from the chosen History source before calendar grouping or building a distribution. For Ao, a filter can test the result itself or the original window members. It never removes a member from a window or creates a new window. For example, five solves of 25, 30, 35, 45 and 50 seconds give an official Ao5 of 36.67 s:

- **Result → Solve time < 40 s:** this Ao5 is shown because 36.67 < 40.
- **All window members → Solve time ≤ 40 s:** this Ao5 is excluded because it contains 45 s and 50 s solves, even though the 50 s solve was trimmed. Every member must have verified time within the limit; DNFs do not pass a numeric comparison.

The display range selects which results appear, not who may be in a window. For example, the first Ao5 in January may include December solves. On a day, week or month axis, a Single mean uses the measured solves in the period; each Ao series uses the last matching window ending in that period. Choose the window before removing non-numeric values. If the last Ao is DNF, keep its contributors and show a gap, not an earlier success. For example, daily Ao5 for times 10, 20, 30, 40, 50 and 60 seconds is 40 s, not 35 s. A DNF has no numeric solve time. It does not go in the zero bucket or on the zero line. Official Ao still handles confirmed DNFs as it does today.

### Breakdowns, missing telemetry and skips

For charts that depend on step analysis, use the current session method. Only comparable solves, whose saved method and step order match it, contribute step data. Changing the session method changes the available steps, without reinterpreting old solves. Whole-solve time and TPS remain available across methods. For an Ao step view, use the window's original retained members and the compatibility rules of History; if its anchor method does not match the current method, no comparable breakdown is available.

A **known skip has zero contribution to time spent**; missing data does not. If three solves contain a 4 s PLL, a confirmed PLL skip and no PLL data, the chart gives 2 s across two measured solves. Filtering out PLL skips gives 4 s across one. History's step average omits skips because it reports the time for a step that was performed. Neither view changes the saved breakdown. If regrip or TPS evidence is missing, omit that observation rather than substituting zero.

When a stack or pie includes **Entire solve → Full**, use the official Ao time from History. If that time is missing, leave the whole column or pie empty, even when inspection time is available. For step breakdowns, average all displayed parts over the same measured solves. Step Time uses the steps of the chosen method. For CFOP, combine the four F2L pair times for the selected component within each solve before averaging across solves. Individual pair charts remain available in the editor, and the History breakdown remains unchanged. Recognition & Execution sums each component across steps within a solve, then averages those two totals across solves. The average height of either stack describes measured step time, not necessarily the verified timer result. If not enough data exists for the stack, leave a gap. The same common-sample rule applies to pie charts created in the editor; a zero total means there is no pie to draw.

### Practice Volume

Attempt-based boundaries can include partial days. Count only selected attempts, including DNF, unless the chart filters them out. Divide by the calendar days in the visible part of each week, not the number of days the solver practiced. For a full week, 42 attempts on three training days is 6 attempts per day; the chart also shows the weekly count in its details. For the current week, count through today. A partial boundary week uses only days inside the selected range. For an attempt-count range, count only the selected attempts and use the calendar days they span. Do not show earlier days with no recorded session history as known inactivity.

### Automatic calendar grouping

Step Time and Recognition & Execution start with Single and use arithmetic means of individual solves. Their default grouping is **Auto**. For a densely practiced period, daily means show short-term changes. For an irregular practice schedule, weekly means provide a less fragmented view.

Proposed rule for Auto, using the visible period and attempts eligible for the chart before the component is switched:

- For a period spanning at most seven calendar days, group by day.
- Otherwise, group by day if at least half the calendar days have contributing solves and the median number of contributors per active day is at least three. In all other cases, group by calendar week (Monday to Sunday).
- Use the actual contributing solves in each period, including for a partial first or last week. A day or week without contributors is a gap, not a zero.

Show the chosen granularity, e.g. **Auto (Week)**. For both charts, the grouping setting (Auto / Day / Week / Month) is changed only in the editor. Automatic grouping does not change the dashboard period.

### Adaptive Solve Time Buckets

Fixed-width intervals are anchored at zero and do not move when filters change. If the requested range needs more than 100 intervals, the chart asks for a wider interval rather than merging the tail.

The goal is to distinguish meaningful changes at the solver's usual speed without spending most of the chart on rare outliers. Use narrow buckets for the central distribution, wider buckets towards both tails and a single bucket for each extreme tail.

Proposed algorithm for automatic buckets. Both fine and coarse widths are selected from the same list of durations, in seconds: **0.1, 0.2, 0.5, 1, 2, 5, 10, 20, 30, 60, 120**. For integer-valued counters, remove fractional widths from this list before applying any of the following steps.

1. Take the numeric solve times in the chart's selected period, after its filters. Use verified times only; DNF and unavailable results are not numeric observations. If there are no values, show an empty state.
2. Find the median M and the 5th and 95th percentiles (P5, P95). Use nearest-rank percentiles: sort the values, and take the value at position ceil(p × N), with p expressed as a fraction and positions starting at one. Use the usual median (mean of the middle two for even N). With fewer than 20 values, 5% is less than one observation. If M > 0, limit the central-range bounds to [M/2, 2M] before the next steps so one extreme value cannot set the resolution. All observations still enter buckets, including those outside these bounds.
3. Choose the largest eligible fine width w that does not exceed M/30, or the smallest eligible width if none qualifies (0.1 s for time, 1 for integer counters). For a median of 5 s this gives 0.1 s; for 30 s it gives 1 s. Choose the smallest eligible coarse width W that is at least 10w, or the largest eligible width if none qualifies.
4. Round the lower bound down and the upper bound up to multiples of W, creating a central range [L, U). If L = U, increase U by W. If the central range would contain more than 40 fine buckets, advance w to the next listed width, choose W again and repeat. If even 120 s is too narrow, use 40 consecutive 120 s buckets with L = max(0, (floor(M / 120) − 20) × 120) and U = L + 4800 s. All remaining values go into the tails.
5. On each side of the central range, create up to two adjacent buckets of width W, with one final bucket containing all remaining values beyond them. Discard negative time ranges and empty buckets at the outer edges; retain empty buckets between occupied ones.

| Example central range | Fine buckets | Slower tail buckets |
| --- | --- | --- |
| P5 = 20 s, P95 = 40 s, median = 30 s | 20–21, 21–22, …, 39–40 (1 s) | 40–50, 50–60, ≥60 s |
| P5 = 3 s, P95 = 7 s, median = 5 s | 3.0–3.1, 3.1–3.2, …, 6.9–7.0 (0.1 s) | 7–8, 8–9, ≥9 s |

The slower buckets in the first example appear only if there are observations extending into the tail. If slower results become common, P95 increases and the central region expands. The same rules also group unusually fast results on the lower side. These are counts per bucket, not probability density: draw equal-width categorical columns and label their actual intervals.

Each numeric observation belongs to exactly one bucket. Finite intervals include the lower bound and exclude the upper bound; exactly 24.00 belongs to the interval starting at 24. Compare measured values before rounding their display labels. Recompute Auto boundaries when the chosen observations change. With a fixed width, anchor the intervals at zero so boundaries stay consistent across filters. A histogram of Ao windows counts each numeric window once, rather than counting its member solves. If comparing multiple series, use common bucket boundaries derived from their combined observations. For other non-negative numeric metrics, the same algorithm can use the listed widths in the metric's units, omitting fractional widths for integer-valued counters.

## Implementation boundary and checks

We plan to use the Flutter charting library [fl_chart](https://pub.dev/packages/fl_chart) to render the new charts.

Use the existing session history, summaries and step analyses. Save chart definitions and their default selections, not copies of solve data or chart results. History remains authoritative for official Ao windows. The editor preview and the dashboard evaluate the same definition; a chart renderer should not decide filters or window membership. Whole-solve summaries should not require replaying recordings simply to open the dashboard.

Before calling the design implemented, verify that:

- All six default charts can be rebuilt in the editor, including their quick controls, and yield the same values and contributors after saving.
- The F2L comparison example works. Verify both kinds of Ao filter, including trimmed members, and that neither changes the original window or value. Cover an Ao crossing a range boundary, a measured skip versus missing telemetry, and summing the four F2L pairs within each solve before calculating the mean.
- Adaptive buckets handle fast and slow solves, sparse or equal values (including an all-zero skipped-step count), extreme outliers, changing ranges and exact boundaries. Every numeric observation belongs to exactly one bucket, and both widths come from the eligible list.
- Auto grouping chooses days for dense practice and weeks for sparse practice; an explicit choice remains fixed.
- New sessions use the profile dashboard by default. Short and long histories, a method change and a partial week are readable without inventing results.
- The dashboard and editor work on a compact phone and in a desktop browser. Opening a contributor in History and returning does not discard the current chart view.
