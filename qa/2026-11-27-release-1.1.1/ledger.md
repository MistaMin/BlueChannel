# Blue Channel 1.1.1 release: QA record (2026-11-29)

Source: branch `openplugin-port`. macOS bundles and the Windows installer built from `30f3e2c`
(macOS: the source of `5e4930e`, which the later commits leave unchanged apart from documents and the
Linux workflow; Windows: `windows` run 46206583984; Linux: `linux` run 46206584028).
OpenPluginSDK `247999b`, VST3 SDK 3.8.1 build 84.
Build machine: macOS 15 (Darwin 24.6.0), Apple Silicon. Windows: GitHub hosted `windows-2022`, x64. Linux: GitHub hosted `ubuntu-22.04`, x86_64 (glibc 2.35).
The owner asked for the Windows and Linux builds to be made by GitHub runs.
Two earlier builds (2026-11-27 on SDK `1f608fe`, 2026-11-28 on SDK `07f97e1`) were not published; this
record is of the build on `247999b`. Earlier checks of the source are in `../2026-11-27-sdk-1f608fe/ledger.md`.

| Check | Result | Evidence |
|---|---|---|
| Lint, clippy, all release tests with the null test, soak (24 seeds), strict fuzz, bench | pass | full tier on the working tree that became `5e4930e` |
| Formats, macOS | CLAP, LV2, VST3, AU, AAX: universal (x86_64 arm64), minimum macOS 11.0, version 1.1.1 | `lipo`, `vtool`, Info.plist |
| Null against the 1.0.0 VST3: built VST3, CLAP, AU x sweep, noise, impulses | 9 of 9 pass; largest difference 3.7e-6 | `null-built-bundles.txt` |
| Exported symbols of the macOS shells | VST3: `GetPluginFactory`, `bundleEntry`, `bundleExit`; Audio Unit: `OpenPluginAUFactory`; AAX: the seven `ACF*` functions. No bundled SDK typeface in any binary | `nm -gU`, `strings` |
| AAX Validator, native tests, on the unsigned AAX | 6 of 6 pass; warnings: two parameters named "Bypass", gaps in the algorithm context | `aax-validator-summary.txt` |
| Developer ID signatures, hardened runtime | CLAP, VST3, AU, AAX bundles and both LV2 libraries | `codesign --verify --deep --strict` |
| PACE Eden signature on the AAX | verified | `wraptool verify` |
| Installer: Developer ID Installer, notarised, stapled | Accepted (submission 2dbff5e7-9b0b-4da7-ae46-191b443ded38); `spctl`: accepted, Notarized Developer ID | this session |
| Windows: tests, build checks, installer | pass | run 46206583984 |
| Linux: tests, the build script's checks, `lv2_validate`, tarball | pass. CLAP and LV2 need `libstdc++`, `libgcc_s`, `libm`, `libc`; the VST3 exports `GetPluginFactory`, `ModuleEntry`, `ModuleExit` only | run 46206584028 |
| `tools/audit_release.py` on the signed bundles and the history | no issues (no private term list given) | this session |
| Manual PDF | built, 5 pages, carries the 1.1.1 text | `tools/build_user_manual.py` |
| `auval`, REAPER suite, Pro Tools | SKIPPED: nothing was installed on the build machine | |

## Files

| File | Size | SHA-256 |
|---|---|---|
| Blue-Channel-1.1.1-macos.pkg | 35847109 | 8ae75ab49c659502f735bab72bce65fa3ad51ed28afc385e345953a97199df04 |
| Blue-Channel-1.1.1-windows-x64-setup.exe | 3882499 | 1c6710c03dc0454b56fa9f0e5e9f9fdaae77c45b9beec8c31e62a3f2a0a5787c |
| Blue-Channel-1.1.1-linux-x86_64.tar.gz | 6896194 | 21282a5bb575fba736d01856f5744a17b488e009162a9fc68f9a2a3bf2601897 |

## Notes

- Since OpenPluginSDK `07f97e1` each macOS shell exports only its entry points; the sentence below is
  of that change. OpenPluginSDK `07f97e1` makes each macOS shell export only its entry points and link with
  `-dead_strip`. The VST3, Audio Unit and AAX binaries are 5 MB each (16 MB in the first build, which
  carried the SDK's five unused typefaces), and the installer is 35.8 MB (1.1.0: 40.6 MB).
- The package stores the system's `com.apple.provenance` attribute as AppleDouble entries, as the
  1.1.0 package does; the attribute cannot be removed on this system.
- The AAX Validator ran on the unsigned AAX of this build, not on the signed one. No host loaded the
  bundles: the narrower export lists are covered by the null test (VST3, CLAP, Audio Unit loaded by
  the port tool) and the AAX Validator only.
- OpenPluginSDK `247999b` changes the macOS editor (a pointer leaving the view is reported as a move
  to a point outside it). The editor's tests pass; nobody looked at the hover in a host.
- No Linux host loaded the plug-ins, and nobody has seen the Linux editor. The Linux build has no HQ
  Mode and no standalone.
