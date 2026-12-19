# Aurora Native for ZC Care

**Design review · 20 December 2026**

The chosen visual reference is Smart Care option 3. The details below propose how to apply it across the Mac app. The numbers in the picture are examples.

![Approved visual direction with two selected actions above three inspection tiles](aurora-native-smart-care.png)

## Intent

When a developer opens ZC Care, they should see how much space they could recover, what they could update and exactly what needs their permission. Give each destination the visual character of the selected mockup, especially the dimensional glass artwork, illuminated edges and gradients. Let detailed work feel familiar to a Mac user who handles long lists of packages, files and settings.

### Approaches

| Smart Care concept | Strength | Tradeoff |
| --- | --- | --- |
| Large glass Z and one dominant number | Strong brand and instant storage readout | Package updates and task selection are less visible. |
| Light grouped checklist | Familiar, efficient selection | Gives the glass objects and module colors less room. |
| **Selected · two large tiles above three small tiles** | Distinguishes selected actions from findings, with the closest visual match to the requested CleanMyMac experience | Requires careful spacing and artwork at small window sizes. |

## The window

Keep the native macOS 14+ SwiftUI and AppKit app. At 1000 × 660 points, use about 196 points for the sidebar, 20–24 for content margins and 12–14 for gutters. Keep the existing 900 × 660 minimum. Preserve real window controls, dragging, resizing, remembered size and keyboard focus.

Use a dark indigo base with a broad plum light in the upper right and a softer blue reflection along the bottom. Carry the light behind the translucent sidebar. Tint the light by module. Keep it restrained beneath dense text. Use one background per window, with static highlights and fine, continuous edges on cards. Keep the content still when idle.

The sidebar has the folded blue Z and ZC Care wordmark, crisp monochrome SF Symbols, a lavender selection, and separators before Developer and the bottom utilities. Follow the picture's grouping. Preserve the twelve destinations in order, ⌘1–9 including Developer, URL routes, Menu Panel and Settings. Move routine counts into module summaries and sidebar help and accessibility labels. Keep critical warnings visible. Retain the monochrome status item for the macOS menu bar.

Use the system font. Start at 34–38 pt for the main verdict, 40–46 for the two quantities, 18–21 for secondary results, 15–17 for tile labels and 13–14 for rows. Use tabular numerals for changing values. Reserve a pale lavender capsule with dark text for the primary action. Keep secondary controls understated with readable labels and a visible focus ring. Use explicit destructive labels and separate Cancel controls.

## Smart Care

1. **Opening and scanning.** Preserve automatic refresh, cached results and direct navigation. Present a compact Smart Care title and Rescan at top right. During a scan, keep the grid stable, mark pending tiles as checking and label previous results as stale. Use actual completion state, with no invented percentage. Block duplicate scans and review while results are changing.
2. **Ready for review.** Two equal-width cards show a mint glass bin and a blue stack with an up arrow. Crop the art at the trailing edge, leaving a protected text area. Show Cleanup using the existing non-overlapping junk and additional AI total. Show Package updates using the outdated package list that the upgrade plan handles. Additional app feed updates stay in Applications. Use the system locale for values.
3. **Selection.** Make each large card a keyboard-accessible toggle with a visible checkmark and a spoken label, amount and selected state. Initially select only available, actionable groups after a completed scan. A manual rescan preserves explicit exclusions for this window session. Zero, unknown and failed groups cannot be selected. Keep detailed access through the sidebar. Show the reason for unknown results and offer the existing recovery action where appropriate.
4. **Inspection.** Three quieter tiles show a rose shield for Health, amber bolt for Performance and aqua folder for My Clutter. Use chevrons. Open the full Health findings with existing Fix actions, Performance and My Clutter respectively. Reuse the panel's health content in a Care sheet so all findings are reachable. Preserve access to due tune-ups in Performance. These three tiles never join the selected work.
5. **Review Changes.** Center the capsule above “Nothing changes until you confirm.” Show the current Trash or permanent deletion policy when cleanup is selected. The button starts the existing detailed confirmations for the selected groups only, in order of system junk, additional AI clutter and package plan. Skip empty stages. Stop the sequence on cancellation, failure or a stale selection. Never treat a dismissal as approval. Finish or dismiss a result sheet before advancing. Prevent reentry throughout. Reuse the existing checks, plan preview, removal rules and Put Back eligibility.
6. **Other states.** With no selection, disable review and explain how to select a task. With nothing actionable, lead with “No cleanup or package updates needed” and retain independent findings. Distinguish missing access, setup failures and incomplete scans from an all-clear result. After changes, report actual outcomes and skipped items, refresh affected figures and link to My Activity where recovery is available.

At minimum size, shrink artwork first, then reduce gaps. Allow long labels to wrap. If a permission banner or larger type consumes the remaining space, scroll the content with a reachable action area. Toasts must never cover the primary action.

Keep the two choices in the Care window while switching modules. Capture the choices when review begins and recheck availability before each stage. If the eligible items change materially, return to refreshed results for a new review. Changes caused by a completed stage should be reflected in the next preview. An interrupted sequence keeps previously confirmed work and reports where it stopped. No stage may assume success from a function returning without a result.

## Artwork and materials

Use original ZC Care objects with a common upper-left light source, thick translucent edges, a clear silhouette and subtle contact reflections. The green bin, blue update stack, rose shield, amber bolt and cyan folder in the reference set the standard. Reuse each object at hero and summary scales. Keep native file and application icons and simple symbols for small controls. The reference screenshot guides composition only. Render all labels, values and actions as live controls.

Bundle locally rendered artwork with transparency and Retina resolution. Verify resource lookup in both the Swift package and the packaged app, including the explicit resource copy in `app/package.sh`. Retain a symbol fallback. Use the Z inside the interface. Keep the installed app icon, bundle identity and menu bar template asset unchanged in this pass.

## Across the app

Introductions pair a large object with a title, short explanation, actual scan scope and primary action. Show introductions only when the existing flow calls for them. Results bring the object into the header or summary. Tables and inspectors use quieter surfaces with aligned values, native selection and restrained dividers. Keep existing filtering, sorting, shortcuts, bulk actions, right-click menus and disclosure behavior.

| Destination | Visual treatment and priority |
| --- | --- |
| Cleanup | Mint bin. Keep separate System Junk and AI Clutter totals, category drill-down, exclusions and destination-aware review. |
| Protection | Rose shield. Show check status and distinguish unchecked, failed and passing results in text. Preserve privacy and permission controls. |
| Performance | Amber bolt. Lead with due maintenance. Keep the full task list, login items, processes, authentication notes and quit prompts available. |
| Applications | Blue stack. Keep search and filters, real app icons, Brewfile status and aligned sizes. Distinguish app and package counts. |
| My Clutter | Aqua folder. Give duplicate groups and the retained copy prominence. Keep paths, previews and per-file actions readable. |
| Space Lens | Violet lens. Carry the accent into the existing interactive map. Keep scope, stop control, partial results and estimates of recoverable space clear. |
| Cloud Cleanup | Sky-blue cloud. Explain local versus remote copies before any action and preserve provider-specific states. |
| Developer | Cyan layered blocks. Separate disposable build output from active projects. Preserve simulator, container and tool-specific controls. |
| My Workstation | Teal display. Distinguish declared coverage, missing targets and additional installs. Keep the configuration preview accessible. |
| My Tools | Lavender toolkit. Searchable adaptive gallery with smaller glass art, consistent action placement and explicit action verbs. |
| My Activity | Blue history dial. Keep totals, recommendations and recent activity distinct. Make Put Back easy to find for eligible entries. |

### Other windows

- **Menu bar and floating panel.** Share the same compact palette, dividers and icon family at the existing 430 pt width. Preserve Mac, Overview, Updates, Health and Services, detail pages, keyboard access, dismissal and sampling behavior. Avoid large artwork behind live graphs.
- **Welcome, Setup and Choose Apps.** Carry the Z and gradient through headers. Keep profile, security, identity and installation steps intact with clearly labeled choices and pinned navigation.
- **Settings.** Keep the native system appearance and form controls. Tie the sections together with small matching module icons, typography and spacing. Preserve every setting, permission explanation and destructive confirmation.
- **Review, quit, completion, errors and alerts.** Use small contextual artwork and quiet surfaces. Keep paths, affected items, totals, consequences and explicit verbs readable. Retain native alerts and OS-owned authorization dialogs. Screen Cleaning Mode remains black with visible exit instructions.

## Acceptance

- Compare a representative results state with the reference at 1000 × 660, 900 × 660 and a larger window. Verify the two-plus-three hierarchy, illumination, icon silhouettes and spacing. Inspect all twelve destinations, both panel hosts, onboarding, settings, sheets and alerts. Use synthetic fixtures for destructive paths.
- Exercise keyboard navigation, VoiceOver names and states, Reduce Motion, Reduce Transparency and Increase Contrast. Provide solid materials and static transitions when requested. Never communicate selection, danger or health by color alone.
- Verify every combination of eligible and selected groups, cancellation at each stage, partial failure, missing configuration, stale data, long localized values and permission loss. Verify that unchecked groups never run and that the package count excludes unrelated app updates.
- Build and test the Swift package and check artwork inside a packaged app. Preserve the CLI, scanner behavior, schedules, stored configuration and deletion policies. No external service or OS upgrade is required.

The builder may tune color stops, icon rendering, responsive spacing and view boundaries to match the reference and satisfy these checks. The selected visual hierarchy, user control over changes and existing feature access are fixed.
