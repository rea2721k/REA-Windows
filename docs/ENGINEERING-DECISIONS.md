# REA MAX LEAN 26H2 — engineering decisions and validation plan

Date: 2026-12-26
Scope: current PR #2 branch; no merge performed.

## Current evidence baseline

The supplied `REA1-Windows-26h2-r4.BuildReport.json` is the R4 measurement baseline, not a measurement of the current branch's next output.

- Source ISO: 7,402,291,200 bytes; SHA-256 `78EF171D3BA25C783C9B4372860339EE65BF21729037EE0FE8AD2D8133F02B6B`.
- R4 ISO: 5,671,196,672 bytes; SHA-256 `BC25253D537AE442786816E2049C5456B02B570975B9B9CB2B110026104589A8`.
- R4 components: install.esd 4,761,281,068; boot.wim 724,729,171; other Setup files 185,488,991 bytes.
- R4 Edge browser tree: 1,248,782,224 logical bytes; standalone WebView2 tree: 1,234,391,433 logical bytes.
- R4 OneDriveSetup.exe: 89,771,848 bytes and was removed successfully.
- R4 WinSxS inventory: incomplete, four enumeration errors both before and after cleanup. The old report recorded only the count, not paths or exception details.
- R4 size objective was not achieved. The 2.75 GiB target is not a performance requirement and cannot justify removing servicing, shell, display, security, Store, networking, or driver dependencies.

## Nitro research — observed methods and REA decisions

Research source: Cohannan's TNC-TR Windows 11 Nitro V4/V8/V10/V11/V12 topics and replies. Forum measurements and author-reported changes are treated as project observations, not independently reproduced benchmarks.

### Version evidence available in indexed topic material

- V4: reports a very small Windows 11 25H2 image and low idle RAM; optional runtime/browser applications are offered separately. Treat the forum's installation/boot/RAM claims as VM test results unless separately reproduced on physical hardware.
- V5: publishes separate standard, selective-app and fast-install WIM variants. The author states the standard is the smallest download, the selective ISO preloads extras, and the fast-install WIM uses a different compression choice. The V5 goal explicitly includes game/app/network/printer compatibility; report sizes and RAM as author-reported tests, not REA benchmarks.
- V7: continues a three-artifact pattern (small standard ISO, faster-install ISO and optional ZIP package). The topic records repair work on Windows Features/servicing and printer-addition components, plus measured tradeoffs between V6 and V7; some V7 boot/installation behavior remained unresolved on certain physical systems despite VM success. The author-reported comparison includes VM disk/boot/install results and explicitly notes some host contention uncertainty.
- V8: introduces a custom desktop shell (taskbar, Start, dock, file manager) and bundled tools; a classic/minimal variant is also offered. User reports include Display Settings being unavailable in one variant, prompting rollback to V7. REA therefore retains the inbox Explorer/Start/Settings shell.
- V10: regression notes identify StartMenuExperienceHost removal as the reason Start disappeared after Open-Shell removal. Print to PDF also broke after printer driver files, PORTPROMPT and print-management provider components were removed. These are explicit REA keep/test requirements.
- V11: splits delivery into a small image with optional post-install applications, a larger preloaded image and a classic mini image. Its FirstRun script had duplicated patches and ordering issues; later cleanup made the first-run process idempotent and moved user setup earlier.
- V12: uses `wimlib apply --wimboot` for pointer-backed files and skips CompactOS. It reports multiple ISO variants, a selective application installer, a driver-removal blacklist after an earlier whitelist removed HID, display, processor, Ethernet, Wi-Fi and storage drivers. Forum feedback also reports a Mini Wi-Fi failure. Keep all inbox drivers and avoid a broad whitelist.
- V12 also reports `SvcHostSplitThreshold` adjustment, consumer-content policies, selected service startup changes, last-access/8.3 name/reserved-storage changes. None of these is accepted as a latency improvement without A/B measurement.

The exact V5 and V7 change histories were not sufficiently exposed by indexed public search in this pass. Do not invent their changelogs. Their source pages remain a research follow-up.

### WIMBoot decision: reject for Windows 11

Microsoft DISM documentation states that `/WIMBoot` applies only to Windows 8.1 images captured/exported in WIMBoot configuration and is not supported in Windows 10 or later. The documented modern compact deployment option is `/Compact`, which replaces WIMBoot. Microsoft also describes WIMBoot's immutable WIM/pointer-file model and notes that writes to WIM-backed files are redirected to the writable volume; backup/restore must preserve both the OS and WIM partitions.

REA decision:
- Do not implement `wimlib --wimboot` or WIMBoot pointer deployment for Windows 11 26H2.
- Keep the current supported Windows Setup + one-image recovery-compressed ESD deployment path.
- Evaluate DISM `/Compress:recovery` versus `maximum` in a separate reproducible export PoC, with image identity, installability, SFC/DISM, Windows Update, driver installation and recovery validation.
- Keep CompactOS as a disk-footprint option only. It is not an FPS or input-latency optimization.

## Edge / WebView2 interpretation

R4's report shows a 930-file WebView2 tree, but the Edge helper does not use file count as proof. It recursively enumerates ordinary files below:
- `Program Files (x86)\\Microsoft\\EdgeWebView\\Application`
- `Program Files\\Microsoft\\EdgeWebView\\Application`

It accepts only a leaf named exactly `msedgewebview2.exe`, and deliberately refuses to traverse a reparse-point root or child. The R4 report's volatile `.DATA` sidecars are under a normal versioned WebView2 tree; the report does not prove that the runtime executable is absent. It proves only that the helper failed to discover/confirm it. The precise root cause cannot be established from the R4 inventory alone.

Next native diagnostic must record, without deleting anything:
- all matching executable leaf paths and attributes;
- each version directory's reparse status and target;
- file enumeration errors, missing/transient entries and access-denied paths;
- `Edge.Webview2.Platform~~~~` capability state and CBS package identities;
- executable file version, architecture and signature when the file is found.

Until that diagnostic confirms an independent runtime and a working WebView2 app after installation, keep the current fail-safe: zero Edge browser files removed and Edge retained.

## WinSxS inventory diagnostics

The prior inventory used `Get-ChildItem -Recurse -ErrorAction SilentlyContinue -ErrorVariable`, which counted errors but discarded their useful details. The current branch now adds `WinSxSEnumerationErrors` entries containing target path, category, fully qualified error ID, exception type and message. This is diagnostic-only and does not affect cleanup decisions.

Do not treat incomplete WinSxS totals as complete or use them to claim byte savings. Logical file-length totals can double-count hard links.

## Latency/performance policy

No blanket registry tweak is enabled by default. Each proposed change must be an independent A/B arm, with a restore point/exported baseline and identical game, scene, driver, BIOS, memory, display, cap and background state.

| Tweak / subsystem | REA default decision | Reason and validation |
|---|---|---|
| HPET / platform clock forced on/off | Reject forced override | Do not change firmware/OS timer selection based on folklore. Compare QPC/timer behavior and ETW only if a repeatable issue is observed. |
| Dynamic Tick | Keep Windows default | No reliable evidence that disabling it improves gaming latency on this CPU; can alter idle power and timer behavior. |
| Timer resolution | Leave to Windows/apps | `timeBeginPeriod` is process-scoped since Windows 10 2004; Windows 11 may not honor a higher request for fully occluded/minimized/invisible windows. Higher resolution can increase scheduler switches and block low-power states, and does not improve QPC accuracy. Measure per-app requests and power/CPU impact. |
| DistributeTimers / SerializeTimerExpiration | Do not set | Internal scheduler/timer policy with no demonstrated benefit for this platform; only test isolated on a controlled image. |
| SvcHostSplitThreshold | Keep default | Process consolidation may change isolation and memory accounting; not proof of reduced CPU wakeups or latency. |
| NetworkThrottlingIndex / Nagle | Keep defaults | Network throughput/packet batching is not local input latency; only test for a measured game/network workload and distinguish ping/jitter from PC latency. |
| Core parking / minimum processor state | Keep CPPC and Windows balanced defaults initially | Avoid disabling scheduler/power behavior globally. Compare Balanced vs vendor-recommended AMD plan using clocks, effective residency, frametimes and thermals. |
| Processor boost | Enabled/default | Do not disable boost on a gaming X3D CPU; validate sustained clocks, temperature and frametime under load. |
| MSI mode / IRQ affinity | Driver/device default | No blanket interrupt affinity or MSI registry edits; inspect device support, interrupt routing and WPR DPC/ISR before any change. |
| NVIDIA power management | Per-game default/driver control | Compare stock with per-game Prefer Maximum Performance only when clock ramping is visible in captures. |
| HAGS | OS default; A/B optional | Driver/game-dependent. Compare identical workloads, no universal claim. |
| Game Mode | Enabled/default | Preserve Windows gaming scheduling behavior; A/B only if a title shows regression. |
| VBS / HVCI / Memory Integrity | Preserve security defaults | Do not weaken security to chase unmeasured gains; any opt-out requires explicit threat-model and benchmark evidence. |
| MMCSS Games | Windows defaults | Do not raise undocumented priorities globally. Trace scheduling and audio/game contention. |
| USB selective suspend | Default | Do not globally disable; test only if a specific HID disconnect/power transition is observed. |
| NIC interrupt moderation/offloads | Driver defaults | Tune only for a demonstrated packet-processing bottleneck; do not conflate internet ping with local PC latency. |

### Measurement method

1. WPR/ETW light profile for repeatable captures; WPA analysis for CPU usage, context switches, DPC/ISR, disk and GPU scheduling. Verbose traces only for targeted investigations because they add overhead.
2. PresentMon/CapFrameX for average FPS, 1%/0.1% lows, frame-time median/P95/P99 and dropped/displayed frames.
3. NVIDIA FrameView / Reflex PC Latency Stats when the game exposes PCL markers. PC Latency is input-to-frame-start + frame-start-to-present + present-to-displayed; it excludes USB software and display scanout latency. Use LDAT/Reflex Analyzer or a high-speed camera/photodiode setup for motion-to-photon validation where available.
4. LatencyMon is a clue generator, not a standalone end-to-end input-latency measurement.
5. Record at least five repeated runs per arm after warm-up. Report median and spread; discard runs with background updates, shader compilation, thermal/power anomalies or inconsistent scene state.
6. Test on the physical Ryzen 7 7800X3D / RTX 3080 / 32 GB DDR5-6000 / 400 Hz system. VM results are functional checks only, never physical latency evidence.

## Current builder changes

- Added root `REA-MAX-LEAN-BUILD.cmd` as the single-click launcher. It invokes the elevated PowerShell builder, waits for the child exit code and propagates the actual result.
- The builder uses Desktop\\Windows.iso and pins its SHA-256 to `78EF171D3BA25C783C9B4372860339EE65BF21729037EE0FE8AD2D8133F02B6B`.
- The fixed release output is Desktop\\REA-MAX-LEAN-26H2.iso, with matching `REA-MAX-LEAN-26H2.BuildReport.json`, `REA-MAX-LEAN-26H2.BuildMarker.json`, and the append-only `REA-MAX-LEAN-26H2.Build.log`. Existing outputs and R4 are never overwritten.
- The builder is non-interactive: no file pickers or completion dialogs.
- When output already exists, the builder verifies the marker, source hash, exact output path, ISO SHA-256 and report identity. A complete verified release is a no-op; a missing report is recovered only from the matching staged manifest and marker. Unowned or mismatched output is a hard stop.
- Before repeating DISM, the builder searches for a complete hash-owned staged workspace and finalizes it if its source/manifest/26H2 identity is valid.
- The BuildReport/manifest JSON depth is 12 so nested component diagnostic details do not get silently truncated.
- The offline component inventory now records WinSxS enumeration error path/category/FQID/exception/message and probes WebView2 runtime executable paths, file version/size, reparse points, capability state and related CBS packages without modifying them.
- The build still requires a native Windows host with DISM, ADK/oscdimg and the original source ISO. This GitHub/CI environment cannot access the user's local ISO or physical PC and has not produced a native ISO.

## Validation status and release gates

- GitHub Actions run #316 (commit `73f92f687f4f19f132f4aa8f36e9794d30e8dbd2`) has passed the source validation step and all four Windows fixture jobs: offline service hive, Edge payload boundaries, OneDrive ACL recovery and the new WebView2/component inventory test. At the time of this documentation update, the workflow's final artifact-upload step was still running; this does not establish a native Windows installation or benchmark result.
- Earlier red runs were caused by test-only contract assertions: output-path token interpolation, checking the escaped capability name, marker ownership token direction, and accessing the finalizer variable before it was loaded. Those assertions have been corrected; the actual Windows fixture jobs passed.
- CI tests validate source contracts and isolated file/registry fixtures. They do not mount the user's source ISO, run full offline DISM servicing, create an ISO, or test Setup/OOBE, Store, Windows Update, anti-cheat, vendor drivers or physical gaming performance.
- Release candidate is not complete until a native Windows build produces a matching ISO/BuildReport/marker/SHA-256, Setup/OOBE and protected-component tests pass, and physical gaming/latency measurements are captured.

## Sources

- Microsoft DISM image management and WIMBoot/Compact guidance: https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/dism-image-management-command-line-options-s14?view=windows-11
- Microsoft WIMBoot compatibility model: https://learn.microsoft.com/en-us/windows/compatibility/windows-image-file-boot
- Microsoft WPR/ETW overview: https://learn.microsoft.com/en-us/windows-hardware/test/wpt/introduction-to-wpr
- Microsoft timer resolution behavior (`timeBeginPeriod`): https://learn.microsoft.com/en-us/windows/win32/api/timeapi/nf-timeapi-timebeginperiod
- Microsoft VBS / Memory Integrity security model: https://learn.microsoft.com/en-us/windows/security/hardware-security/virtualization-based-security
- Microsoft Windows Performance Toolkit: https://learn.microsoft.com/en-us/windows-hardware/test/wpt
- NVIDIA PC Latency measurement and PCL Stats: https://developer.nvidia.com/blog/understanding-and-measuring-pc-latency
- NVIDIA LDAT: https://developer.nvidia.com/nvidia-latency-display-analysis-tool
- AMD Ryzen 7 7800X3D specifications and drivers: https://www.amd.com/en/support/downloads/drivers.html/processors/ryzen/ryzen-7000-series/amd-ryzen-7-7800x3d.html
- TNC-TR Nitro V4: https://www.tnctr.com/topic/1263670-w11-25h2-nitro-v4-112gb-iso-c-222-gb6sn-a%C3%A7-1sn-kpt-709mb-ram/
- TNC-TR Nitro V8: https://www.tnctr.com/topic/1263778-w11-25h2-nitro-v8139gb-isoc-377gb592sn-a%C3%A7-065sn-kpt898mb-ram/
- TNC-TR Nitro V10: https://www.tnctr.com/topic/1263778-w11-25h2-nitro-v10-248gb-iso-c-529gb-963mb-ram-wi-fi-hazir/
- TNC-TR Nitro V11: https://www.tnctr.com/topic/1263778-w11-25h2-nitro-v11-125gb-iso-c-528gb-934mb-ram/
- TNC-TR Nitro V12: https://www.tnctr.com/topic/1263778-w11-25h2-nitro-v12-165-303gb-iso-c-528gb-934mb-ram/


## 0.5.0 release-profile corrections

The 0.4.2 native build proved the ISO publisher and hash marker path, but it did not meet the 2.5–3.0 GiB media target and it removed recovery/rollback conveniences. The next build is a new, isolated output; it must not reuse that previous staged workspace.

- Preserve Windows Recovery Environment (WinRE), System Restore and superseded update rollback data. `ResetBase` is disabled by default; ordinary component cleanup remains enabled.
- Preserve the local .NET Framework 3.5 CAB source so Optional Features can be installed without a separate source download.
- Retain UAC/LUA and normal elevation prompts (administrator consent = 5, standard-user credentials = 3). The previous no-prompt administrator policy is removed.
- Leave CompactOS at the Windows default. Do not claim a gaming-latency gain from filesystem compression without A/B measurements.
- Keep Calculator, Notepad, Photos, Camera, Paint, Snipping Tool, Sound Recorder, Xbox GamingApp, Xbox overlays and related gaming packages. The curated consumer cleanup remains focused on optional apps.
- The new builder output is `REA-MAX-LEAN-26H2-FINAL.iso`; its transcript/report/marker have matching `-FINAL` names. The prior candidate is never overwritten.
- Every workspace marker, build manifest, ISO ownership marker and report carries the SHA-256 of `config/rea.json`. A staged workspace is resumable only when both source ISO and exact profile hashes match.
- Reports explicitly keep release readiness as `CandidatePendingNativeValidation` until native Windows installation/OOBE, Windows Update, anti-cheat and physical hardware latency/frametime checks are completed.

The 2.75 GiB target remains a design objective, not a release assertion. The 0.4.2 native output measured 5.282 GiB and its `install.esd` alone was 4.761 GB. Preserving recovery, rollback and optional-feature sources can increase media size. Do not delete core servicing, WinRE, .NET, Store, WebView2, security, networking, storage, USB, audio or gaming components merely to force the numeric target. Report the actual ISO size and the gap honestly.

The source ISO provided for the 0.4.2 build contains an older servicing baseline. First boot must complete Windows Update before the machine is considered current. The December 2026 cumulative update and any required checkpoint packages must be validated by Microsoft's servicing stack; they are not assumed to be integrated by the 0.5.0 builder. No real gaming performance, input latency, frametime or anti-cheat pass is claimed from GitHub CI.

## 0.6.0 — strict 3 GiB and mandatory-component contract

This section supersedes the earlier 0.5.0 release-profile notes above. The 0.5.0 native ISO measured 6.274 GiB on 2026-12-26 and failed the user's size target; it is not a release.

### Mandatory platform (hard failure)

The offline image must retain and pass checks for:
- Windows Update CBS/component store, servicing stack (SSU), installed cumulative update (LCU), Windows Update client files and enabled service entries.
- Microsoft Store, Store Purchase App, AppX deployment services and Microsoft App Installer/WinGet.
- VBS / Memory Integrity (HVCI) platform files, Code Integrity, Secure Kernel, UEFI Secure Boot boot files, TPM.sys/TBS.dll and WMI.
- WebView2 optional capability and a confirmed msedgewebview2.exe runtime executable.
- Network (TCP/IP, NDIS, DHCP), Wi-Fi, audio and Bluetooth service/file support.
- Defender payload remains installed. EnableDefender is a separate setting, defaults to enabled, and can be opted out of at post-install for real-time monitoring only; payload removal is prohibited.

REA preserves platform support; it does not force-enable HVCI, VBS or Secure Boot offline. Firmware/runtime state must be verified after installation.

### Exact removal allow-list

Only these groups may delete image payloads: ConsumerApps, OneDrive, EdgeBrowser, EastAsianFonts, UnusedLanguages and WinRE. The build rejects any configuration that enables additional driver/service/feature removals, disables System Restore, omits the local .NET 3.5 source, uses ResetBase, or changes the Windows CompactOS default.

No StartComponentCleanup or ResetBase command runs in the 0.6.0 build. The component store, SSU, installed LCU and update rollback data remain untouched. No optional Windows feature, third-party driver, biometric, modem, WIA, infrared, floppy or notification component is removed/disabled by this profile.

### WOF-aware Edge / WebView2 separation

WOF-compressed msedgewebview2.exe can itself be a reparse-point file. REA calls FSCTL_GET_REPARSE_POINT and recognizes only the exact WOF tag IO_REPARSE_TAG_WOF (0x80000017) as a file that can be measured/read. Symlinks, mount points and unknown reparse tags are never followed. Edge browser Application payload removal is allowed only after the WebView2 runtime executable and platform capability are confirmed; otherwise Edge remains and the actual bytes are reported.

### Removal-group measurement and hard publish gate

The one-index working WIM is exported to a temporary ESD with DISM /Export-Image /Compress:recovery /CheckIntegrity before and after each enabled removal group. The report records each group's before/after ESD bytes and compressed ESD delta. East Asian boot-font and non-primary language Setup CAB bytes are accounted separately because those files are outside the install image. These deltas are measured sequentially and may be negative if a group's servicing/compression effects increase the ESD.

The final Setup media is mastered to a temporary ISO first. If it exceeds 3 GiB (3 × 1,073,741,824 bytes), REA writes a FailedISOSizeLimit BuildReport with the actual candidate size, exact gap, per-group measurements and mandatory-component validation, deletes the temporary ISO, and does not publish a final ISO or ownership marker. It must never reduce mandatory components to meet the number.

### Validation and release state

Windows CI validates JSON, PowerShell syntax, WOF tag classification, Edge path boundaries, OneDrive ACL handling, offline service hives and component inventory fixtures. CI does not run the user's native DISM image build, Windows Setup/OOBE, actual Windows Update, anti-cheat, firmware checks or physical latency/frametime/FPS measurements. A successful CI run therefore means source/fixture validation only. The release remains a candidate until the user's native build report and installation checks confirm those gates.