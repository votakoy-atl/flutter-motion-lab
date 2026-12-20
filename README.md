# Flutter Motion Lab

**Can motion look uneven at a steady 60 FPS?** This independent Windows experiment measures two things separately. How far does the animation advance on each Flutter tick? How regularly does Windows report displaying frames?

![Measured motion steps for variants C and D at the same displayed FPS](examples/steps.svg)

In this sample, both variants averaged 59.95 displayed FPS. C advanced by different amounts on successive ticks. D stayed close to five pixels. The chart uses Flutter timestamps. The FPS labels come from PresentMon.

[Sample results and limitations](examples/README.md) · [Build the engine variants](engine/README.md) · [Report a run](.github/ISSUE_TEMPLATE/frame-pacing.md) · [Related Flutter issue #190289](https://github.com/flutter/flutter/issues/190289)

## Get started

Download **Flutter-Motion-Lab-0.3.0-Matrix-Windows-x64.zip** from GitHub Releases for the four-engine test. The GitHub source archive requires a build. The experimental DLLs are for this benchmark only. Keep them out of your Flutter SDK and other applications.

Compare the ZIP hash from `Get-FileHash .\Flutter-Motion-Lab-0.3.0-Matrix-Windows-x64.zip -Algorithm SHA256` with the release checksums. Use a private local folder. The Windows build requires the [Microsoft Visual C++ x64 runtime](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist). For a quick test without administrator rights or tracing, run **flutter_motion_lab.exe** and click **Start**.

## What moves?

A small Windows app for investigating uneven motion in Flutter. Three rectangles fall at a constant 300 logical pixels per second. Watch one rectangle against the side ticks and compare what you see with the recorded frame intervals.

The app uses one ticker and a CustomPainter. The Windows runner supports an optional four-engine comparison. No game assets, physics, text animation or artificial GPU load are involved.

## Four-engine test on Windows x64

1. Extract the complete matrix ZIP to a writable folder on an internal SSD. Connect the laptop to power. If you want a specific GPU, set the graphics preference for **flutter_motion_lab.exe** in this folder. All four variants use that same path.
2. Run **START MATRIX.cmd**. Windows may require administrator rights for ETW. Only elevate a verified kit in a folder you control. Verify **Render GPU** on the welcome screen and click **Start** once.
3. Keep the test in focus for about five minutes. The test window closes and reopens automatically between engines. Leave the console open. If interrupted, use **Restart** to repeat the current engine or close the test window to end the series.
4. When the console confirms completion, open **Results** beside the EXE. The new **matrix-…** folder contains **matrix.csv** with twelve rows and the A, B, C and D folders. Check the last column for missing sensors or trace warnings. Review hardware and OS information before sharing. A reviewed matrix.csv is enough for an initial report.

Each engine runs three 20-second measurements, each preceded by a 3-second warm-up. All four DLLs come from the same Flutter 3.50.3 Release build tree without internal frame tracing. A is the locally built control. B and D schedule the next tick relative to the preceding scheduled tick and advance by one period if necessary. C and D request a DXGI sync interval of 1 in ANGLE.

| Engine | Preserve phase | Expected SyncInterval |
|---|---|---|
| A | No | 0 |
| B | Yes | 0 |
| C | No | 1 |
| D | Yes | 1 |

Use the observed sync column and the recorded renderer to check each run. The order is fixed. Differences can include changes in thermal state or background activity.

- **presents.csv** adds present_api_ms from PresentMon msInPresentAPI. It measures the time the CPU spends inside Present, separate from latency_ms until display and Flutter raster duration. The matrix includes median, p95 and maximum call time.
- **gpu.csv** contains samples from a worker thread roughly every 500 ms. Rows use the same per-run QPC origin as frames.csv and presents.csv. Per-engine percentages come from Windows GPU Engine counters for the test PID and the initial rendering adapter, physical node 0. Only matching counters are saved. The 3D and copy summaries take the busiest matching engine at each sample before computing the median.
- **clock_mhz** is the NVIDIA graphics clock from the installed NVML driver using the adapter PCI address, or the Windows WDDM node 0 frequency when available. The source is reported on each row. This is a device clock, not a per-process clock. Missing values are blank. A no_clock, no_load or sparse_sensors warning means some sensor data was unavailable. The adapter warning means the renderer could not be established consistently. Check raw files before interpreting partial results.

GPU sampling runs only during the four-engine test. No external monitoring software, Python or SDK is needed on the test PC.

## Single-engine controls

1. Extract the entire Windows x64 ZIP to a trusted local folder. Keep the executable, DLLs and data folder together.
2. Open **START Motion Lab.cmd** for one diagnostic test. For a Flutter-only baseline open **flutter_motion_lab.exe** directly. Click **Start**. In the matrix kit both shortcuts use A only.
3. Keep the window in focus on one monitor. Allow about 75 seconds for three runs. Each run has a 3-second warm-up followed by 20 seconds of measurement.
4. Select **Open results folder** or **Copy folder path**. Each series gets its own folder under `Results` beside `flutter_motion_lab.exe`. The folder name uses local date and time plus a unique suffix. Extract the ZIP to a writable folder before running. If saving fails, the app keeps the report in memory for **Retry export** until you restart or close it.

The test waits for a focused window with stable display settings for 600 ms. A change during the first warm-up restarts preparation automatically. Once measurement begins, losing focus or changing the window size, scale, monitor or refresh rate interrupts the series. Unchanged window notifications are ignored. Use **Esc** to stop and **R** to restart the series. An interrupted series produces no report. If saving fails, select **Retry export**.

## Read the results

The panel shows callback intervals. The chart for the latest run shows deviations from the target period. Blue means short, orange means long and mint is within tolerance. The horizontal line is the target.

The target is 1,000,000 microseconds divided by the refresh rate Flutter reports. An unavailable or invalid rate falls back to 60 Hz and is flagged. A short interval is strictly below 80% of target and a long interval is strictly above 120%. At 60 Hz the thresholds are about 13.33 and 20.00 ms. A short interval followed by a long one can leave average FPS almost unchanged.

- **summary.csv** contains one row per run. Compare short and long counts against the interval count. Percentiles use nearest rank. Callback FPS is the interval count divided by elapsed callback time in seconds. Build and raster over-budget counts use one full display period each and cover only matched samples.
- **frames.csv** contains one row per ticker callback. Sample zero sets the baseline for each run. Its deltas are empty and it is excluded from summary counts. Times are in microseconds relative to that baseline. The first interval reaching or crossing 20 seconds of cumulative elapsed time is included.
- **environment.csv** records build and SDK information, Windows version, render and display adapters, window and field dimensions, pixel ratio, refresh rate and test settings.

## Which GPU rendered the animation?

**Render GPU** comes from Flutter's own graphics device via GetGraphicsAdapter and DXGI. **Display GPU** identifies the adapter driving the window's monitor. On a hybrid laptop the two may differ. Both modes query the render adapter before warm-up and after each run. The app does not force a GPU preference.

Check `render_adapter_status` in environment.csv. A consistent result includes the model, vendor ID and device ID. A changed, incomplete or unknown result includes the available readings and per-run status. Unknown means the engine did not provide a usable adapter reading. The display name is never used as a fallback. The checks compare device identities at the boundaries and cannot detect a switch away and back within a run. They do not measure GPU utilization.

`frame_delta_us` follows Flutter's system frame timestamps. Motion uses elapsed ticker time and wraps once each rectangle leaves the field. `callback_delta_us` measures actual time between ticker callbacks with a monotonic stopwatch. These clocks can disagree. The app allows 1.6 seconds for batched Flutter timings after the final run. Build, raster and total span are included only for unique exact matches between frame timestamps and FrameTiming.vsyncStart. Missing timings are blank. Check `timings_matched` before comparing counts.

**Flutter timings alone cannot establish which frames reached the monitor.** A long callback interval alone does not prove a dropped display frame. Neither mode captures images, records keystrokes or uploads data.

## Diagnostic mode

The launcher passes `--etw`. The app starts the bundled [PresentMon 2.6.1 console tool](https://github.com/GameTechDev/PresentMon/releases/tag/v2.6.1) for 75 seconds. It uses its own named Windows ETW session, filters output to this app's PID and disables input tracking. No service or driver installation is required. If ETW is unavailable, the Flutter report is still saved. Windows may require **Run as administrator** on the launcher for tracing. Only do this with a trusted package. The app never requests elevation itself.

Look for **ETW 3/3**. The frame marker at the top left encodes the ticker ID between two white reference cells. Read the 20 inner cells left to right, most significant bit first, white for one. The ID advances during warm-up too. Each measured sample in frames.csv records its marker_id, absolute motion_us since ticker start and qpc_offset_ticks from the first callback of the run. Only diagnostic runs include marker IDs and QPC offsets. The marker is painted with the rectangles. It can be checked with a separate high-speed camera.

**PresentMon does not read the marker.** The app matches time windows, not individual Flutter ticks to displayed frames. Windows presentation events are estimates of display timing, not an optical measurement of the panel.

- **presents.csv** lists Present calls whose raw QPC timestamp falls between the first and last measured callbacks, including the first boundary and excluding the last. Offsets use the same origin as frames.csv. Divide ticks by qpc_frequency for seconds. Display time in ms is the Present offset plus msUntilDisplayed for rows marked as shown. Chain IDs are local to the run. Raw process IDs and swap chain addresses are omitted.
- **presentation.csv** contains per-run counts. Dropped counts follow the PresentMon v1 Dropped flag. A gap means consecutive display timestamps differ by more than 1.5 refresh periods. Same-time counts use differences under 0.01 ms. These are separate metrics and should not be added together.
- **environment.csv** includes etw_status. Incomplete runs leave affected metrics empty. Check for multiple chains or an unsupported runtime, collector warnings, a clock mismatch over 10 ms, fewer than two shown events, over 250 ms missing at the edges combined or a gap over 250 ms between Present calls (sparse). A real stall can also cause sparse data. A successful check cannot rule out every missing event.

## Compare machines

Run the same release build with the same window size and scaling when possible. Record refresh rate, variable refresh settings, power mode, graphics driver, other displays and any competing GPU work. Repeat after a fresh launch. Include smooth runs as well as uneven ones. Review the CSV files before sharing them.

## Build from source

Use a Windows Flutter desktop development environment with the Windows 11 SDK and Flutter 3.50.3. To build the runner with a single stock engine, run

```powershell
flutter pub get
flutter analyze
flutter test
flutter build windows --release
```

See the [engine build guide](engine/README.md) for the matrix. The version labels in the app describe the reference build. If you rebuild with another SDK, include your actual revision in the report.

The four-engine launcher also needs the four matching locally built DLLs. Place A beside the EXE and B, C and D in their respective engines/B, engines/C and engines/D subdirectories under the same DLL name. Copy START MATRIX.cmd beside the EXE. START MATRIX.cmd does not build the engines.

Open `build\windows\x64\runner\Release\flutter_motion_lab.exe`. Use release builds for comparisons. To enable the optional trace, copy START Motion Lab.cmd and the official PresentMon-2.6.1-x64.exe beside the built app. Check the PresentMon SHA-256 against `809c339627136cb618b1c702a330045614d90bed42a9a4c74f0d817d8142845a` and include its license when redistributing. The tests exercise synthetic timing data, CSV output and the UI lifecycle. They cannot validate physical presentation.

## License and scope

Original project code is available under the [MIT License](LICENSE). See [third-party notices](NOTICE.md) for Flutter, ANGLE and PresentMon. This community experiment is independent of the Flutter team. The measurements do not establish a universal fix.
