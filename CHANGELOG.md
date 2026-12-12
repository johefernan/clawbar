# Changelog

Notable changes to ClawBar are documented here.

## [Unreleased] - 2026-12-12

### Added

- Separate right-aligned brightness and audio buttons, each opening its own native Touch Bar popover with a close button.
- Continuous brightness and volume sliders alongside color-coded low/high icon buttons with 5% adjustments per tap.
- Mute inside the audio popover, with a red muted state.

### Changed

- Replaced the shared gear expander and custom fade with native popovers; menus start collapsed and no longer use the old shared expansion preference.
- Settings now contains only **Brightness** and **Volume** visibility choices. Volume includes mute; the old independent mute preference is no longer used.
- Removed numeric percentage readouts and textual minus/plus buttons in favor of sun and speaker icons.

### Fixed

- Settings updates preserve the existing Touch Bar and status/page items. Hiding a controller dismisses its popover without dismissing/recreating the parent bar.
- Added regression coverage for independent visibility, native popover wiring, slider ranges/actions, icon-only buttons, and audio-only mute. Native compilation and physical Touch Bar behavior remain pending target-Mac verification.
