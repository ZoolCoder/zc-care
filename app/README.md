<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../.github/mark-dark.png">
    <img src="../.github/mark.png" alt="ZoolCoder" width="96">
  </picture>
</p>

<h1 align="center">ZC Care</h1>

ZC Care is the macOS app for [zc-care](../README.md). It
shows what the CLI would change, your Mac's vitals and outdated packages,
and opens the **Care window**, which cleans, protects and tunes the Mac.
Nothing changes until you approve it.

<p align="center">
  <img src="screenshots/care-smart.png" alt="ZC Care's Smart Care: cleanup, health, applications, performance and clutter in one scan" width="80%">
</p>

<p align="center">
  <img src="screenshots/panel-mac.png" alt="The panel's Mac tab: health, security checks, disk, memory, battery, CPU and Wi-Fi" width="32%">
  <img src="screenshots/panel-overview.png" alt="The panel's Overview tab: every target fully in place" width="32%">
  <img src="screenshots/panel-updates.png" alt="The panel's Updates tab: outdated formulae with Update and Update All" width="32%">
</p>

## Install

From the Homebrew tap. The app carries the `zc-care` CLI, and the cask
links it onto PATH:

```console
$ brew tap zoolcoder/zc-care https://github.com/zoolcoder/zc-care
$ brew trust zoolcoder/zc-care    # newer Homebrew loads a third-party tap only once you trust it
$ brew install --cask zc-care
```

The release build is signed ad hoc, so open it the first time with
Control-click, Open. To build it yourself instead:

ZC Care needs macOS 14 or later, Xcode or the Swift toolchain, and the
`zc-care` CLI. From the repository root:

```console
$ make app-install
installed ~/Applications/ZCCare.app; open it once, then tick Open at login
```

This builds `bin/app.noindex/ZCCare.app`, signs it ad hoc and copies it to
`~/Applications`. ZC Care appears in the Dock and the menu bar while running.

Click the Dock icon to bring back the same page after minimizing or closing
the main window. Use the yellow button to minimize, the green button for
full screen, or Option-click green to zoom. Closing the window leaves the
menu bar available. Quit ZC Care with ⌘Q.

A Finder-opened app gets no shell environment. ZC Care therefore:

- reads `PATH` from your login shell
- looks for `zc-care` on that `PATH`, then in `~/.local/bin` and
  `/opt/homebrew/bin`

If `ZC_CARE_CONFIG` is set, `make app-install` passes it to the app
once. Use *Choose Config…* in the panel to change it later.

## How it works

ZC Care does not reimplement zc-care. It runs the CLI and reads its
`-json` output. ZC Care is the one part that works on files itself:

```mermaid
flowchart LR
    subgraph app["ZCCare.app"]
        UI["ZC Care<br/>panel · ZC Care window<br/>SwiftUI + AppKit"]
        Core["ZCCareCore<br/>CLI JSON · scans · care plans<br/>tested, no UI"]
        UI --> Core
    end
    Core -->|"status · list · doctor -json"| CLI["zc-care CLI"]
    Core -->|"plan -out, then apply · remove"| CLI
    CLI --> Tools["brew · chezmoi · mise<br/>defaults · launchctl"]
    Core -->|"scan, then delete or Trash<br/>after you confirm"| Files["caches · logs · apps<br/>clutter · idle dependencies"]
    SB["SketchyBar · Raycast · scripts"] -->|"zccare:// URLs"| UI
```

| ZC Care shows | From |
|---|---|
| What each target has and misses | `zc-care status -json` |
| Outdated and undeclared items | `zc-care list -json` |
| Health findings | `zc-care doctor -json` |
| *Apply*, *Update* | `plan -out` (with `-upgrade` and `-only` for updates), then `apply` of that saved plan |
| *Uninstall* | `zc-care remove` |

Every change that touches the workstation goes through the CLI. The CLI's
checks therefore hold here too: plan before apply, verify after, and no
uninstall without a yes.

ZC Care's cleaning works on files directly. Each module scans first and
shows what it found. Nothing is removed until you press its button and
confirm:

```mermaid
flowchart LR
    I["Intro<br/>what the module does"] --> S["Scan<br/>reads only"]
    S --> R["Review<br/>sizes, paths, checkboxes"]
    R --> C{"Confirm?<br/>names what goes"}
    C -->|no| R
    C -->|yes| D["Delete caches<br/>Trash files and apps<br/>zc-care remove for casks"]
    D --> L["Activity log<br/>what was freed"]
```

## The panel

Click the menu bar mark or press ⌃⌥Z to open the panel. Live readings start
while the security checks run. Select **Mac Health** to review findings or
**Protection** to see which checks passed, need attention or were ignored.
The dashboard stays anchored while you switch cards. Details open beside it
on the side with more room, or in place with a Back button on narrow screens.
Click the selected card again or press Escape to close its details. Press Escape
again to dismiss the dashboard. Reduce Motion disables the transitions.

The action at the bottom of each inspector continues in the existing window.
Memory and CPU open **Performance → Processes** sorted by the selected
reading. Battery opens **Performance → Energy** for sleep and wake activity.
Network and Connected Devices open the Network and Displays panes in
System Settings. Mac Health, Protection and storage open Smart Care,
Protection and Cleanup without restarting a scan.

The Battery ring shows current charge. Maximum capacity shows how much
charge the battery can hold compared with when it was new. Storage uses
the startup disk's APFS volumes and SMART readings when available. Free
space excludes purgeable files, while the dashboard's available space
includes the amount macOS expects it can reclaim.

The paired graphs show the latest 30 readings of download and upload
rates on the current interface, or reads and writes across all drives.
Each graph scales to its own peak. Opening Network does not run a speed
test. Choose **Test Speed** to start one and **Cancel** to stop it.

CPU shows user and system activity alongside the idle percentage, uptime
and temperature. Memory shows app, wired, compressed and available memory.
Cached files count toward available memory. **Copy Readings** exports the
history of total CPU load or memory used as timestamped, tab-separated rows.

Select a row in **Top Consumers** to pause the list and see the process ID,
CPU and resident memory. **Resume** brings back the live rankings. The
graphs keep sampling while the list is paused. **Quit…** asks first and
appears only for eligible applications. The bottom link opens Performance
with the same sort order.

The ZC Care mark at the bottom left opens Smart Care, **All Features**, the
other panel pages, *Plan* and *Apply*. A dot means a page needs attention.
The gear offers Refresh (⌘R), Appearance, Settings (⌘,) and Quit (⌘Q).

| Page | Shows |
|---|---|
| Mac | Disk, memory, CPU, battery, network and sensors, the largest junk folders, and advice. |
| Overview | Each target with what is in place and missing, and *Apply* per target. |
| Updates | macOS updates from Software Update, with *Open Software Update*; outdated packages and runtimes, with *Update* per item and *Update All…*. |
| Health | `doctor` findings, with *Fix*, *Copy Fix* and *Ignore*. |
| Services | Homebrew services and launchd agents, with *Start*, *Run Now* and logs. |

The panel's settings turn on:

- notifications, including one when an app dragged to the Trash left files
  in the Library, which opens Leftovers
- vitals alerts, with a limit each: free disk space, memory pressure, CPU
  heat, battery capacity, the Trash's size, a Bluetooth device's battery
  and one app hogging the CPU or memory for ten minutes
- the ⌃⌥Z hotkey
- the weekly Smart Care scan
- opening at login

Select a monitor to open its details alongside the dashboard, or in place
on a narrow display. Select it again, click × or press ⌘[ to return.
In the floating panel Escape goes back one level, then closes the panel.
From the main app, **Menu Panel** returns to the dashboard.

- **Disk** shows available space, read and write rates, connected volumes
  and folders you can clear. *Free Up* opens the review without deleting files.
  **Open Cleanup** continues in the main app.
- **Memory** shows usage, pressure, swap, the busiest apps and a five-minute
  graph. The breakdown includes app, wired, compressed, cached and free memory.
  Select **Top Apps** to inspect processes. *Quit* asks for confirmation.
- **Battery** shows condition, charge cycles, power, sleep history and the
  apps keeping your Mac awake. It appears on Macs with a battery.
- **CPU** shows the last five minutes of load, sensor readings, the busiest
  apps and per-core load. *Copy Readings* copies the graph data.
- **Network** shows connection details, Wi-Fi quality, traffic by process
  and listening ports. *Test Speed* starts a network test using your connection.
  You can cancel it at the top of Network or switch cards while it runs.
- **Connected Devices** lists Bluetooth peripherals, displays and USB devices.

If [SketchyBar](https://github.com/FelixKratz/SketchyBar) is installed,
ZC Care sends it the count of open items for its `zccare` item.

## ZC Care

ZC Care follows macOS by default. Choose **Aurora** (dark), **Liquid Glass**
(light), or **System** from the ZoolCoder mark in the sidebar, the menu
panel’s gear under **Appearance**, or **Settings → General**. This changes
all ZC Care windows and the menu panel without changing macOS.

The glass halo during scans and refreshes plays locally. Turn on Reduce
Motion in macOS to keep it still. Progress reflects completed checks.

Smart Care runs eight checks in parallel. The five cards show what’s being
checked and display results as they arrive. Choose **Minimize** to keep the
scan running in the Dock or open another module and follow progress in the
sidebar. With Reduce Motion enabled, the cards update without moving.

The five cards keep their positions from scan to results. Click a card
with a chevron to inspect it. The checkmarks on Cleanup and Applications
select what to run. The combined selection appears beside **Review Changes**.
Protection opens health findings. Performance lists due tasks and startup
items. Each maintenance task has a separate confirmation. My Clutter
lets you search, sort, compare duplicate locations and reveal files in
Finder. Neither review adds anything to **Run…**.
**Review Changes** opens the first selected section. Choose a section
on the left and a group in the middle. The badge shows the selected
size. Check individual files or folders on the right, sort by name or
size, or use Search and select just the matches. The chevron beside a
file reveals its location and **Show in Finder**. Search changes which
rows are visible. The footer still counts the whole plan. **Deselect All**
clears every group and update. Control-click a file and choose **Select
Only This Item** to clear the rest and keep just that entry.
Choose individual package updates by version. ZC Care checks that the
plan contains exactly the selected package updates before asking to apply it.

**Done** and **Back** return to the overview with your choices intact.
**Run…** asks for confirmation separately for system junk, AI clutter
and the package plan. Cancel stops the remaining steps. A fresh Smart Care
scan leaves folders with individually selected entries unchecked so an
old selection can’t turn into a whole-folder cleanup.

After confirmation, Smart Care shows the active group and advances as
each group finishes. **View Log** lists the results and any skipped items.
**My Activity** leads to Put Back for recoverable items. Files moved to
Trash still occupy disk space. **Done** returns to the scan results.

In **Cleanup**, scan once and open **Review All Junk** or a category’s
**Review** button. Choose a group, then check individual files or folders.
A checked folder includes its contents. Nothing starts checked. Search with
⌘F, sort by size or name, and use **Show Selected** to see your choices
across categories. **Done** keeps the selection. **Rescan** clears it.

Each group has its own confirmation. The scan total excludes optional groups
and Trash. **Trash Bins** reveals selected items in Finder. Emptying all the
Trash is a separate action in **My Tools**.

In **Space Lens**, choose a location and click **Scan**. In size order, folders
with more than eight entries show the seven largest and a combined
**Other Items** bubble. Click that bubble or its list row to expand the
remaining entries, including hidden files. Search and name sorting show
individual rows. Press Return to open a single search result.

Small bubbles have a minimum size so they remain clickable. Compare the
byte counts for precision. A ≥ sign marks a partial reading.

The startup map includes both macOS and user data. It skips mounted volumes,
the duplicate Data path and media libraries. Snapshots and unreadable files
can make disk usage higher than the mapped total. If folder reads stall,
the startup map keeps completed measurements and flags partial sizes.
Press ⌘↑ to go up one level. Back and Forward restore the search and
highlight for each folder.

Double-click a bubble or use its row’s arrow to open a folder. Click a
breadcrumb, or press ⌘[ and ⌘] to go back and forward. Use ⌘F to search
the open folder. Double-clicking a file reveals it in Finder. Use **Growth**
to compare saved Home scans. **Disk Details** opens the volume and health
report.

Check eligible files and folders inside your home directory from any live
map. Use the checkbox in the list or on a bubble. The selection follows you
between folders. Selecting a folder includes its contents. System, hidden,
protected and partially read items stay browse-only.

In **Review Selection**, check the paths and uncheck anything you want to keep.
**Move to Trash** confirms the checked items together. Space Lens always uses
the macOS Trash, even if permanent deletion is enabled elsewhere. **View Log**
shows the outcome for each item. **Back to Map** returns to the same location.
A fresh scan clears the selection. Rescan a saved Home overview to see all
items and make selections.

![Space Lens with sample folder sizes](../docs/modules/ROOT/images/care-space-lens.png)

| Module | Does |
|---|---|
| Smart Care | Checks storage, system health, startup items, apps and updates. Choose **Review Changes** to edit selections, then **Done** to return to results. **Run…** opens the first confirmation. |
| Cleanup | Clears caches, logs, build output, npx packages and Mail downloads. Clears AI clutter: Claude Code temp files and old versions, and the caches and logs of Claude, Cursor, ChatGPT, Windsurf, Codex and Chrome DevTools MCP. Reviews Mail attachments and Trash contents. |
| Protection | Shows issues found and checks passed; FileVault, firewall, SIP and security responses beside Gatekeeper's verdict per app, background apps, extensions (Safari, Finder, Share, Quick Look, Spotlight, Notification Center, Action, Photos and system extensions, with host app, state, and a flag when the host app is gone or the developer unidentified), the privacy permissions apps hold (with Reset), Recent Items to clear, known Wi-Fi networks to forget, and each browser's history, cookies, cache, site data and saved tabs, cleared only while that browser is closed. |
| Performance | Manages login items and runs maintenance: free RAM, flush DNS, thin Time Machine snapshots, reindex Spotlight, verify the startup disk, reset Quick Look, clear font caches, clean Homebrew, Docker and simulators. Top processes by CPU or memory with *Quit* and *Force Quit*; ZC Care, system daemons and other users' processes cannot be quit. |
| Applications | Uninstalls an app with what it keeps in the Library, its files split into app, data, caches, settings and logs. *Adopt* replaces a hand-installed app in `/Applications` with its Homebrew cask. Finds leftovers of removed apps. *Updates* lists newer versions from each app's own update feed, Homebrew and the App Store. *Intel Only* lists apps that need Rosetta. Apps in `~/Applications` are listed too; a copy installed twice is flagged, and uninstalling it leaves the settings the other copy uses. Leftovers also lists installer package receipts and whether their files remain. |
| My Clutter | Finds large files, duplicates, similar images (Vision keeps the one with the most pixels), old downloads and installers. Large files filter by kind (videos, music, pictures, archives, installers, documents) and by not opened for a year. |
| Space Lens | Explore Home, the startup disk or a chosen folder with a size-sorted list and a bubble map. *Disk Details* shows hidden volumes, snapshots, purgeable space and the drive's health. |
| Cloud Cleanup | Lists the files cloud drives keep downloaded; *Remove Download* frees them and keeps them in the cloud. |
| Developer | Finds `node_modules` and virtualenvs of projects untouched for 90 days, and local models from Ollama, LM Studio and Hugging Face. Homebrew: unneeded dependencies with *Remove…* (never one the config declares), what `brew cleanup` would free, and `brew doctor` warnings. Simulator runtimes with *Delete* (permanent, Xcode downloads them again), and Android system images and AVDs with *Show in Finder*. |
| My Tools | Search the tool cards and bookmark favorites to keep them under **Saved** on this Mac. Gatekeeper Checks shows macOS app assessments. |
| My Activity | Shows Mac health, disk use, what ZC Care freed by kind, a tile each for protection, updates, maintenance and the startup drive, recommendations and recent runs. |

<p align="center">
  <img src="../docs/modules/ROOT/images/care-cleanup.png" alt="Cleanup: system junk and AI clutter" width="49%">
  <img src="screenshots/care-applications.png" alt="Applications: every app with its size, last use, Brewfile status, Adopt and Uninstall" width="49%">
</p>
<p align="center">
  <img src="screenshots/care-performance.png" alt="Performance: maintenance tasks and launch agents" width="49%">
  <img src="../docs/modules/ROOT/images/care-tools.png" alt="My Tools: every tool as a searchable card" width="49%">
</p>

Each module opens on an intro that says what it does, before anything is
scanned:

<p align="center">
  <img src="screenshots/care-protection.png" alt="Protection's intro: security settings, background items and application permissions" width="70%">
</p>

### Where things go

- **Deleted:** junk, caches and AI clutter. Each tool makes them again.
- **Moved to the Trash:** files, apps, leftovers, dependencies and models.
  You can put them back.
- **Uninstalled through `zc-care remove`:** Homebrew apps, so they
  also leave the Brewfile.
- **Admin tasks** ask for your password in a macOS dialog.

### What it never touches

- AI chats, settings and sessions: `~/.claude/projects`, `~/.codex/sessions`.
- The Claude Code version that `~/.local/bin/claude` runs.
- A Claude Code temp folder used in the last day.
- Caches of apps that are open.

ZC Care keeps its last scan in `~/Library/Caches/dev.zoolcoder.zccare` and its
activity log in `~/Library/Application Support/dev.zoolcoder.zccare`. Both are
outside what Cleanup clears.

### Permissions

- **Full Disk Access** lets Protection read privacy permissions and browser
  history and cookies. An ad hoc signed build is a new app to macOS, so each
  rebuild asks again; once access has worked, the main window says when it
  stops.
- **Finder automation** lets My Tools empty the Trash. It asks once.

## URLs

ZC Care registers the `zccare://` scheme, so scripts, SketchyBar and Raycast
can open it:

| URL | Opens |
|---|---|
| `zccare://panel` | Toggles the panel. |
| `zccare://panel/updates` | A panel tab. |
| `zccare://panel/overview/home` | A target in the Overview tab. |
| `zccare://panel/mac/disk` | A tile in the Mac tab. |
| `zccare://care` | The ZC Care window. |
| `zccare://care/cleanup` | A module, matched by the start of its name. |

```console
$ open zccare://care/developer
```

## Layout

```text
Package.swift        SwiftPM: ZCCareCore, ZC Care, ZCCareCoreTests
Sources/ZCCareCore/   the logic, no UI: CLI JSON, discovery, scans, care plans, activity log
Sources/ZCCare/       the SwiftUI and AppKit app: panel, Care window, hotkey, notifications
Tests/ZCCareCoreTests/ tests for ZCCareCore
Resources/           AppIcon.icns and MenuBarMark.pdf
screenshots/         the images in this README
icon/                mark.svg and make-icon.swift, which draws the icons
package.sh           builds the release binary and wraps it in an ad hoc signed .app
```

## Develop

From the repository root:

```console
$ make app-test      # swift test: the ZCCareCore tests
$ make app           # bin/app.noindex/ZCCare.app
$ make app-install   # copy it to ~/Applications
$ make app-icon      # redraw the icons from icon/mark.svg
```

Put logic in `ZCCareCore`; it is what the tests cover. Keep `ZCCare` to views
and AppKit glue.

A change that deletes or trashes files must:

- ask first, naming what it removes
- come with a test proving it leaves alone what it must keep

`zccare://` URLs open the installed app, so test them after
`make app-install`. CI builds and tests the app on a macOS runner.

More is in the manual's
[Menu bar app and ZC Care](https://zoolcoder.github.io/zc-care/app.html)
page.
