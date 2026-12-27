# ADR-008: Separate offline HQ component solver

Status: accepted for experimental development, 2026-10-17. The rule for a failed render was replaced on
2026-12-27, see below.

The owner requested a separate HQ mode resolving all nonlinear components, and explicitly prioritised a
full solve over real-time use. This does not change ADR-005: Digital remains a skin; HQ is a new independent,
session-persistent processing parameter, default off.

Use an optional shared ngspice component transient engine, with an isolated simulator per plugin instance.
Keep the existing Standard engine for playback; run HQ only under the host's non-realtime flag. Preserve
component states through host blocks and implement controls as live circuit controls. ~~A failed HQ render
must be visibly failed and muted, never silently rendered through Standard.~~ (No longer valid.)

Amended 2026-12-27, by the owner's decision, in place of the struck rule: when the solver fails, the export
goes on with Standard at 16x. So does an export with HQ on in a build without the solver. The editor's status
names what was used. In a VST3 that status is gone after the export where the host restarts the plug-in.

Include the reference audio nonlinear devices and finite amplifier macros. Solve the estimated transformer
flux law implicitly with the finite driver and feedback. Preserve the product's digital detector design.
Do not claim complete internal amplifier silicon, supply startup, measured hysteresis or hardware accuracy
for missing/estimated data. See ../HQ_MODE.md for scope, integration policy and outstanding validation.

For 1.0.0, the authored numerical runtime circuit is
`Source/Circuit/HQAudioCircuit.h`, which is not part of the public repository. Private research material is not a build input.
Official macOS packages include a universal shared solver and corresponding source notices.

Amended 2026-12-27, by the owner's decision: the Linux and Windows packages include the solver too, the same
ngspice version and options. It stays a separate file that the user can replace (LGPL parts); where a format is
a single file, as CLAP on these systems, it is in a folder beside it, not inside the plug-in. The Windows build has not been tested on real Windows yet.
