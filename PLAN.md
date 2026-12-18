# Plan

**Status: first draft, not agreed yet.** It will be edited after review.

What comes after "download and merge the lists". Nothing here is built yet. Every claim is labeled: **[code]** read in this repo, **[amnezia]** read in the AmneziaVPN client source (`amnezia-vpn/amnezia-client`, branch `dev`, 2026-12-13), **[assumption]** not checked yet; Stage 0 checks these.

## Summary

1. The app cannot write into AmneziaVPN's settings. Instead, every update saves a ready-to-import file `amnezia-ip.json` to `~/Downloads`, and you import it in AmneziaVPN with **Replace**.
2. The settings window gets a **List** picker: Full, Lite, Domains or Custom URL. Extra URLs stay as they are.
3. **My Entries**: your own domains and IPs, one per line. They are added to every update, so a Replace import in AmneziaVPN never loses them.
4. **Automatic Update**: Off, Daily or Weekly while the app is running. When the list actually changes, a notification tells you to import it again.
5. The menu keeps saying only "Update failed". The settings window shows which source failed and why, in plain words.
6. Order: check the AmneziaVPN side by hand first, then the export, errors, list picker, own entries, and the schedule last.

## Facts This Plan Rests On

- AmneziaVPN imports a site list from a JSON file: a top-level array of objects with `hostname` (domain, IP or CIDR) and an optional `ip` string or `ips` array. A `replaceExisting` flag picks between replacing the list and merging into it. **[amnezia]** `IpSplitTunnelingController::importSitesFromJson`, `addSites`
- On import AmneziaVPN does not resolve hostnames. It strips `http(s)://` and any path, keeps CIDR as is, and skips entries without a dot unless they are an IP or subnet. No entry limit was seen. **[amnezia]** `normalizeHostname`, `validateHostname`
- The site list is stored through `SecureAppSettingsRepository`. Its storage format was not read. `SecureQSettings` encrypts only a fixed set of keys (servers, favorites, proxy), with the AES key in the Keychain. **[amnezia]** `secureQSettings.cpp`
- No command-line option, URL scheme, local API or watched file for pushing a list was found in the files read (`main.cpp` and the macOS-specific code were not read). **[amnezia]**
- Our app runs in the App Sandbox. It can write only into its own container, plus any folder an entitlement grants. **[code]** `project.xcproj`, `CLAUDE.md`
- The current `Entry` requires both `hostname` and `ip` as strings. A source that uses `ips`, or leaves out `ip`, fails as "Not a hostname list". **[code]** `ListUpdater.Entry`
- The user asked earlier that the menu show only "Update failed", with details in a separate place. **[code]** `CHANGELOG.md`

## 1. How the List Gets Into AmneziaVPN

**Decision:** manual import of a file that our app keeps up to date in `~/Downloads/amnezia-ip.json`.

Flow:
1. Update (button or schedule) builds the merged list. That is the downloaded lists plus My Entries, without duplicates.
2. It writes the list to the container, as now, and copies it atomically to `~/Downloads/amnezia-ip.json`, replacing the previous copy.
3. New menu item **Show List in Finder** reveals that file.
4. New menu item **How to Import** opens a short help sheet in the settings window. It covers the split-tunneling mode that sends listed sites around the VPN, then Import → `amnezia-ip.json` → Replace. **[assumption]** the exact AmneziaVPN menu labels; take them from Stage 0.

Why Replace and not Add: Add only merges, so sites that dropped out of the source list would stay in AmneziaVPN forever. Replace also wipes entries the user typed directly in AmneziaVPN. My Entries (section 3) is the place for those instead.

Options considered:

| Option | For | Against |
|---|---|---|
| Write AmneziaVPN's settings directly | Fully automatic | Blocked by the sandbox; storage format not read; AmneziaVPN may overwrite it while running; breaks with any AmneziaVPN update |
| Push through a CLI, URL scheme or local API | Automatic and supported | None found in the files read; Stage 0 checks the rest |
| File in `~/Downloads` (chosen) | One entitlement (`ENABLE_FILE_ACCESS_DOWNLOADS_FOLDER = readwrite`); easy to find in AmneziaVPN's file dialog; no extra code to keep folder access | Writes into the user's Downloads; one fixed name |
| Folder chosen by the user (save panel + security-scoped bookmark) | Any location | Bookmark storage, a refresh path and a "folder gone" error state, for no gain over Downloads today |
| Only reveal the file in the container | No entitlement | The path is under hidden `~/Library/Containers/…`, hard to reach from AmneziaVPN's file dialog |

If Stage 0 finds a supported way to push the list, it replaces steps 2–4 in a separate stage. The export stays as a fallback.

## 2. List Variant

Settings, Sources section: a **List** picker in place of the free primary URL field.

- **Full**: `…/latest/amnezia-ip.json` (current default, ~13 000 entries per README)
- **Lite**: `…/latest/amnezia-ip-lite.json`
- **Domains**: `…/latest/amnezia.json`
- **Custom URL**: shows the current URL field with its validation

Extra URLs stay as they are. **[assumption]** The Lite and Domains files exist and use the same `{hostname, ip}` shape: the README names them, but nobody has downloaded them yet. Also unchecked: whether domain entries imported without resolution actually go around the VPN. If they do not, Domains is left out of the picker.

Storage: `sourceVariant` (string: `full`, `lite`, `domains`, `custom`; default `full`). `sourceURL` is kept and used only for `custom`. Migration on first launch: a stored `sourceURL` that is not the default sets `sourceVariant = custom`.

Decoding: `Entry` becomes tolerant. `hostname` is required, and `ip` and `ips` are optional. Output stays `{hostname, ip}`, which AmneziaVPN accepts.

## 3. My Entries

Settings, new section **My Entries**: a multi-line text field, one domain, IP or CIDR per line.

- Each line is cleaned with the same rules as AmneziaVPN's import: trim, strip `http(s)://` and any path. A valid line has a dot, or is an IPv4 address or subnet. Invalid lines are listed in red under the field and left out of the file. **[assumption]** AmneziaVPN's subnet pattern is IPv4-only, so IPv6 lines are rejected until Stage 0 says otherwise.
- Stored as `customEntries` ([String], lines as typed).
- Merge order: downloaded lists, then My Entries, with duplicates dropped.
- Editing My Entries rebuilds the file without a download. Each successful download also saves its raw merged result as `downloaded.json` in the container. The export is then `downloaded.json` + My Entries. With no `downloaded.json` yet, the export is My Entries alone.
- No exclude list ("remove these from the downloaded list"). It was not asked for.

## 4. Automatic Update

Settings, section **Startup** becomes **Updates**: Launch at Login (as now) plus **Automatic Update**: Off / Daily / Weekly. The default is Daily, because the source repository publishes a new list daily (README).

- `NSBackgroundActivityScheduler` with the chosen interval. The system picks the exact time within a tolerance. On a network error the run returns `.deferred`, and the system retries sooner on its own. No custom timer or retry loop.
- At launch, if the last successful update is older than the interval, update once.
- It runs only while the app is running. Launch at Login is what makes it continuous. No background agent or launchd job.
- Change detection: compare the new merged set with the previous export. The status line becomes "Updated <time>, <N> hosts (+A −R)".
- Notification (`UserNotifications`, permission asked the first time Automatic Update is on): only when an automatic update changed the list. Text: "List updated: +A −R. Import it in AmneziaVPN." Clicking it reveals the file. No notification for manual updates or for failures, which show in the status only. If permission is denied, the status line still shows the change.
- Storage: `autoUpdateInterval` (string `off`, `daily`, `weekly`), `lastSuccessfulUpdate` (date). Today's "last update" from the file's modification time moves to this key.

## 5. Errors in the Interface

- Menu: unchanged, "Update failed" (the user's earlier decision).
- Settings, new section **Last Update** at the top: time, result, and one row per source with a status icon. The row shows a count on success, or a reason on failure.
- Reasons are mapped to plain text:

| Cause | Text |
|---|---|
| `URLError.notConnectedToInternet`, `.networkConnectionLost` | No internet connection |
| `.timedOut` | The server did not answer in time |
| `.cannotFindHost`, `.dnsLookupFailed` | Server not found: <host> |
| HTTP 404 | No file at this address |
| other HTTP code | Server error <code> |
| decode failure | This address does not return a hostname list |
| invalid URL in settings | Not a valid http(s) address (already shown under the field) |
| writing to Downloads failed | Could not save the file to Downloads: <system reason> |

- Policy stays all-or-nothing **[code]**: any failing source leaves the previous file untouched, so the export never silently loses entries. The section shows which source to fix or remove.
- `os.Logger` keeps the full technical error, as now.

## Storage After All Stages

`UserDefaults.standard`:

| Key | Type | Default | Stage |
|---|---|---|---|
| `sourceURL` | String | default URL | exists; used only for `custom` |
| `extraSourceURLs` | [String] | [] | exists |
| `sourceVariant` | String | `full` | 3 |
| `customEntries` | [String] | [] | 4 |
| `autoUpdateInterval` | String | `daily` | 5 |
| `lastSuccessfulUpdate` | Date | none | 5 |

Files: container `Application Support/amnezia-ip.json` (as now), container `Application Support/downloaded.json` (stage 4), `~/Downloads/amnezia-ip.json` (stage 1).

Entitlements: add Downloads read-write (stage 1). Local notifications need no entitlement.

## Stages

Each stage ends with tests, a real run, an updated README, ARCHITECTURE and CHANGELOG, and a rebuilt `dist/`.

**Stage 0: Check the AmneziaVPN side (no code).**
- Import the current `amnezia-ip.json` (~13 000 entries) into AmneziaVPN on this Mac with Replace. Record the menu labels, how long the import takes, and whether a CIDR site and a domain site actually go around the VPN.
- Download `amnezia-ip-lite.json` and `amnezia.json`; record their shape and size.
- Read AmneziaVPN's `main.cpp`, `amneziaApplication.cpp`, the macOS code and `SecureAppSettingsRepository` for any push mechanism, and for the IPv6 subnet pattern.
- Result: findings written into this plan; open items above resolved or dropped.

**Stage 1: Export to Downloads + Show List in Finder + How to Import + tolerant decoding.** This makes the app useful end to end. Tests: the export is written and replaced, a source with `ips` / without `ip` decodes, export failure is reported. Real check: import the exported file into AmneziaVPN.

**Stage 2: Error details in settings.** Small; it makes the stages after it easier to debug. Tests: each mapped cause produces its text (mocked `URLProtocol` errors and codes).

**Stage 3: List picker + migration.** Tests: each variant requests its URL; a custom stored URL migrates to `custom`.

**Stage 4: My Entries + `downloaded.json` rebuild.** Tests: line cleaning and validation, merge order and dedupe with downloaded entries, an edit rebuilds the export without a request.

**Stage 5: Automatic Update + change notification.** Tests: the "overdue at launch" decision, the +A −R diff. Real check: one scheduled run completes (with a temporarily short interval in a Debug build), and a notification appears when the list changed.

Stages 2–5 do not depend on each other except for files they share (`SettingsView`, `ListUpdater`), so the order after Stage 1 can change if priorities do.

## Risks

- AmneziaVPN changes its import format or labels: the export and help text break quietly. Mitigation: the Stage 1 real check, repeated after AmneziaVPN updates.
- ~13 000 entries may make AmneziaVPN's import or connection slow **[assumption]**. Stage 0 measures it; Lite is the fallback.
- Replace removes entries the user added directly in AmneziaVPN. The help sheet says so and points to My Entries.
- The schedule runs only while the app runs. That is said in the settings footnote.
