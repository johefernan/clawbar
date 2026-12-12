# Changelog

Notable changes to ClawBar are documented here.

## [Unreleased] - 2026-12-12

### Added

- Separate right-aligned brightness and audio buttons that expand/collapse their controls in place.
- Continuous brightness and volume sliders alongside color-coded low/high icon buttons with 5% adjustments per tap.
- Added an **×** button at the end of each expanded controller to collapse its menu without retapping the launcher.

### Changed

- The ClawBar Touch Bar button returns to the startup overview instead of duplicating Status; Status and Host keep their dedicated views.

- Replaced the shared gear expander with individual brightness/audio toggles; tapping again collapses, and switching closes the previous controller to keep the row compact. Menus start collapsed.
- Settings now contains only **Brightness** and **Volume** visibility choices. Volume includes mute; the old independent mute preference is no longer used.
- Removed numeric percentage readouts and textual minus/plus buttons in favor of sun and speaker icons.

### Fixed

- Menu metrics now use darker adaptive accents in light mode and retain bright accents in dark mode; informational rows no longer use disabled-item dimming. Reopening the menu refreshes appearance-dependent content. Touch Bar colors are unchanged.

- Expanded menus preserve the OpenClaw panel and remain right-aligned. Only the two main controller launcher buttons are hidden while expanded; **×** restores them. Explicit controller widths avoid ambiguous custom-item sizing. Target-Mac visual verification is pending.

- Replaced nonworking native popover launchers in the system-modal Touch Bar with presenter-owned button actions and in-place item updates. The parent bar and status/page items are preserved; hiding an expanded controller also collapses it.
- Added regression coverage for independent visibility, actual launcher action dispatch and repeated expand/collapse/switching, x close-button wiring and collapse, slider ranges/actions, icon-only buttons, and audio-only mute. Native compilation and physical Touch Bar behavior remain pending target-Mac verification.
