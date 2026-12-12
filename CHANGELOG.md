# Changelog

Notable changes to ClawBar are documented here.

## [Unreleased] - 2026-12-12

### Added

- Optional Touch Bar brightness and output-volume controls with color-coded low/high level buttons and 5% adjustments per tap.
- A far-right mute toggle and persistent Settings checkboxes to show or hide brightness, volume, and mute controls.
- A color-coded Touch Bar controller group, collapsed by default behind a right-aligned gear icon; expanding it reveals brightness, volume, and mute, with mute at the far right.

### Changed

- Simplified the Touch Bar Settings labels to **Brightness**, **Volume**, and **Mute**.
- Replaced sliders, then minus/plus buttons and percentage readouts, with compact low/high sun and speaker icon buttons.

### Fixed

- Removed whole-Touch-Bar dismissal/recreation from controller toggles and Settings changes, addressing the source of the transition blink. Added a short AppKit fade for expansion/collapse, respecting Reduce Motion, and invalidated stale collapse completions after rapid toggles or Settings changes. Target-Mac visual validation remains pending.

