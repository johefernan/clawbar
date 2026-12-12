# Changelog

Notable changes to ClawBar are documented here.

## [Unreleased] - 2026-12-12

### Added

- Separate right-aligned brightness and audio buttons that expand/collapse their controls in place.
- Continuous brightness and volume sliders alongside color-coded low/high icon buttons with 5% adjustments per tap.
- Added an **×** button at the end of each expanded controller to collapse its menu without retapping the launcher.

### Changed

- Replaced the shared gear expander with individual brightness/audio toggles; tapping again collapses, and switching closes the previous controller to keep the row compact. Menus start collapsed.
- Settings now contains only **Brightness** and **Volume** visibility choices. Volume includes mute; the old independent mute preference is no longer used.
- Removed numeric percentage readouts and textual minus/plus buttons in favor of sun and speaker icons.

### Fixed

- Expanded menus now occupy a dedicated row without their launcher or status controls, avoiding the audio row being squeezed out. Explicit controller widths remove ambiguous custom-item sizing; **×** restores the main row. Target-Mac verification is pending.

- Replaced nonworking native popover launchers in the system-modal Touch Bar with presenter-owned button actions and in-place item updates. The parent bar and status/page items are preserved; hiding an expanded controller also collapses it.
- Added regression coverage for independent visibility, actual launcher action dispatch and repeated expand/collapse/switching, x close-button wiring and collapse, slider ranges/actions, icon-only buttons, and audio-only mute. Native compilation and physical Touch Bar behavior remain pending target-Mac verification.
