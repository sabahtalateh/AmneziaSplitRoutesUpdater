<p align="center">
  <img src="AmneziaSplitRoutesUpdater/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="App icon">
</p>

<h1 align="center">Amnezia Split Routes Updater</h1>

<p align="center"><b>Keeps AmneziaVPN's split-tunneling list up to date.</b></p>

---

A macOS menu bar app and desktop widget. It downloads the list of Russian sites and IP ranges that should bypass the VPN, so banks, Gosuslugi and marketplaces keep working while [AmneziaVPN](https://amnezia.org) is on, and writes it into AmneziaVPN's settings.

## Why

The list changes every day, and AmneziaVPN only imports it by hand. This app fetches the fresh list from [lib4u/amnezia-tunneling-ru](https://github.com/lib4u/amnezia-tunneling-ru) and puts it into AmneziaVPN for you, on a schedule or with one click.

<img src="docs/widget.png" width="170" alt="The desktop widget">

## Features

- **Update** from the menu bar or the desktop widget; AmneziaVPN is restarted only if it was running
- **Automatic Update**: every 1–24 hours or daily at a set time
- **Extra lists** and **your own entries** (domains, IPs, subnets), merged without duplicates
- **Backup** of AmneziaVPN's settings before every change
- **Diff**: what was added and removed by the last Update

## Install

1. Download `AmneziaSplitRoutesUpdater-1.0.dmg` from [Releases](https://github.com/sabahtalateh/AmneziaSplitRoutesUpdater/releases).
2. Open it and drag **Amnezia Split Routes Updater** to **Applications**.
3. The app is not notarized, so the first launch is blocked: open **System Settings → Privacy & Security** and click **Open Anyway**.

Requires macOS 27.2 or later.

## Building

Open `AmneziaSplitRoutesUpdater.xcodeproj` in Xcode and run the **AmneziaSplitRoutesUpdater** scheme. macOS only.

Details of every setting and of what an Update does: [docs/USAGE.md](docs/USAGE.md).
