# REA low-latency engineering plan — Ryzen 7 7800X3D / RTX 3080 / 400 Hz

Research snapshot: 26 December 2026. This document defines safe defaults and a repeatable hardware test protocol. It does not claim that REA is already faster than stock Windows; only controlled, repeated measurements on the reference PC can establish that.

## 1. Reference platform and driver baseline

- CPU: AMD Ryzen 7 7800X3D (Zen 4, 8 cores / 16 threads, 96 MB L3, up to 5 GHz, AM5, 120 W default TDP).
- GPU: NVIDIA GeForce RTX 3080.
- Motherboard: MSI MAG B650 Gaming Plus WiFi.
- Memory: 32 GB DDR5-6000 (2×16 GB).
- Storage: NVMe SSD.
- Display: 400 Hz via DisplayPort.

AMD's B650 Windows 11 driver page lists Chipset Driver **8.11.26.148**, released **3 December 2026**, for Windows 11 and Ryzen 7000 desktop processors. Treat this as the research snapshot, not a hard-coded forever version: re-check AMD's official B650 page and the motherboard support page on the date of the physical installation. Record the exact downloaded installer SHA-256, installed driver/package versions and BIOS/AGESA version in every benchmark report.

- AMD Ryzen 7 7800X3D specification: https://www.amd.com/en/products/processors/desktops/ryzen/7000-series/amd-ryzen-7-7800X3d.html
- AMD B650 chipset downloads: https://www.amd.com/en/support/downloads/drivers.html/chipsets/am5/b650.html
- MSI motherboard support: https://www.msi.com/Motherboard/MAG-B650-GAMING-PLUS-WIFI/support

Install the complete signed AMD chipset package from the official source, following its release notes. Do not separately remove AMD PPM or 3D V-Cache-related components based on guessed performance advice. Do not include a version-specific driver executable in the Windows ISO unless licensing, signature and servicing/update behavior are verified; keep the current signed installer in the optional REA driver installation workflow instead.

## 2. Production defaults: protect the platform, do not guess

| Setting or subsystem | REA default | Reason / test rule |
|---|---|---|
| VBS / HVCI / Memory Integrity | Preserve capability and enablement support; do not disable | Explicit mandatory security requirement. Verify available/running state after installation. |
| Secure Boot / TPM / Code Integrity | Preserve and validate | Required platform security and boot support. |
| AMD chipset package | Install current signed official package | Use vendor package/release notes and record versions. |
| CPU scheduling / X3D CCD | Leave Windows/AMD default | The 7800X3D is a single-CCD 8-core/16-thread design with large L3; blanket affinity pinning can starve useful work or harm games. Prove any affinity change with a specific trace and per-title A/B. |
| Windows power policy | Start with Windows Balanced / current AMD chipset defaults | Do not force Ultimate Performance or 100% minimum CPU state. Compare policies only if the test shows repeatable clock residency or frametime benefit. |
| Core parking / boost | Leave defaults | Do not apply broad registry/service changes. Measure effective clocks, temperature, power and frametime under the same game load. |
| Game Mode | Keep Windows default; test on/off only for a demonstrated title-specific issue | Measure the game process and background scheduling, not a generic “tweak” score. |
| HAGS | Do not force a universal value | Test enabled vs disabled with the same driver, game, scene and repetitions. Report per title and GPU-driver combination. |
| NVIDIA Reflex | In games that support it, start with in-game Reflex **On**; use On+Boost only as a separate measured option | NVIDIA says Reflex synchronizes CPU submission to the GPU just in time. Reflex takes precedence over driver Ultra Low Latency Mode when both are enabled. |
| NVIDIA Ultra Low Latency Mode | Use only as fallback where the game does not support Reflex | Do not stack driver overrides with Reflex. |
| V-Sync / G-SYNC / fullscreen mode | Per-display/per-game profile | A 400 Hz display does not make one universal V-Sync/tearing strategy optimal for every title. Keep the chosen refresh rate verified; compare latency and tearing tradeoffs per game. |
| HPET / platform clock | Do not set `useplatformclock` or force HPET | Windows uses QueryPerformanceCounter (QPC) and automatically chooses an appropriate counter; forcing a platform timer is not a universal latency optimization. |
| Timer resolution | No global `timeBeginPeriod` loop/service | Since Windows 10 2004 the setting is process-specific; high resolution increases scheduler activity/power use and does not improve QPC precision. |
| Dynamic Tick / synthetic timer tweaks | Preserve OS defaults | Change only when a reproducible trace shows a specific timer-related fault. |
| MSI mode / IRQ affinity | Preserve driver/OS defaults | Microsoft recommends default affinity where applicable. Do not blanket-edit device IRQ masks or switch all devices to MSI mode. |
| Network throttling / Nagle / TCP registry | Preserve defaults | These primarily concern network behavior; do not equate lower ping with lower local input latency. Test only a measured network-path problem in the affected game. |
| SvcHost split / DistributeTimers / SerializeTimerExpiration | Preserve defaults | No blanket registry preset. Require a trace-backed hypothesis, reversible change and repeated A/B. |
| USB HID / selective suspend | Preserve default driver and power policy initially | Check actual USB device/controller DPC/ISR and missed-input evidence before changing selective suspend or polling configuration. |
| Background services | Remove only the six approved ISO cleanup groups | Do not disable update, Defender, audio, network, Bluetooth, HID, scheduler or security services for a small idle-RAM figure. |

### Non-negotiable rejection list

Do not ship or apply a generic gaming tweak pack that:
- forces HPET on/off with BCD,
- runs a system-wide timer-resolution loop,
- applies static per-device IRQ affinity/MSI registry masks,
- disables VBS/HVCI/TPM/Secure Boot/Defender,
- disables CPU boost, core parking or services indiscriminately,
- changes TCP/Nagle/network throttling values without evidence,
- pins every game to a guessed subset of 7800X3D logical processors.

A change remains experimental until a trace identifies the bottleneck and repeated tests show the change helps without damaging another metric.

## 3. Measurement stack

### A. Frame pacing and render pipeline — PresentMon / CapFrameX

Use one fixed version of PresentMon/CapFrameX and record the exact versions. Capture the same title and same scene/settings in each test. Export the raw CSV, not just a screenshot.

Record at least:
- average FPS and median frame time,
- 1% low and 0.1% low, with the calculation method stated,
- frame-time P50 / P95 / P99 and full time-series,
- CPU Busy / GPU Busy / CPU Wait / GPU Wait where available,
- dropped or displayed-frame counts,
- PC latency or input-to-photon metric only when the tool can observe the required event path.

Do not label an FPS-derived estimate as measured click-to-photon latency. PresentMon versions have added input-to-photon/click-to-photon reporting; identify whether the selected event is a mouse-button click or a broader input event and state its coverage.

### B. Windows scheduling and DPC/ISR — WPR / WPA / ETW

Use Windows Performance Recorder (WPR) to record ETW traces and Windows Performance Analyzer (WPA) to analyze them. WPR/WPA are intended to capture system/application resource behavior and inspect CPU scheduling, DPC and ISR activity.

Procedure:
1. Record a five-minute idle baseline after the system has settled.
2. Record a fixed game workload with no other benchmark recorder running where possible.
3. In WPA open CPU Usage (Precise), CPU Usage by Process/Thread, DPC/ISR, DPC/ISR Duration by CPU and DPC/ISR Duration by Module/Function.
4. Align long DPC/ISR bursts with observed frame-time spikes, missed frames, audio glitches or input stalls. A high total DPC count alone is not proof of a latency problem.
5. Inspect the relevant module/function stacks and identify the owning device/driver. Compare the same workload before/after a single reversible driver/config change.
6. Check ETW lost-event counters; traces with significant event loss cannot support a precise conclusion.

The current `scripts/Capture-Latency.ps1` can start/stop a WPR GeneralProfile file-mode trace. Use `-Action Start` before the controlled reproduction and `-Action Stop` afterwards; retain ETL files with the run ID and corresponding PresentMon CSV. Install Windows Performance Analyzer from the official Windows ADK only when needed.

### C. Direct input latency

Preferred measurement order:
1. NVIDIA Reflex Analyzer on a compatible monitor and mouse, if the user's 400 Hz display/peripherals support the hardware measurement path.
2. A title's documented latency telemetry or a verified PresentMon click-to-photon metric, explicitly reporting what input event is captured.
3. Otherwise, use an external high-speed camera/photodiode procedure with fixed sensor placement and repeated trials; label the setup and uncertainty.

Do not claim full system input latency from LatencyMon, ping, average FPS, idle RAM, process count or a generic ETW trace alone. LatencyMon can help identify driver/DPC candidates, but it is not a direct click-to-photon instrument.

## 4. Reference hardware A/B protocol

### System preparation

- Use the same BIOS/AGESA version, EXPO setting, RAM timings, Resizable BAR, GPU power/clock configuration, display cable/port and 400 Hz refresh setting.
- Keep the same NVIDIA driver package/version for stock Windows and REA. Record its version and install options.
- Bring both systems to the same Windows build and cumulative-update level before testing, unless update behavior itself is the subject of the test.
- Install the same AMD chipset driver package on both systems, using the same install options.
- Install the same game version, launcher, anti-cheat and redistributables.
- Disable no security component to make results “fair.” Keep Defender/VBS/HVCI/Secure Boot/TPM in the required state on both systems.
- Use the same resolution, render scale, graphics preset, Reflex setting, frame cap, V-Sync/G-SYNC configuration and game save/scene.
- Allow shader compilation and game caches to settle before measurement.
- Wait for Windows Update, indexing, driver installation and first-run background work to finish. Record what is running; do not silently disable services to make one side look better.
- Keep ambient temperature similar and log CPU/GPU temperatures, clocks, power and throttling state.

### Run protocol

For each game/scene:
1. Warm up for at least five minutes without recording.
2. Run five or more measured repetitions per OS, each with the same capture duration (e.g. 120 seconds).
3. Alternate or randomize the run order (Stock, REA, REA, Stock...) to reduce thermal/time-order bias.
4. Save every raw CSV, ETL, tool version, game settings, OS/build, driver versions and run ID.
5. Compute the median of per-run statistics and spread (min/max or interquartile range). Do not merge all frames from all runs into one sample and hide run-to-run variance.
6. Repeat any result that changes by less than the normal run-to-run spread; do not call a tiny difference a win.
7. Run a separate DPC/ISR trace pass; avoid recording WPR, PresentMon overlays, monitoring tools and multiple polling utilities all at once unless the overhead itself is controlled.
8. Perform at least one long session to check clock/thermal/frametime stability, sleep/wake and background update behavior.

### Required result sheet

For each OS/game/configuration, publish:
- OS edition/build/LCU and REA profile/config SHA-256,
- BIOS/AGESA, EXPO, chipset package, GPU driver and game version,
- average FPS, 1% low, 0.1% low,
- frame-time P50/P95/P99 and frame-time graph,
- CPU/GPU busy/wait breakdown,
- DPC/ISR max and duration by CPU/module/function, lost-event count,
- input latency metric type, measurement hardware/method and sample count,
- idle RAM/process count only as descriptive secondary metrics,
- all five-or-more per-run raw file references and summary median/spread,
- regressions (audio, network, Bluetooth, Store, Windows Update, anti-cheat, suspend/resume).

A release cannot claim “lower latency” until the physical PC test is run and the result table supports it. A VM cannot substitute for the reference hardware.

## 5. Known platform facts and source references

- AMD's 7800X3D specification lists Zen 4, 8 CPU cores / 16 threads, 96 MB L3, up to 5 GHz and B650 chipset support.
- AMD's B650 Windows 11 support page listed chipset package 8.11.26.148 dated 3 December 2026 at the research snapshot. Re-check before installation.
- Microsoft documents WPR as an ETW recorder, with WPA analysis.
- WPA's CPU Analysis documentation explains DPC/ISR Duration by CPU and by Module/Function and how to correlate bursts with problem events; total DPC count by itself is not causal proof.
- Microsoft documents QPC as the primary high-resolution counter API and states Windows automatically selects a platform counter if the TSC is unsuitable.
- Microsoft documents that `timeBeginPeriod` is process-specific from Windows 10 2004, that Windows 11 may not honor the higher resolution for fully occluded/minimized/invisible apps, and that higher timer resolution may increase scheduling/power cost and does not improve QPC precision.
- Microsoft recommends the default interrupt affinity policy when applicable.
- NVIDIA recommends in-game Reflex On where supported; its driver Ultra Low Latency mode is the fallback where Reflex is unavailable, and Reflex overrides ULLM when both are set.
- PresentMon release notes describe the distinction between click-to-photon (mouse-button events) and broader all-input-to-photon reporting.

Links:
1. AMD Ryzen 7 7800X3D: https://www.amd.com/en/products/processors/desktops/ryzen/7000-series/amd-ryzen-7-7800X3d.html
2. AMD B650 chipset driver page: https://www.amd.com/en/support/downloads/drivers.html/chipsets/am5/b650.html
3. Microsoft WPR introduction: https://learn.microsoft.com/en-us/windows-hardware/test/wpt/introduction-to-wpr
4. Microsoft WPA CPU Analysis: https://learn.microsoft.com/en-us/windows-hardware/test/wpt/cpu-analysis
5. Microsoft QPC/high-resolution timestamps: https://learn.microsoft.com/en-us/windows/win32/sysinfo/acquiring-high-resolution-time-stamps
6. Microsoft timeBeginPeriod: https://learn.microsoft.com/en-us/windows/win32/api/timeapi/nf-timeapi-timebeginperiod
7. Microsoft interrupt affinity: https://learn.microsoft.com/en-us/windows-hardware/drivers/kernel/interrupt-affinity-and-priority
8. NVIDIA system latency guide: https://www.nvidia.com/en-us/geforce/guides/system-latency-optimization-guide/
9. PresentMon releases and click-to-photon metric notes: https://github.com/GameTechDev/PresentMon/releases

## 6. Release status

The above defines REA's measurement method and safe default policy. No physical benchmark has yet been performed on the reference Ryzen 7 7800X3D / RTX 3080 system using the current 0.6.0 image. The project must not claim a latency/FPS win until those runs are completed and the raw traces/CSVs are available.
