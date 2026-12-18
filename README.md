# Amnezia Split Routes Updater

Project folder `~/Desktop/Code/AmneziaSplitRoutesUpdater`, project `AmneziaSplitRoutesUpdater.xcodeproj`, target and scheme `AmneziaSplitRoutesUpdater`, app `AmneziaSplitRoutesUpdater.app`, bundle identifier `com.aleksandrkravtsovpersonalteam.AmneziaSplitRoutesUpdater`, shown to the user as **Amnezia Split Routes Updater**. Until 2026-12-16 it was `AmneziaSplitRoutes` (see CHANGELOG): settings and files saved under the old name are not carried over.

A macOS menu bar app that keeps the AmneziaVPN split-tunneling list up to date: the list of Russian sites and IP ranges that should go directly, not through the VPN, so that banks, Gosuslugi, marketplaces and other Russian services keep working while the VPN is on.

## Status

Update downloads the list and saves it in the app container. The source URLs (one default plus any number of extra lists, merged into one file), Additional Entries (your own domains, IPs and subnets added to the list) and Launch at Login are configurable. Nothing is passed to AmneziaVPN yet.

## How It Is Planned to Work

1. The app lives in the menu bar (branch icon). Clicking it opens a standard macOS menu: at the top a block with the status and the **Update** button (clicking Update leaves the menu open), then the ordinary menu items **Settings…** (⌘,) and **Quit** (⌘Q). During an Update the button shows the step it is on. The Dock icon shows only while the settings window is open. The earlier version, a panel instead of a menu, is saved in `Menu Bar Panel (Window Version).txt`.
2. You click the icon and choose **Update**.
3. The app downloads the latest list from the GitHub repository [lib4u/amnezia-tunneling-ru](https://github.com/lib4u/amnezia-tunneling-ru) (updated daily):
   `https://github.com/lib4u/amnezia-tunneling-ru/releases/download/latest/amnezia-ip.json`
4. The file is saved in the app's Application Support folder (the standard place for app data on macOS; with the sandbox on it is `~/Library/Containers/<bundle id>/Data/Library/Application Support/`).
5. The list is then used by AmneziaVPN as its split-tunneling list.

### Open Questions

- How the list gets into AmneziaVPN after download (manual import in the Amnezia app, or something automatic) — not decided yet.
- Which list to use: `amnezia-ip.json` (full, ~13 000 entries), `amnezia-ip-lite.json` (smaller) or `amnezia.json` (domains). The current plan uses `amnezia-ip.json`.
- Whether updates should also run on a schedule, not only by the button.

## List Format

A JSON array of objects; `hostname` holds a domain or a CIDR range, `ip` is empty:

```json
[
  { "hostname": "icloud.com", "ip": "" },
  { "hostname": "2.16.20.0/23", "ip": "" }
]
```

## Install

A built copy lives in `dist/AmneziaSplitRoutesUpdater.app`. Drag it to `/Applications` and open it. It is signed with a development certificate, so it runs on this Mac; other Macs will ask to allow it in System Settings → Privacy & Security.

The icon is a placeholder: a blue-to-teal square with a white branch symbol.

## Run

Open `AmneziaSplitRoutesUpdater.xcodeproj` in Xcode and press Run (⌘R). The settings window opens and the branch icon appears in the menu bar. Closing the window leaves the app running in the menu bar.

## Settings Window

Opens on a normal launch, from the menu bar menu (**Settings…**, ⌘,), or by launching the app again while it is running. While it is open the app shows a Dock icon and appears in ⌘Tab; closing the window hides the icon again.

- **Sources**: the first field is the primary list URL. Empty means the default (`lib4u/amnezia-tunneling-ru`). A value that is not an http(s) address is flagged in red and Update refuses to run.
- **Reset**: restores the default URL in the first field.
- **Add URL** (+): adds a row for another list; the minus button next to a row removes it. Blank rows are ignored. Update downloads every list (same JSON format as the default), merges them in order and drops duplicate entries. If any source fails, the saved file is left as it was; the status shows "Update failed" and the failing URL is in the system log.
- **Diff Since Last Update**: after each Update, how many entries were added and removed compared with the list AmneziaVPN held before it (Conf.ExceptSites; if AmneziaVPN has none, every entry counts as added). The same counts are in the menu bar panel's gray line. The entries themselves are under the collapsed **Details** (Added, then Removed; first 15 of each shown, then "…and N more"; the diff file has them all). Every Update that compares also writes its own diff file, named by the date and time of that Update, e.g. `2026-12-16_15-00-00.diff`, into `~/Library/Containers/com.aleksandrkravtsovpersonalteam.AmneziaSplitRoutesUpdater/Data/Library/Application Support/Diffs/`; all of them are kept. The section links to the latest one (opens in the app set for `.diff` files), has **Show in Finder**, and shows a Terminal command to read it (`less "<path>"`, with **Copy**) and a note that a diff viewer such as Visual Studio Code gives a colored view. The new list is compared whole, Additional Entries included; entries are normalized (scheme and path stripped, lowercased) and sorted first. Kept across relaunches in `changes.json` next to the list. A failed Update keeps the previous comparison. (Only if the app cannot reach AmneziaVPN at all does it compare with its own previous list, and the first Update then shows nothing.)
- **Export** (between Additional Entries and Backup): **Save Merged List To** shows the chosen folder or "Not Saved". **Choose…** picks a folder; from then on every Update and every change of Additional Entries saves the merged list there as `amnezia-ip.json` (Additional Entries included, duplicates dropped), and a newly chosen folder gets the current list at once. It is the same `[{"hostname": …, "ip": …}]` JSON the sources use, which AmneziaVPN imports, for example on a phone. **Don't Save** forgets the folder and stops the copies; files already saved stay. If a copy fails (folder deleted, disk unplugged), the error is shown there and the Update still goes on.
- **Backup Folder** (Backup section, above Diff Since Last Update): by default the `Preference Backup` folder inside the app's own sandbox container, next to the saved list: `~/Library/Containers/<bundle id>/Data/Library/Application Support/Preference Backup` (Finder shows the container folder under the app's name, `AmneziaSplitRoutesUpdater`). No permission is needed for it. **Choose…** picks another folder in a file dialog, **Reset** goes back to the default, **Open Backup Folder** opens it in Finder (creating it first if it does not exist yet). A chosen folder is remembered across launches and survives being moved or renamed. Every Update backs up AmneziaVPN's current settings into this folder before changing them as `AmneziaVPN_<date>.plist` (local time, e.g. `AmneziaVPN_2026-12-16_15-00-00.plist`, binary plist of all keys of `org.amneziavpn.AmneziaVPN`); **Back Up Now** does the same without updating. When the settings equal the newest backup in the folder, no new file is written. Old backups are kept. If the backup fails, the Update stops before AmneziaVPN is touched (the downloaded list is still saved). Under the buttons the window shows how to restore a backup: quit AmneziaVPN, run `defaults import org.amneziavpn.AmneziaVPN "<backup file>"` in Terminal (it replaces all of AmneziaVPN's settings, servers included), open AmneziaVPN again. 
- The window opens at 560×520 and can be resized (minimum 480 wide); when the rows do not fit, the form scrolls. macOS remembers the last window size.
- **Additional Entries**: your own domains, IPv4 addresses and IPv4 subnets, one per row (+ adds a row, minus removes it). Each row is cleaned like AmneziaVPN's own import does it: `https://`, `http://`, `ftp://` and any path are stripped, a subnet such as `10.0.0.0/8` is kept. A row without a dot that is not an IPv4 address or subnet (for example `localhost`, or IPv6) is flagged in red and left out. Valid entries go at the top of the saved list, before the downloaded ones. Duplicates are dropped across the whole list, Additional Entries included: two entries count as one when they name the same host after cleaning, ignoring letter case (`Example.com` and `https://example.com/page` are one), and the first one is kept, so your spelling wins. An edit goes into the saved list half a second after you stop typing, without a new download; before the first Update made by this version the saved list is left as it is and the entries are added by the next Update. Stored in this Mac's settings only.
- **Checkboxes** in Sources and Additional Entries: every list URL (the primary one too) and every entry has one, checked by default. An unchecked list is not downloaded (from the next Update); an unchecked entry is left out of the saved list right away. Unchecked rows stay in Settings and are not checked for errors.
- **Widget** (below Startup): how to put the **Split Routes** desktop widget on the desktop (right-click the desktop → **Edit Widgets…** → find Amnezia Split Routes Updater, drag the widget), and **Show in Menu Bar** (on by default). Turned off, the menu bar icon disappears; the app keeps running in the background and updates on schedule as before. The window then opens by clicking the widget or launching the app again; Quit is in the app menu while the window is open (⌘Q).
- **Launch at Login**: registers the app as a login item (it also appears under System Settings → General → Login Items & Extensions). When the system starts the app at login it stays in the menu bar and does not open this window.
- **Automatic Update**: Off, Every Hour, Every 2, 3, 4, 6, 8, 12 or 24 Hours (24: once a day at 0:00; the default); the line under the picker lists the times of day it runs at (every 2 hours: 00:00, 02:00, …, 22:00), or Daily at a chosen time (9:00 by default). Every N hours runs on whole clock hours that are multiples of N (every 2 hours: 0:00, 2:00, 4:00…), the same hours every day. Runs only while the app is running (in the background, with or without the menu bar icon), whether AmneziaVPN is open or not. The schedule counts from the start of the last Update, manual or automatic, failed ones included. A time missed while the Mac slept or the app was not running runs right after (one minute after wake, so the network is back). An automatic Update is a normal Update: if the list changed, it is written in any case; an open AmneziaVPN is restarted (the VPN drops for a few seconds), a closed one stays closed.

## Desktop Widget

**Split Routes**, small size, in the widget gallery under Amnezia Split Routes Updater. Top row: "Split Routes". Below it three rows with symbols, a round Update button at the right end of the last one: "<Time Ago>" (or "Updating…", "Update Failed", "List Not Downloaded Yet", "Open the App Once" before the app has run), the host count, with "+3 −1" beside it when the last comparison found changes, and the time to the next automatic Update, "in 2h 15m" as in the menu ("Off" when Automatic Update is off; counts down each minute). After a failure: "Details in the System Log". The button runs the same Update as the menu's button, in the background: a running app does not come to the front, and the desktop stays shown; an app that is not running is started for it. While it runs the button shows a spinner symbol. A click anywhere else on the widget opens the settings window. While the desktop is dimmed behind another app, the button is an outlined circle. The widget only shows what the app writes into the shared App Group container (`RNWDXP8LK9.amneziasplitroutes`, file `widget-status.json`); it downloads nothing and does not touch AmneziaVPN itself.

## Menu

- Status, two lines (not clickable). The gray line starts with the split-routes symbol (`arrow.triangle.branch`, as in the menu bar) before the host count, and ends with the time to the next automatic Update after a schedule symbol (`calendar.badge.clock`), "· 🗓 in 2h 15m" (also during an Update; none when Automatic Update is Off). While an Update runs, both lines keep the time of its start: "Just Now" does not turn into "1 Minute Ago", the countdown does not move. The button reads "Update Now". Title: "List Not Downloaded Yet", "Update Failed", or a clock-with-arrow symbol (`clock.arrow.circlepath`) and "<Time Ago>" (no word "Updated"); while an Update runs, both lines keep what they showed before it, the same white glint sweeps across each of them from the left edge (the text dims while it runs, in Light and Dark Mode alike, and the glint lights the letters as it passes; dimming and glint fade in and out over 0.25 s), and they change only once it ends; an Update shows as running for at least 0.5 s. The Update button shows the step in one word: Downloading…, Merging…, Exporting… (only with an export folder), Backing Up…, then Restarting… while AmneziaVPN is quit, written and opened again (Writing… if it was not running). Each step stays at least 500 ms, and a new one slides in from below (progress is on the Update button), where <Time Ago> is "Just Now", "N Minutes Ago", "N Hours Ago" or, past 24 hours, "More Than 24 Hours Ago" (refreshed every 30 s while the panel is open). Below it, smaller, gray and monospaced: "<N>", the number of hosts in the saved list (Additional Entries included; follows edits of Additional Entries at once), then " (+<added>; −<removed>)" from the last Update that had a previous list to compare with; after a failure, "Details in the System Log" (subsystem = bundle id, category `update`).
- **Update**: downloads every configured list, merges them, adds Additional Entries and replaces the saved `amnezia-ip.json`. Disabled while a download is running.
- **Settings…** (⌘,): opens the settings window.
- **Quit** (⌘Q): closes the app.

The saved file: `~/Library/Containers/com.aleksandrkravtsovpersonalteam.AmneziaSplitRoutesUpdater/Data/Library/Application Support/amnezia-ip.json` (the bundle id part changes if the project's bundle identifier changes).

## What Update does to AmneziaVPN

1. Downloads every source and saves the merged list (with Additional Entries). If a download fails, or all downloads together take longer than 15 seconds, nothing else happens.
2. Backs up AmneziaVPN's settings (see Backup Folder). If the backup fails, or AmneziaVPN has no settings yet, it stops here.
3. If AmneziaVPN's exception list (`Conf.ExceptSites`) already holds exactly the new entries, it stops here and AmneziaVPN keeps running.
4. Quits AmneziaVPN (only if it is running) and waits up to 20 seconds for it to exit; if it does not, nothing is written.
5. Replaces `Conf.ExceptSites` with the new list (each address → empty list, the format AmneziaVPN uses). No other setting is changed. Then reads the count back to check it.
6. Opens AmneziaVPN again, if it was running before. If the write failed, AmneziaVPN is still opened again.

An empty list is never written. The first time it quits AmneziaVPN, macOS asks whether Amnezia Split Routes Updater may control AmneziaVPN (System Settings › Privacy & Security › Automation); without that, step 4 fails and nothing is written.

Sandbox exceptions in `AmneziaSplitRoutesUpdater.entitlements`, each for AmneziaVPN only: `com.apple.security.temporary-exception.shared-preference.read-write` for the settings domain `org.amneziavpn.AmneziaVPN`, and `com.apple.security.temporary-exception.apple-events` for the app `com.yourcompany.AmneziaVPN` (the app's identifier differs from its settings domain), so that it can be asked to quit.

Each step of an Update (downloads, saved list, backup file, quitting AmneziaVPN, entry counts before and after, read-back, reopening, finish or error) goes to the macOS system log, no separate file: subsystem `com.aleksandrkravtsovpersonalteam.AmneziaSplitRoutesUpdater`, category `update`. The messages hold step names, counts, file names and errors, never values from AmneziaVPN's settings. To read the last day in Terminal (`log` alone is a different zsh command, hence the full path):

```
/usr/bin/log show --last 1d --style compact --predicate 'subsystem == "com.aleksandrkravtsovpersonalteam.AmneziaSplitRoutesUpdater" AND category == "update"'
```

Or in Console.app: search for the subsystem above (the steps are notices and errors, so Include Info Messages is not needed).

