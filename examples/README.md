# Reference measurements

One question motivated this experiment. Can two runs have the same displayed FPS but different animation steps? The Windows trace and the Flutter clock answer different parts of that question.

![Motion steps from the first two seconds of C and D](steps.svg)

## Desktop with AMD graphics

[All twelve run summaries](radeon-740m.csv) come from one Windows x64 series. Flutter reported AMD Radeon Graphics as renderer and AMD Radeon 740M Graphics as display adapter. The client was 2560 × 1369 at 100% scale and 60 Hz. All twelve checks passed. Nobody observed this series visually.

| Engine | Display FPS | Short / long Flutter steps | Dropped presents | Display gaps | Step range in px |
| --- | ---: | ---: | ---: | ---: | ---: |
| A | 59.78 | 383 / 0 | 203 | 10 | 1.4412–5.0046 |
| B | 59.95 | 0 / 0 | 0 | 0 | 5.0040–5.0046 |
| C | 59.95 | 357 / 326 | 0 | 0 | 1.7115–10.0089 |
| D | 59.95 | 0 / 0 | 0 | 0 | 5.0040–5.0046 |

C and D have nearly identical display timing. C varied substantially in the distance advanced per tick. B and D both kept the calculated step near the 5 px target on this PC. Median time from Present to reported display across non-dropped events was 22.43 ms for B and 32.35 ms for D. This is only part of end-to-end latency.

## Hybrid laptop

The GTX 1060 rendered to a display driven by Intel UHD 620 at 60 Hz. Only aggregate notes are included for these earlier runs. Each cell gives displayed FPS and total gaps across three runs.

| Client size and Windows scale | A | B | C | D |
| --- | ---: | ---: | ---: | ---: |
| 3240 × 2019, 200% | 45.29 / 882 | 48.19 / 707 | unavailable | 45.42 / 872 |
| 1680 × 979, 100% | 56.24 / 217 | 55.99 / 239 | 58.99 / 60 | 59.76 / 14 |

C lacked usable ETW data at the larger size. D still had many gaps there. Client area, scale and physical animation speed changed together, so this comparison cannot isolate a single cause. The desktop and laptop also have different display paths.

## How to check these numbers

- Each variant ran three times for 20 seconds after a 3-second warm-up each time, in fixed A through D order. These exploratory samples used the original local 0.3.0 builds. The distribution DLLs were rebuilt with source path remapping. No live measurements from the repackaged binaries are claimed.
- For each run, subtract consecutive motion_us values from frames.csv and multiply by 300 / 1,000,000 to obtain logical pixels advanced before wraparound. The plot uses the first 120 deltas of run 1 for C and D. The last three columns of the desktop CSV add per-run step extrema and maximum display interval to matrix.csv.
- Sum the counts over the three runs. Short and long use 80% and 120% of the nominal period. A display gap exceeds 1.5 periods (25 ms here). One dropped Present need not create a gap if another frame replaces it.
- Pool displayed FPS by dividing total within-run display intervals by their combined seconds. For each CSV row the interval count is presents minus dropped minus one. Divide this by display_fps for approximate elapsed seconds. Never count the pause between runs.
- PresentMon estimates presentation time and cannot identify the visible rectangle position. This experiment does not pair individual ticks with individual presents or measure photons. Repeated launches and independent machines are welcome.
