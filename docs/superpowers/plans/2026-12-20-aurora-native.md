# Aurora Native Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Carry Smart Care option 3 through the native ZC Care app.

**Architecture:** Share one set of materials, bundled glass artwork and controls. Keep the selection policy testable in ZCCareCore and coordinate the existing confirmations in Care.

**Tech Stack:** Swift 6, SwiftUI, AppKit, SwiftPM.

**Spec:** [Approved design](../specs/2026-12-20-aurora-native-design.md)

## Global Constraints

- macOS 14+, 1000 × 660 default, 900 × 660 minimum, 430 pt panel.
- Retain confirmations, shortcuts, package identity, system dialogs and supported workflows.
- Use local assets with symbol fallbacks. Exercise changes with synthetic data only.

## Review Focus

- Excluded or unavailable groups cannot run.
- Stale selections and cancelled stages stop further work.
- Package counts exclude feed-only updates.
- A signed bundle launches with all artwork outside the build directory.
- Long values, warning banners and reduced transparency keep controls usable.

### Task 1: Smart Care selection and confirmations

**Files:** `app/Sources/ZCCareCore/SmartSelection.swift`, `app/Tests/ZCCareCoreTests/SmartSelectionTests.swift`, `app/Sources/ZCCare/Care.swift`.

**Interfaces:** SmartSelection records exclusions. Its ordered stages consume eligible system junk, AI clutter and package identifiers. Care owns window state and responds to each stage outcome.

- [ ] Test combinations, changed items, unknown updates, failed and cancelled operations with `swift test --package-path app --filter SmartSelectionTests`. Expect missing symbols, then passing assertions.
- [ ] Derive work from the current snapshot, filtering unavailable stages. Confirm in order. Only successful stages may advance. Wait for completion sheets and preserve existing prompts.
- [ ] Build the app, rerun the selection tests and commit the review changes.

### Task 2: Visual system and Mac surfaces

**Files:** `app/Package.swift`, `app/package.sh`, `app/Sources/ZCCare/{Artwork,Theme,CareView,CareSmartCare,CareComponents,PanelView,SettingsView,WelcomeView,SetupView,AppPickerView,CareSheets}.swift`, module views and artwork resources.

**Interfaces:** Module artwork and shared surfaces read the selected module and accessibility environment. SmartCareView binds to Care's selection, busy state and review actions.

- [ ] Compare the old screens with the approved composition. Check for missing artwork in the existing package. Add transparent module art, resource loading and packaging.
- [ ] Replace the shell, sidebar, module introductions, controls and results grid. Preserve existing actions in the detail views, panel hosts, settings, setup and sheets.
- [ ] Verify a signed release with `app/package.sh`, inspect the resource bundle and run `swift test --package-path app`. Expect all tests to pass.
- [ ] Inspect native renders including minimum width and accessibility variants. Correct clipping, review the diff and commit scoped changes.
