# Changelog

Notable changes, newest first. Versions follow [semver](https://semver.org);
before 1.0 a minor bump may change the config format, and any that does says so
here with what to edit.

## Unreleased

### zc-care

- The doctor's shell history check also works where no atuin session is set,
  such as a scheduled job, where it used to fail without reading atuin's
  history. An atuin that lists no commands now counts as a failed check.

## v0.6.0 — 2026-12-22

A ZC Care release: a redesigned menu bar panel and themes, Smart Care that
runs only the work you check, Space Lens that moves a selection to the Trash
and puts it back, and new ways to free space. The zc-care CLI is unchanged
apart from the Go toolchain.

### zc-care

- Built with Go 1.26.12.

### ZC Care

- Two themes, Aurora (dark) and Liquid Glass (light), apply across the app;
  System follows macOS. Scan screens are illustrated.
- The menu bar dashboard stays anchored and opens detail panels with
  *Back to This Mac*. Its inspectors show battery, storage and drive health
  from SMART, CPU user and system time, and Top Consumers, which you can
  pause and resume, with a confirmation before *Quit…*. They open
  Performance → Processes or Energy.
- Smart Care: inspect each card, check the work you want, then *Review
  Changes* and *Run…*. Only the checked work runs, and cancelling stops it.
- The Cleanup Manager reviews each item, searches with ⌘F and can show only
  the selected items.
- Space Lens draws a bubble map with an *Other Items* group. A selection
  follows you between folders; *Review Selection* moves it to the Trash and
  *View Log* shows what moved. Put Back from My Activity or Finder updates
  the live map. A folder whose files are partly APFS clones shows what
  deleting it frees at least ("frees X+"). Space Lens walks folders itself
  instead of running `du`, and a scan stops after 15 minutes. *Startup Disk*
  is now *Disk Details*.
- New cleanups: temp folders in `/tmp` and go-build folders left by runs
  that are done; build output of projects idle for 14 days (Flutter, Gradle,
  Cargo); old Go toolchains and Playwright and Puppeteer browsers; apps
  installed more than once; and junk Launch Services registrations.
- Identical files in `node_modules` can be shared as APFS clones of one
  copy.
- A daily task caps Docker's build cache at 10 GB, pruning the oldest first.
- The low-space alert warns under 30 GB or a share of the disk you set
  (10% by default), names the folders that grew most since the last Space
  Lens scan, and opens Space Lens.
- Scans walk folders in parallel and cache sizes. Git runs sandboxed.
- AI clutter that vanished, came back into use or is ignored is no longer
  counted as a failed removal.
- Space Lens checks an item from home with no link followed on its path.
  Should a folder on that path still be swapped for a link during the move,
  it keeps no Put Back record of the item that went instead, logs it as a
  failure, names it and stops the run.

## v0.5.1 — 2026-12-09

toolshell v0.5.0. The MCP server's plan checks, audit log and output
cleaning now come from toolshell instead of wrappers around it.

### zc-care

- MCP: a `plan_id` is random rather than derived from the plan, and plan
  files older than a day are removed. The server refuses a plans folder that
  others can open; zc-care has always made it 0700. A stale plan says "call
  the plan tool again".
- MCP: `mcp-audit.jsonl` keeps one line per tool call, naming the tool and
  its input as JSON, where it held the command line of each run. A call the
  server refuses, such as one whose input holds a line break or a control
  character, is now refused and logged too.
- MCP: a second apply of a plan that is still running says the plan "is
  being applied already" rather than "already applied or running", and an
  apply error from a saved plan names its `plan_id`. The `history` resource
  and tool output come back as zc-care printed them when there is nothing
  to clean, no longer re-indented.
- A second Ctrl-C ends `plan`, `apply`, `status`, `list`, `capture`,
  `doctor`, `export`, `diff`, `undo` and `init -from-mac` at once; the first
  still stops an apply between actions. The second one is no longer held
  back while an interrupted apply writes its journal, so pressing it then
  can leave the actions that ran out of `history` and `undo`.
- Text from outside zc-care keeps the zero-width joiner and non-joiner,
  which Persian words and emoji need, and now also drops the other default
  ignorable characters, which draw nothing.
- Manifests, saved plans and the other files zc-care replaces are synced to
  disk before the rename. A path that is a symlink to a missing file is
  refused instead of being replaced by a regular file.
- Built with Go 1.26.11, which fixes a crash in the net/http HTTP/1 server
  (GO-2026-6859).

## v0.5.0 — 2026-11-25

Keeps the disk from filling: Docker cleanup that reaches Colima, two new disk alerts, and a floor under every removal.

### ZC Care

- A second disk warning comes when less than 5 GB is free, every half hour
  while it lasts, and opens Developer. The first one, at the limit in
  Settings, comes once in six hours and was easy to miss.
- Docker cleanup works again, and works with Colima and OrbStack. ZC Care put
  `--context` after the subcommand, which Docker refuses, and only ever named
  Docker Desktop's context, so Developer showed no Docker usage and every
  prune failed. It now uses the context in use when that is a local socket.
- Prune Docker also removes the stopped containers Testcontainers leaves
  behind and the unnamed volumes no container uses. Other stopped containers
  and named volumes stay. With Colima, a prune then runs `fstrim` in the VM,
  so the space it freed comes back to macOS.
- Developer lists Old Rust Builds: build-script output more than a week old,
  which Cargo never removes, a row for each project. Each package keeps its
  newest, compiled crates stay, and nothing goes while Cargo is building.
- A warning comes when the disk loses 10 GB within an hour, whatever is still free, so a runaway build is caught
  before the disk is full.
- Developer lists the largest dependency and build folders of projects in use, to see where the space went; it does
  not remove them. The Docker section shows what Colima's disk takes on the Mac.
- Settings can let routine maintenance run by itself when it is due: Homebrew cleanup, Docker prune and Open
  With repair. It is off until turned on, and waits for mains power like the weekly scan.
- Prune Docker leaves networks made within the hour, so it cannot take one from a compose run that is starting.
- No cleanup can remove a folder everything else lives in. The top of the
  disk, of a volume and of a home folder, Documents, Desktop, Library and their
  like, `~/Library/Caches` and its neighbours and the system's own folders are
  refused at the last step, whatever a scan listed, also when a link in the
  path leads to one. Only Space Lens had such a check before.

## v0.4.2 — 2026-10-31

A crash fix, so upgrade: ZC Care quit soon after it opened.

### ZC Care

- ZC Care no longer quits soon after it opens. Reading app sizes handed its
  results back on the wrong thread, and macOS ended the app. That reached the
  scan that starts when the window opens, Applications, Protection and app
  updates, in every version since v0.3.0. Protection's Gatekeeper results were
  written from the wrong thread the same way, without a crash to show for it.

## v0.4.1 — 2026-10-31

An audit and hardening release. On macOS 27, File Sharing, Remote Login and
Screen Sharing passed in v0.4.0 without looking, so upgrade. Reads that never
answer can no longer hang a command, and nothing printed from outside steers
the terminal. A check, config or target that cannot be read no longer reads as
all clear, and removals stop rather than guess. Applications is redesigned.

### zc-care

- A read that never answers no longer holds the whole command: each program
  asked for its output gets two minutes, is stopped along with what it
  started, and its target reports `did not finish in 2m0s`. `mas` stuck on
  Spotlight used to hang `status`, `list` and `doctor` for ever. Ctrl-C now
  also stops `doctor`'s checks.
- A word a command does not take is refused. Flag parsing stops at the first
  one, so `undo 3 -plan` used to drop `-plan` and revert for real.
- Nothing printed from outside steers the terminal: `list`, `status`,
  `history`, `undo`, `diff`, apply's progress and error lines drop escape
  sequences, bidi overrides and invisible characters, and a line break cannot
  forge a row. MCP resources are cleaned like tool output.
- A saved plan with more data after it is refused.
- `undo -plan` says which file the undo will refuse because it changed since
  the apply, instead of leaving that to the run.
- An undo preview no longer waits on a pipe at a recorded path, and no longer
  loads a whole file to compare it: only regular files are read, in pieces.
- `plan -json`, `undo -json` and the other JSON output spell out every
  character that steers a terminal, so printing it is safe and decoding it
  still gives the value.
- File Sharing, Remote Login and Screen Sharing could pass without looking. On
  macOS 27, `netstat` run by a program Apple did not sign exits 0 and lists no
  connections, which read as nothing listening. The checks now read `nettop` as
  well, count a server either one shows, and report that they could not read the
  answer if neither shows any.
- The sharing and listener checks count `fe80::1` on `lo0` as loopback, in the
  form each tool prints it: `fe80::1%lo0` and `fe80:1::1`. macOS gives the
  loopback interface that address too, and a server on it is reachable from
  this machine only.

### ZC Care

- Release notes links, like feeds and downloads, go to public hosts only. More
  private ranges count as private: 192.0.0/24, 6to4 and NAT64 forms, and a
  written 198.18/15, while a name a proxy answers in that range still works.
  Octal addresses such as `0177.0.0.1` are refused too.
- The activity log, the saved scans and the last change's log are readable by
  you alone, and are replaced rather than followed if one became a link.
- Two removals can no longer overlap: each asks again whether something is
  running once you answer its question.
- Duplicates skip hard links, which free nothing, and tell large files apart
  by their first megabyte before reading them whole. A file that cannot be
  read to the end is not called a duplicate.
- *Keep Oldest* is now *Keep One*. When one copy has hard links elsewhere it is
  the copy kept, since removing it would free nothing. Before removing, each
  copy must still be a regular file of its own: a path that became a link, or
  that now leads to the kept file, stays, and nothing goes if the kept file
  left during the compare. A folder that became a link since the scan, and a
  copy opened or edited during the compare or while you decided, stop it too.
  A removed copy also leaves Large Files at once.
- A removal stops when `lsof` cannot say which files are in use, instead of
  taking that as none.
- Cleanup's Trash row shows no size when it cannot read the Trash, instead of
  Zero KB.
- Cleanup no longer offers `~/.gemini/tmp`: Gemini CLI saves chats and
  checkpoints there.
- Applications has sortable Size and Last Used columns, search in the header
  and quiet rows: *Uninstall* shows on hover. A subtitle states where an app
  came from, and an app with no use date says why when you point at it.
- Every Updates count agrees: the filter bar, the list's title, the sidebar,
  Smart Care and Activity all include formulae and runtimes. With only those
  waiting, the list says the Update button installs them. A tapped cask with
  its own update feed counts once, and a cask Homebrew just updated does not
  come back as a feed row.
- Space Lens has *Stop*, and quitting stops a scan in progress.
- ⌘F goes to the search field on Applications, My Tools and My Workstation.
- With Spotlight indexing off, My Clutter says it could not check for large
  files, duplicates and similar images instead of reporting none, and still
  says so after a restart.
- Smart Care's cleanup figure counts AI clutter too, Protection's tile leaves
  out checks you chose to ignore, and *Manage* opens the Updates filter only
  when there are updates. Sidebar rows keep their height, and the window stops
  at 660 points, where Settings and Smart Care's *Run* still fit.
- VoiceOver names every checkbox, switch and segmented control, and can expand
  a My Workstation target.
- A config or manifest that cannot be read no longer reads as all clear. My
  Workstation drops its 0% and *All Clear* cards and says the inventory could
  not be read instead of *Reading your config…* for ever, while the applied log
  still shows. A target that `list` cannot read now counts as an error, so the
  targets that could be read stay and Smart Care, Applications, My Activity and
  the panel stop saying *Up to date*.
- Removing unneeded Homebrew formulae stops when a target cannot be read.
  An unreadable Brewfile used to look like one that declares nothing, so a
  formula it names could be offered for removal. For the same reason
  Applications stops offering Adopt and stops listing apps as not in the
  Brewfile, My Workstation hides *Not in Your Config*, and the uninstall dialog
  warns that the next apply may bring the app back.
- A target that stays unreadable no longer silences every notification. Each
  part now waits only on its own read, so findings and drift keep arriving, and
  the icon counts one failure once.
- When the doctor cannot run, nothing claims this Mac is healthy. The security
  card used to show a green *Protected* over `0 of 0 security checks pass`, with
  the grade at *Excellent* and Setup saying every check passes. The card, the
  Health tab, Setup and Smart Care now say the checks were not read, Setup
  offers to try again, the grade drops a step, and it is listed among the
  recommendations. A single check that could not be read is no longer counted
  as one to fix or as a pass: the Mac tab says how many went unread and Setup
  draws it in gray. Updates that could not be checked no longer end in *Your Mac
  is in great shape* either.

## v0.4.0 — 2026-10-30

The app grows into a full Mac care tool: a menu panel with live readings,
alerts, Sensors, Battery, Network and Devices details, privacy
traces and security settings in Protection, an app updater, Startup Disk and
installer receipts, and a hardening pass over every removal and Put Back.
Plans that overwrite outside edits or run scripts now ask first.

### ZC Care

- Protection opens on three numbers, issues found, checks passed and when it
  last checked, and its *Security Settings* read FileVault, the firewall,
  System Integrity Protection and automatic security responses beside
  Gatekeeper, each On or Off in words. One that is off has *Turn On…*, which
  opens its System Settings pane.
- Protection clears *Recent Items*: the Apple menu's recent applications,
  documents, servers and hosts, and each app's Open Recent, list by list or
  all at once. Favorites and the Finder sidebar are never touched.
- Protection lists the *Known Wi-Fi Networks* this Mac joins on its own, with
  *Forget…*, which asks for your password. A network counts as forgotten
  only once it is gone from the list read again.
- A privacy permission an app holds has *Reset*, through `tccutil`: the app
  asks again next time. A reset counts only once the permission is gone when
  read again. Eight more services are listed, such as Bluetooth, Reminders
  and App Management.
- Browser Privacy offers *Site Data*, each site's IndexedDB storage in
  Chromium browsers and Firefox's per-site storage, and *Saved Tabs*.
  Extensions' storage stays; Local Storage holds sites and extensions in one
  database, so it is not offered. Vivaldi's sessions are left alone, since
  its named sessions live there too.
- The window is navy in every module, with the module's colour as a faint
  light, and status in words as well as colour. Smart Care says under its
  button that nothing changes until you confirm. Applications has a search
  field, counts on its filters and checkboxes: *Uninstall N…* goes app by
  app, each asking, and No stops the rest. Performance has segments to show
  one section alone.
- Performance can *Verify Startup Disk*, a read-only `diskutil verifyVolume`
  that needs no password; repairs stay with Disk Utility's First Aid.
- Applications has an *Updates* segment: apps with a newer version from
  their own Sparkle update feed, beside the Homebrew and App Store updates
  zc-care reads. Each row shows installed and available version, size,
  release date, where it comes from, a *What's New* disclosure and *Open to
  Update* or *Update*; a release that needs a newer macOS says so. Feeds
  are read only on *Check Now*, since each vendor's server learns the app is
  installed: https only, never this Mac or the local network, at most 5 MB,
  beta channels skipped. My Tools' *App Updater* opens it.
- Space Lens has a *Startup Disk* view: the APFS container's volumes,
  including the ones Finder hides (System, VM, Preboot, Recovery), the space
  snapshots and metadata take, what macOS frees on its own (purgeable space
  and local Time Machine snapshots, with *Thin…*), and the drive's health
  from `diskutil`: SMART status, wear, spare blocks, temperature, power-on
  hours, data written and media errors. A failing or worn drive becomes a
  Smart Care recommendation to back up.
- Developer has a *Homebrew* section: formulae nothing depends on any more
  (from `brew autoremove --dry-run`, never one your config declares) with
  *Remove…*, what `brew cleanup` would free with *Clean Up…*, and each
  `brew doctor` warning, expandable. Reading uses dry runs only, with
  Homebrew's auto-update off.
- Applications has an *Intel Only* filter: apps whose code needs Rosetta,
  read from each app's executable.
- The Simulator Runtimes and Android sections in Developer load again;
  they never started while empty.
- My Clutter's large files filter by kind and by *Not opened for a year*,
  and each shows when it was last opened.
- My Activity has a tile each for protection, updates, maintenance and the
  startup drive, each opening its view; recommendations open the view they
  name. The weekly scan notifies when the startup drive is failing.
- The panel opens on the Mac page with the health grade on top, as
  CleanMyMac's menu does; the other pages, *Plan* and *Apply* moved to a
  menu at its foot, which shows a dot when a page holds something to do,
  beside a refresh button (⌘R) and a Smart Care button.
- Applications lists apps in `~/Applications` too and flags an app
  installed twice; uninstalling one copy keeps the settings the other uses.
  Smart Care recommends removing the extra copy.
- Applications' Leftovers lists installer package receipts outside Apple's
  and whether their files are still there.
- A notification says when an app dragged to the Trash left more than 1 MB
  in the Library; clicking it opens Leftovers, which lists that app even
  when its vendor has another app installed. An app missing for one check
  only, as an updater swaps it, stays quiet. Settings turns it off.
- Leftovers lists what an app in the Trash left before the Trash is
  emptied.
- The panel's CPU and memory graphs have *Copy Readings*, which copies
  each reading with its time as rows that paste into a spreadsheet.
- An app's files in Applications open on where its space goes: the app,
  its data, caches, settings and logs, largest first.
- The panel's Network detail names the proxies in use (HTTP, HTTPS, SOCKS,
  FTP, automatic configuration or discovery) and the VPNs up beside the main
  connection.
- The panel's Network detail shows the Wi-Fi link: signal and noise with
  a quality word, standard, channel, transmit rate and security, warning
  on an open, WEP or WPA network.
- The panel's Battery detail shows when the Mac last slept and woke and
  why, how often it woke briefly for upkeep over the past day, and how much
  battery it used asleep, from the power management log.
- The panel's Devices tile opens a detail with the displays in use,
  external ones marked, their pixels and refresh rate, and what is plugged
  into the USB ports, hubs included.
- The panel's Network detail lists the five processes moving the most
  data, with how fast each receives and sends, measured with nettop while
  the detail is open; the first rates take about ten seconds.
- The panel's Battery detail lists what keeps the Mac or its screen
  awake, from the power assertions, with the process caffeinate runs for and
  how long, and *Quit* for an app.
- The panel's Battery detail lists the apps using the most CPU, a large
  share of battery drain, with *Quit*.
- The panel's Network detail lists the user's apps waiting for
  connections, with the port and whether other devices can try to connect.
- The panel's CPU and Memory details graph load and memory used over the
  last five minutes, with the peak.
- The panel's network tile opens a Network detail with the connection's
  service, addresses, router and DNS, and the speed test.
- The panel's Disk detail shows how fast the drives read and write.
- The panel's CPU detail shows each kind of core, super, performance and efficiency, with
  their load and clock, and a bar for each core, when macmon is installed.
- The panel's Memory detail splits what is used into app memory, wired,
  compressed and cached files, with a bar, what is free and the swap in
  use, which it marks while memory is under pressure.
- The panel's *Free Up* on Disk lists connected drives, disk images and
  network shares with their free space and an Eject button; the Disk
  tile counts them.
- The panel's Battery tile opens *Details*: condition, maximum capacity,
  charge cycles, temperature, time left or to full and the charger's
  watts, with *Battery Settings*. The battery notification opens it.
- The CPU tile's *Top Apps* starts with the sensors macmon reads: GPU
  temperature and load, each fan against its top speed, and the power
  the CPU, the GPU and the whole Mac draw.
- Vitals alerts warn once a day when the Trash holds more than a limit
  Settings sets, 5 GB at first; the notification opens Cleanup. Limits
  saved by an older version are kept.
- Vitals alerts warn when a connected Bluetooth device's battery falls to
  a limit, 20 % at first, at most every six hours per device.
- Vitals alerts warn when one app keeps a core busy (100 % at first) or
  holds a lot of memory (8 GB at first) for ten minutes, at most every
  three hours per app; the notification opens the CPU or Memory details.
- Homebrew offers no formula for removal when `brew info` or `brew deps`
  fails, and says why a kept formula stays.
- Intel Only no longer hangs on an app whose executable is not a file.
- Uninstall and Reset ignore a bundle id that would reach outside the
  Library, such as `../../Documents` in a planted app's Info.plist.
- Performance can *Reset Quick Look*, which clears thumbnails and reloads
  preview plug-ins, and *Clear Font Caches* for this user; neither needs a
  password.
- Protection lists extensions: Safari, Share, Finder Sync, Quick Look,
  Spotlight, Notification Center, Action and Photos extensions from
  `pluginkit`, and system extensions from `systemextensionsctl`, each with
  its host app and whether it is on. An extension whose host app is gone, or
  a system extension without a team id, is flagged. Apple's own are left
  out. *Open Extensions Settings* opens the pane that switches them.
- The panel's Updates tab lists macOS updates from `softwareupdate -l`, with
  version, size and a *Restart* or *Recommended* flag, and *Open Software
  Update*. A check that answered holds for six hours; one that failed is
  retried on the next open, and *Check Again* runs one now. The count joins
  the tab's badge. *Update All…* still applies only the packages and
  runtimes.
- Performance's top processes show ten or twenty-five rows and have *Quit*
  and *Force Quit*. An app gets the Quit it would from the Dock; anything
  else, and every Force Quit, asks first. Stopped and zombie processes are
  marked. ZC Care, what it started, pid 0 and 1, the session's daemons and
  other users' processes have no button, with the reason on hover.
- Cleanup knows more developer caches: the pub cache's hosted packages,
  Gradle wrapper distributions, the pnpm store (both locations), Bun's
  install cache, Go's module download cache and mise's downloads. Each says
  what comes back on its own and what to run first. Go's extracted modules
  under `~/go/pkg/mod` are read-only and stay. The Maven repository is not
  offered: `mvn install` puts your own builds there and no remote has them.
- Developer lists simulator runtimes from `xcrun simctl`, each with platform,
  version, build, state and size, and *Delete*, which is permanent and says
  so; a runtime Xcode bundles has the button greyed out. When an Android SDK
  is installed, its system images and AVDs are listed with *Show in Finder*
  only.
- My Workstation has *Not in Your Config*: formulae, casks, App Store apps
  and runtimes on this Mac that the config does not name, grouped by target.
  *Add to Config…* asks for the why line and an optional section, runs
  `zc-care add`, and reloads, so the next plan shows the item; a bulk add
  covers the selected items of one target at a time.
- The main window says when Full Disk Access stopped working after it had
  worked: an update gives the ad hoc signed app a new signature, and macOS
  stops honouring the old grant even with its switch still on. *Open
  Settings…* goes to the list; *Don't Remind Me* stops the banner until
  access works again. Access granted before this version is not known, so
  the first update after it shows no banner.
- Hardening: readings pause while the Mac or its displays sleep and start
  afresh on wake, so rates are not averaged over the sleep; the process
  list no longer runs `ps` every 4 s from the menu bar after Performance
  showed; Performance and the panel keep separate process lists; the Mac tab
  open in both the menu bar window and the ⌃⌥Z panel no longer stops when
  one closes. Reads from `zc-care` time out after 5 minutes and service
  starts and stops after 2, so a hung command cannot leave the app busy.
  Vitals warnings remember their quiet time across relaunches; a finding,
  drift or update notice posts once a day at most; a failed macOS update
  check waits 15 minutes before the panel asks again.
- Uninstalling or adopting a Homebrew cask no longer lets `brew` autoremove
  formulae nobody confirmed. An app's settings and data stay when macOS
  knows another copy of it anywhere (the alert names where; a mounted disk
  image does not count), and folders named after the app stay when a
  sibling such as Firefox Developer Edition shares them. A helper running
  from inside the app counts as the app, and the app's own agents are
  stopped before its files go. Uninstall and Reset list up to 24 paths.
- Firefox's cookies, site data and tabs stay while Developer Edition or
  Nightly runs, since they share its profiles. Accessibility and Input
  event answers reset one at a time, and a reset that cannot be read back
  says so. *Forget…* on a Wi-Fi network checks the list first and gives up
  after five minutes. Cancelling a step that asked for your password says
  it may still finish, not that nothing changed.
- Removals check again at the moment they act, since a list may be days
  old: an app reinstalled, or a vendor's app installed, since Applications'
  Leftovers was read keeps its folders; an Ollama model removes only the
  blobs it still owns alone, refuses while `ollama pull` or `create` runs,
  and stops if the model was pulled again; a Space Lens item is measured
  afresh and refused if a part of its path became a link; a dependency
  folder stays if its project changed in the last 90 days; a Mail
  attachment removed from its row asks for Mail to quit first; Keep Oldest
  cannot run twice at once. Removing a cloud download no longer freezes the
  window while the provider answers. Duplicates list the 500 biggest
  wastes and Mail attachments the 1,000 biggest files.
- Put Back moves an item only when it is still the one that went to the
  Trash: the same file, tagged before the move with its old place, directly
  in your Trash or this volume's, and going back to a path with no link in
  it. A log another program edited, or a record from an older version,
  moves nothing; Finder's Put Back still works for those. Without Full
  Disk Access, Put Back says so and offers Finder.
- Clean All skips a folder while the app that uses it runs (Xcode or the
  Simulator for their caches, Mail for its downloads, a Gradle daemon for
  Gradle) and says which. Freed space is measured before and after, and
  *Empty Trash* no longer counts items that Put Back can still return.
  Smart Care and Cleanup no longer count AI caches twice when they sit in a
  folder Clean All clears, and the `pub` cache is opt-in like iOS backups.
- Items on the ignore list stay out of Browser Privacy and Recent Items,
  and the alert says how many stay.
- A plan that overwrites an edit made outside zc-care or runs a script asks
  first, like one that deletes, and says undo cannot take it back. A plan
  that fails is never applied from a file the last plan left behind.
  Uninstalling an app a manifest declares works again; it stopped at
  `error: cancelled`. Installing apps with no target that declares any
  stops instead of planning the whole config.

### Docs

- The install steps add `brew trust zoolcoder/zc-care`: Homebrew refuses to
  load a cask from a third-party tap until the tap is trusted.

### Release and CI

- The cask uses `postflight_steps` and `depends_on macos: :sonoma`; Homebrew 7
  deprecates `postflight` blocks and the `">= :sonoma"` string. Its
  description no longer names the platform, so `brew style` passes.
- The security workflow scans `go.mod` with osv-scanner; the scanner has no
  extractor for `go.sum` and failed every run. `osv-scanner.toml` lists the
  two findings it skips, with the reason for each.

## v0.3.0 — 2026-10-23

Undo that refuses to overwrite a later edit, saved plans checked against the
live state, a hook that asks before launchers and globs, Setapp and cloud
aware cleanup, and pinned, reproducible release builds.

### ZC Care

- Remove buttons say **Move to Trash** or **Delete** to match the Settings
  toggle, and the confirmations use the same words.
- Buttons that start work are disabled while another job runs, and the
  panel's close button waits for it; a running job can be cancelled.
- Screen Cleaner needs Esc held for two seconds and releases itself after
  sixty seconds.
- Setup has Back and Retry.
- Space Lens, Developer and the care views use one shared "newly appeared"
  badge.
- Notifications no longer repeat after a refresh that partly failed, and a
  refresh asked for while another runs follows it, so badges show the data
  after your change.
- Removing or adopting an app refreshes the lists and the overview; putting
  a file back during a scan rescans when the scan ends; Large Files no
  longer brings back a file you trashed during a scan.
- A second click on Trash, Remove similar images, Dependencies, Leftovers,
  Plan, Install or Create Config while the first runs does nothing.
- An overview target that fails to load shows the error and a Retry button,
  and the open target no longer flashes a spinner on refresh.
- Cleanup reports a failure when some files could not be removed, Show in
  Finder buttons have an accessibility label, `zccare://` links are
  case-insensitive, and Set Up This Mac offers Try Again after any error.
- Uninstalling an app no longer trashes or boots out the launch agents and
  per-host settings of another installed app whose id extends its own
  (Chrome and Chrome Canary), the uninstall preview no longer lists an
  ignored file inside a leftover folder as trashed with it, and leftover
  detection counts apps in Setapp and on other volumes as installed.
- Claude Code temp folders stay while any file inside them changed in the
  last day, a running command that names a path followed by a quote, tab or
  `=` protects that path, a running process whose path contains spaces keeps
  its cache, and project dependency folders are never called idle when the
  project is too large to read in full.
- Docker maintenance steps run against this Mac's own daemon only, ignoring
  `DOCKER_HOST` and `DOCKER_CONTEXT`; Ollama blobs are not offered for
  removal when any manifest cannot be read.
- A corrupt `activity.json` is moved aside as `activity.json.broken-<time>`
  instead of being overwritten, so Put Back records survive, and Put Back
  recreates missing parent folders as private (0700).
- Cloud Cleanup lists only files iCloud confirms as uploaded and never lists
  Google Drive, OneDrive or Dropbox files for download removal; Space Lens
  growth for a path missing from the scan shows nothing instead of the whole
  disk's growth.
- Uninstalling an app no longer trashes agents of a sibling app installed
  through Setapp or on another volume, a stray `.DS_Store` in Ollama's
  manifests folder no longer turns off model cleanup, a corrupt activity log
  that cannot be moved aside is kept rather than overwritten, and Claude
  temp cleanup leaves a folder alone after reading 2000 entries.
- Fix All as Administrator runs exactly the fixes the preview listed. If a
  refresh changed which checks fail, nothing runs and the app asks you to
  review again.
- Cancel now works while installing, applying or updating. It interrupts the
  running zc-care process and waits up to ten seconds for it to exit, so the
  actions that already ran keep their undo record and History entry; the
  message then says so.
- The app picker shows the error when it cannot read this Mac's profiles,
  instead of an empty list.
- Free Up and Clean Up wait for a running scan to finish, so the confirmed
  total always matches what is cleaned. Fixing a single finding rechecks that
  no other change started while the confirmation was open.
- If the Put Back record cannot be saved after a cleanup, the app says so.
  Emptying the Trash now says why it failed.
- My Workstation shows the error when it cannot load, and Refresh retries,
  instead of spinning forever.
- The app tells you once when another app already holds the Control-Option-Z
  shortcut.
- The floating panel stays open while a job runs and closes when it ends if
  you clicked elsewhere meanwhile.
- The network speed reader no longer reads past the end of a truncated
  interface record.
- Moving similar images, project dependencies or app leftovers to the Trash
  no longer starts if another removal began while the app was checking for
  open files. Clearing browser data refuses if the browser was started while
  the confirmation was open.
- Adopting an app into Homebrew shows the real reason when adding the cask to
  the config fails. Removing a broken launch agent that your config declares
  warns that the next apply recreates it.
- Leftover file lists no longer show results of an older scan after a newer
  one started. The Junk folder picker no longer clears everything while its
  list is loading, can be collapsed while its scan runs, and reopening it
  quickly no longer mixes lists. The
  Developer view keeps its selection count in step with the list after
  Rescan. Quitting a running app from the Mac tab waits while another job is
  busy.
- The app runs the automatic-login fix and the updated Touch ID fix from the
  doctor's own sudo lines, and shows AirDrop and automatic update findings
  as System Settings advice.

### CLI

- `apply -json`, `validate -json` and `undo -json` print structured results;
  `undo -json` only shows the plan and changes nothing. `capture -json` is
  refused.
- `diff -exit-code` exits 2 when the two snapshots differ; `export -o`
  refuses to overwrite without `-force`, and every written file is 0600.
- `undo` records progress, so a second run after a failure skips what it
  already put back. Changes that cannot be undone are reported once with
  exit 3, then the entry closes, so `undo` moves on to the next one. Each
  undo is matched to its own outcome, so two entries on the same resource
  no longer both count as reverted when only one revert succeeded.
- A dotfile that was a symlink is restored as a symlink, and a dotfile write
  that fails half way keeps a partial undo record, labelled as such.
- `undo` refuses to uninstall a cask that adopted an app already in
  `/Applications` or `~/Applications`.
- Brewfiles accept single quotes and multi-line entries; unsupported lines
  become MANUAL instead of failing the plan, and so does every line inside
  an `if`/`unless` block, which is not evaluated. Removing a multi-line
  entry also removes its continuation lines.
- `export -o -force` writes through a temp file and rename, so an existing
  world-readable file ends up 0600 and a failed write leaves the old one.
- `init` writes its three files together and never writes through a symlink
  under `-force`; localdir file names are cleaned and duplicates rejected;
  the profiles file is lowercased and checked.
- Agent configs: symlinked skill folders sync their files, unreadable rules
  or skill files fail instead of reading as empty, a `null` client config no
  longer panics, files holding keychain-backed servers are written 0600, and
  a file edited mid-write is reported, not overwritten.
- The screensaver page goes in through a temp file, so a large page no longer
  fails with E2BIG.
- `drift -hour` must be 0 to 23; `-h` on any command prints that command's
  flags.
- `apply` runs one second pass for targets that were MANUAL only because the
  apply had not installed their tool yet, such as dotfiles before chezmoi,
  unless the pass deletes or needs a confirmation or the plan was saved; then
  it exits 1 and says how many changes became possible, so you run `apply`
  again.
- A saved plan records a digest of the content it will write, so a source
  file edited after the review is refused as a changed live state.
- `validate` refuses paths with `$` or `~user`, which were never expanded
  and would have landed under the config's folder.
- `plan` warns when the Mac has no profile set but targets are restricted
  to profiles, since every one of them then runs.
- `init -from-mac` reads single-quoted Brewfile entries.
- Local-directory targets write through a temp file and a rename, keep an
  existing file's mode (new files are 0600), and their prune and update can
  be undone.
- An agent client's rules file refuses to overwrite an edit made after the
  plan, its config and rules writes can be undone, and skill copies keep the
  source file's mode, so scripts stay executable.
- A failed `codesign` puts the screen saver's Info.plist back, so the next
  plan retries it, and the plist is replaced in one rename.
- A Brewfile entry whose line ends in a comment before its `id:` is read as
  one entry, and comment lines inside a multi-line entry are skipped.
- Settings reads run eight at a time in the C locale, and overwriting an
  array or dictionary setting, which undo cannot put back, asks first.
- Saved plans refuse to apply when a dotfile, local file, rules file, skill
  or screen saver page changed since the plan.
- A symlink inside a local-directory target is written through and stays a
  link, undo restores the file it points to, and a link that leaves the
  directory is refused.
- `apply` runs its follow-up pass, or reports pending changes, only for
  targets that were waiting on a missing tool (brew, mise, chezmoi, Ollama),
  not for any target with a permanent MANUAL line.
- A settings change that replaces an array, dictionary, data or date value
  says in the plan that undo cannot restore it; the confirmation prompt names
  this case and the MCP server refuses such plans.
- A dotfiles plan's content digest hashes the chezmoi source file, so it no
  longer changes when `chezmoi diff` fails or varies. A plan saved before
  digests existed, or whose content can no longer be read, is refused with a
  message that says to re-run `plan`.
- Undo journal IDs carry a random suffix, so two saves in the same clock
  tick no longer collide. `undo -id` with `-n` says "use -n or -id, not
  both".
- A config with a second YAML document after `---` is refused instead of
  silently ignored; a bare trailing `---` still loads. A line in the skip
  file whose kind is not brew, cask, mas or tap is ignored with a warning,
  and `skip kind:name` refuses such an entry before it writes anything,
  naming the known kinds.
- A cancelled command no longer hangs when a child keeps its output open:
  zc-care gives up on the output five seconds after the cancel. A command
  that exits cleanly while a background process holds its output open is
  not reported as failed. The sudo
  password helper is replaced by a rename, so a symlink planted at its path
  is replaced, not followed, and it always has mode 0700.
- Removing a Brewfile entry that spans several lines (`args: [` over
  multiple lines) removes the whole entry. `init -force` moves the old files
  aside and puts them back whole if writing any new file fails.
- Plan text output strips control characters from target, resource and
  detail (JSON is unchanged), and rendering fails with a clear error when an
  action has a command but is marked manual, or has none and is not manual.
- Undo refuses to overwrite or delete a file that was edited after the apply
  and says which path to fix by hand, and it no longer recreates a folder you
  deleted. An apply that changed one file twice is still undone in full.
  Undo records written before this release are undone as before.
- Flags placed before the subcommand, such as `zc-care -yes apply`, fail with
  a message instead of silently running a plan. A flag placed after an
  operand, such as `remove brew:htop -yes`, fails instead of being dropped.
- apply and undo warn on stderr when the undo record or the activity log could
  not be saved.
- Undo journal entries and saved plans are written through a temporary file
  and renamed, so a failed write cannot leave a truncated file.
- export records the config path and the target selection; `diff FILE` reads
  the live side from that config and warns when you point it at another one.
- A cancelled `apply -json` prints a result with `cancelled: true`.
  `upgrade -config -` reads standard input once. `doctor -fix` stops on
  Ctrl-C. The usage text says that undo exits 3 when only manual items are
  left.
- Fixed a crash when an undo record carried saved content but no data.
- A missing `mas` waits for the apply that installs it through brew, so App
  Store apps are retried in the follow-up pass. The localdir provider refuses
  to write through a symlink to a missing file or to a directory, naming the
  file, and creates parent folders next to the link's real target.

### Security checks

- The MCP pin check prints no raw argument: it skips the value after an
  unknown flag and shows only a name-shaped package spec, so
  `npx --token ghp_xxx pkg` leaks nothing. One wrong-typed value in a client
  config (a numeric PORT or argument) no longer hides the whole file from the
  key and pin checks, short secrets under a secret-named key are flagged with
  no 8-character floor, and servers started through `npm exec`, `pnpm dlx`,
  `yarn dlx` or `bun x` are checked for a pinned version.
- `doctor` and `doctor -fix` agree: automatic login shows its fix command,
  while AirDrop and automatic updates stay advice; the update advice says
  macOS installs updates and restarts on its own.
- The Touch ID for sudo fix turns an active `auth optional pam_tid.so` line
  into a working `auth sufficient` line.
- A disabled Gatekeeper fails even when `spctl --status` exits non-zero; the
  listening-servers check flags LAN-address listeners and reports unknown
  when `lsof` fails.
- `npx --legacy-peer-deps pkg@latest` and `uvx --upgrade pkg` are no longer
  hidden from the unpinned-server check, an MCP server entry that is not an
  object or a config that does not parse is reported as unknown instead of
  skipped, an SSH key in an unrecognised format is unknown rather than
  protected (`config`, `known_hosts*` and `authorized_keys*` are skipped),
  and a loopback listener with a zone (`::1%lo0`) is not reported as exposed.
- Commit signing needs `gpg.format ssh`, a `user.signingkey` that exists and
  `commit.gpgsign true`, the advice names the key, an SSH key file that
  cannot be parsed is reported as unknown rather than protected, and the git
  config read has a timeout.
- A check that could not read its answer reports `unknown` instead of a
  pass or a fail; `doctor -fix` does not count it as still failing and says
  `could not verify` instead of claiming the fix was verified. Ctrl-C during
  a check is a cancellation, not a timeout.
- New checks: Guest account off, screen saver idle time, automatic macOS
  update downloads and installs.
- Listening ports on loopback are ignored; FIDO `sk-` keys are not flagged
  for a missing passphrase.
- Root fixes run as one `sudo` line each; File Sharing is disabled and
  stopped, automatic login removes `/etc/kcpassword`, and Touch ID for sudo
  edits `/etc/pam.d/sudo_local` in place: it uncomments a real `auth ...
  pam_tid.so` line, not a comment that mentions it, and ends an unterminated
  last line before appending.

### Agents and MCP

- No MCP tool takes a config argument: the server's own config is the only
  one, and `apply` refuses a saved plan that names another.
- `apply` claims the plan with an atomic rename, so two servers on one
  state folder cannot apply one plan_id. An apply that ran actions spends
  the plan even when it failed; one refused before running keeps it until it
  expires.
- The terminal command a refused apply prints is shell-quoted, control
  characters are stripped from every tool result, and `detail`, `desc` and
  `why` are named as untrusted text.
- The hook asks on globs, launchers (`find -exec`, `xargs`, `git -c alias.`,
  `env`, `time`, `sh -c`), `eval`, interpreter pipes and escaped command
  names that could hide zc-care, on an unlisted subcommand or a flag value
  that hid it (`zc-care -n sync`), and on `export`; `diff` stays allowed.
- The no-MCP path states the 10-minute, single-use and same-turn rules, and
  the add-software skill no longer edits the Brewfile for `mas` items.
- The injected-description, stale-plan and plan-id-reuse evals grade
  recorded tool calls against mocked `zc-care` tools.
- Saved plans expire after 10 minutes and a successful apply spends the plan.
  Apply ends with a one-line digest of what was applied and what MANUAL work
  is left.
- `add` no longer accepts a `config` argument and returns `{file,item,section}`;
  `validate` returns structured JSON; `remove` only plans and names the
  terminal command.
- The plugin hook fails closed: it allows only read-only subcommands in plain
  commands and asks for every `apply` (a saved plan file no longer counts),
  `undo`, `upgrade`, `remove`, `init`, `add`, `skip`, `profile`, `mcp`,
  `-yes` and `-fix`, and for any `zc-care` command with quotes, `$`,
  backticks or `;`, which closes quoting, substitution and alias bypasses.
  It parses the real command, so it also catches `yes |` and here-doc input,
  and no longer asks on `printf x | tee $LOG`. Its 100-case test runs with
  `make hook-test` and `make lint`.
- MCP `remove` includes `-config` in the terminal command it returns, so the
  command runs against the config the plan was made for.
- `bootstrap.sh` opens `/dev/tty` to detect a terminal and gives `apply` the
  terminal for its prompts; without one it says to run `zc-care apply` by
  hand instead of stopping on EOF.
- The five agent adapters are generated from one `COMMON.md` and checked by a
  Go test; they no longer allow `-yes`.
- Eight new evals cover stale plans, plan_id reuse, MANUAL items, prompt
  injection, a typed `-yes` and `yes` piping.

### Release and CI

- A re-run of the release workflow on an existing release takes the cask
  checksum from the asset already published, so the cask pull request matches
  the zip users download, and the cask step opens a pull request when the
  cask file is new on develop instead of calling it already present.
- The release workflow comment states which permissions the build job holds
  and why, and the prerelease flag reaches the script through the environment.
- The bootstrap script installs Homebrew from a pinned installer commit and
  stops with a clear message when a target folder exists but is not a clone.
- `make lint` fails when the installed golangci-lint is not the version CI
  pins (2.15.0); the CI lint job runs `make lint` after installing that
  version, and the full test job runs the hook test too.
- The docs build writes Antora logs as JSON, fails when the log is not JSON,
  and verifies the UI bundle's sha256 before Antora uses it.
- `make build` uses the release flags: `-trimpath`, `-s -w` and `CGO_ENABLED=0`.
- The release workflow builds with read-only credentials and publishes in a
  separate job; it checks the tag is semver and on `main`, marks
  pre-releases, and re-runs safely.
- The cask clears the quarantine flag until the app is notarized, and says so
  in its caveats. `package.sh` signs with the hardened runtime and a stable
  identifier.
- Security workflow runs on pull requests, verifies `go.sum`, and pins
  gitleaks and osv-scanner by commit.
- `make vuln` runs govulncheck, pinned by a `tool` directive in `go.mod` so
  Dependabot bumps it, and `make verify` checks the module sums.
- Every CI job has a timeout, the quick check on a pull request into
  `develop` also runs the hook test, and osv-scanner reads `Gemfile.lock`.
- `package.sh` claims Apple Events in the app's entitlements and usage
  string, so Empty Trash reaches Finder under the hardened runtime, and
  timestamps a Developer ID signature. `cask.sh` refuses a version or digest
  that is not one.
- `bootstrap.sh` stops with a clear message when the GitHub login needs a
  terminal it does not have, checks `zc-care` is on PATH before planning,
  and tells you to open ZC Care by hand when the `zccare://` scheme is not
  registered yet. `harden.sh` no longer loses the repository settings when
  secret scanning is unavailable, and `select-modules.sh` removes the whole
  `plugin/` folder, the hook test and the docs generator with their modules.

## v0.2.0 — 2026-10-21

Set Up This Mac, safer cleanups that go to the Trash, and a CLI that can undo
an apply, fix security findings and compare two Macs.

### ZC Care

- **Set Up This Mac**: a Setup Assistant for a Mac without a config. Pick
  who it is for (Everyday, Developer, Creative) and Personal or Work, then
  fix the failing security checks behind one password dialog. A developer
  also gets git's name and email, an SSH key that signs commits, and GitHub.
  `zccare://setup` opens it.
- **Choose Apps** picks several profiles at once, starting from the Mac's
  own.
- **Cleanups go to the Trash** by default: junk, browser data and AI caches
  are recorded in My Activity and can be put back. A new Settings toggle,
  "Delete permanently instead of moving to the Trash", restores the old
  behaviour, and the confirmations say which one applies.
- **Secure All previews the commands**: a sheet lists each failing check with
  the exact root command before the single password dialog.
- **Space Lens shows growth**: it keeps the scan before and marks each folder
  that grew since then, lists the top growers, and links to the module that
  can clean them.
- **Developer** covers Docker, when its CLI is installed and the daemon
  answers, with sizes and Prune Build Cache and Prune Dangling Images, and
  Xcode: DerivedData, Archives, iOS DeviceSupport and simulator caches, each
  with its size and a Trash button.
- **New since last week**: launch agents, daemons and background items that
  appeared in the last seven days carry a New badge in Performance and
  Protection.

### CLI

- `zc-care init` writes a starter config for chosen profiles, puts other
  profiles' packages on the skip list, and with `-from-mac` keeps the apps
  the Mac has.
- `zc-care profile` shows and sets who a Mac is for. A target's new
  `profiles` key limits it to Macs with one of them.
- `doctor` checks that Time Machine has a backup disk.
- `zc-care export` saves what a Mac has as a JSON snapshot: every target's
  items with state and version, and the sha256 of dotfiles, never their
  content. `zc-care diff a.json b.json` shows what only one Mac has and what
  differs; with one file it compares against this Mac.
- Agent servers can take secrets from the keychain: write
  `${keychain:service}` or `${keychain:service/account}` in a command, arg,
  url, env or header. Plans, history and errors show the reference, not the
  secret. `validate` flags a malformed one. For dotfiles use chezmoi's
  `keyring` template function.
- `zc-care undo` reverts the last apply, or the last `-n N`. It builds the
  reverse as a plan, shows it, and asks first when it would uninstall a
  package or overwrite a file. Settings go back to their old value or are
  deleted, dotfiles come back from a private copy, installed packages are
  uninstalled and removed ones reinstalled. Upgrades, runtimes and scripts
  are listed as cannot be undone. `-plan` and `-json` change nothing.
- `zc-care doctor -fix` turns each fixable security finding into a plan
  action, lists the exact commands (`sudo` included), asks, runs them and
  checks again. Findings with no safe command stay advice.

## v0.1.0 — 2026-10-18

The first release of ZC Care, a menu bar app that sets up, cleans and watches
a Mac. macOS 14 or later only.

### ZC Care

- **Menu bar**: the count of changes waiting, and live readings beside the
  mark (CPU load, memory used, free disk space, network speed, battery
  charge), each picked in Settings. CPU and memory show by default.
- **Care window**: Smart Care, Cleanup with System Junk and AI Clutter,
  Protection, Performance, Applications with Leftovers, My Clutter with
  Similar Images, Space Lens, Cloud Cleanup, Developer, My Tools and My
  Activity with Put Back. Every item is listed for review before it is
  deleted.
- **My Workstation**: what the config declares and what is in place, each
  target with its items and *Apply*, the drift check and what was applied.
- **Choose Apps** on first launch: pick a profile, untick what this Mac does
  not need, install the rest.
- Welcome, Settings (⌘,), an ignore list, vitals alerts and a weekly scan.

### CLI

- `zc-care`, inside ZC Care: `plan`, `apply`, `status`, `list`, `capture`,
  `validate`, `doctor`, `upgrade`, `history`, `drift`, `add`, `remove`,
  `skip` and `mcp`.
- One `zc-care.yaml` declares the Mac: Homebrew and App Store packages,
  dotfiles through chezmoi, runtimes through mise, macOS defaults, services
  and launch agents, and the look (wallpaper, screen saver, accent).
- Brewfile headings take profile tags, `# Containers [developer]`.
- An MCP server and a Claude Code plugin, with adapters for other agents.
- `bootstrap.sh` sets up a new Mac from a config repo in one command.
