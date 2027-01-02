<div align="center">

<img src="assets/images/icon.png" alt="FlClash Fork" width="88">

# FlClash Fork

A personal customized fork (`kirz-098`) of [concord-net/FlClash](https://github.com/concord-net/FlClash) on the v0.9.8 architecture<br>
Side-by-side Android package · Update isolation & strict signing · Profile tile label · Shizuku keep-alive · 5-tier multiplier badge

**English** · [简体中文](README_zh_CN.md)

[![Kirz Build Android](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-android.yml/badge.svg?branch=kirz-098)](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-android.yml)
[![Kirz Build Windows](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-windows.yml/badge.svg?branch=kirz-098)](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-windows.yml)
[![Kirz Build macOS](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-macos.yml/badge.svg?branch=kirz-098)](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-macos.yml)
[![Upstream](https://img.shields.io/badge/Upstream-concord--net%2FFlClash-1f6feb?style=flat-square)](https://github.com/concord-net/FlClash)
[![Branch](https://img.shields.io/badge/Branch-kirz--098-238636?style=flat-square)](https://github.com/Veylune7/FlClash/tree/kirz-098)
[![License](https://img.shields.io/github/license/Veylune7/FlClash?style=flat-square)](LICENSE)

[Changes from Upstream](#changes-from-upstream) · [Download & Install](#download--install) · [Usage & Automation](#usage--automation) · [Upstream Sync](#upstream-sync) · [License](#license)

<sub>
  Upstream docs: <a href="https://github.com/concord-net/FlClash/blob/main/README.md">English</a> ·
  <a href="https://github.com/concord-net/FlClash/blob/main/README_zh_CN.md">简体中文</a> ·
  <a href="KIRZ_FORK_NOTES.md">Full technical notes & roadmap (KIRZ_FORK_NOTES.md)</a>
</sub>

</div>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="snapshots/preview-dark.png">
    <img alt="FlClash dashboard on a MacBook and a phone" src="snapshots/preview.png" width="92%">
  </picture>
</p>

## Overview

This repository (`Veylune7/FlClash`, branch `kirz-098`) is a personal fork cleanly re-based onto upstream **[concord-net/FlClash](https://github.com/concord-net/FlClash)** `v0.9.8-pre.1+2` (commit `7fe521a`). The legacy 0.9.7 fork stays on branch `kirz` as a fallback. CI builds cover **Android (`arm64-v8a`)**, **Windows (`x64`)**, and **macOS (`arm64` + `amd64`)**.

| Item | Upstream FlClash | FlClash Fork (`kirz-098`) |
| --- | --- | --- |
| Android application ID | `com.follow.clash` | `com.follow.clash.fork` (installs side by side) |
| Android app name | `FlClash` | `FlClash Fork` |
| Desktop coexistence | — | **Does NOT coexist**: Windows / macOS / Linux overwrite upstream and share its data directory (use the Windows portable `.zip` for isolation) |
| Update repository | `concord-net/FlClash` | `Veylune7/FlClash` (isolated in Rust `services/host` and Dart) |
| Default auto update check | Enabled | Disabled (`autoCheckUpdate = false` by default in `services/host`) |
| CI artifacts | All platforms | Android `arm64-v8a` signed Release APK, Windows `x64` (`.exe` / `.zip`), macOS `arm64` & `amd64` (`.dmg` / `.zip`) |

## Changes from Upstream

All upstream 0.9.8 capabilities (Concord core, standalone `services/host` daemon, `prism_ui`, WebDAV backup, MCP) are preserved. Fork customizations on `kirz-098` are tracked in phases:

### Ported (Phase 0 + Phase 1, available now)

- **Side-by-side Android identity & strict release signing**: Uses `com.follow.clash.fork` and `FlClash Fork`, with providers, permissions, broadcasts, and actions isolated via `${applicationId}`. Gradle enforces a three-layer signing guard (never falls back to debug signing), and CI fails closed if `apksigner` is missing or reports a debug certificate.
- **Update isolation**: Points `services/host/src/engine/app_update/release.rs` and `lib/common/constant.dart` to `Veylune7/FlClash`, and sets `autoCheckUpdate` default to `false` in `services/host` so the app never prompts for upstream APKs signed by a different key.
- **Quick Settings tile profile name**: Displays the active profile name on the Android Quick Settings tile via 0.9.8 `TileLook` and `texts.currentProfileName`, falling back to `FlClash Fork` when paused, stopped, empty, or default.
- **Android Shizuku keep-alive (standard profile)**: On-demand `UserService` (destroyed after each call, isolated from the VPN service) allowlisted to `com.follow.clash.fork(.dev)`, covering `deviceidle` whitelist, `RUN_IN_BACKGROUND`, `RUN_ANY_IN_BACKGROUND`, and `standby-bucket`, plus system / OriginOS background-restriction shortcuts. Available under Tools → Settings → Shizuku Keep-Alive and General → Startup & Background.
- **5-tier proxy multiplier pill badge**: Parses multiplier tags in node names (`0.1x`, `2X`, `1.5倍`, `倍率:3`, `×2`, `x0.5`), hides `1x` (and values rounding to `1x` such as `0.999x` / `1.004x`) without altering titles, and avoids false positives on `x86`, `x64`, `X1`, `X01`, `X2`, `[1.2]`, `(2.0)`, `[12.25]`, and `2倍速`.
- **CI workflows for 0.9.8**: Updated cache workspaces (`plugins/bridge/rust`, `services/{host,door,cli,tunnel}`), `concord/tool/fetch_ca_bundle.sh`, `CARGO_FLCLASH_SKIP_CORE`, macOS `FlClashHost.app` + `Helpers/flc` verification, and rewritten upstream-sync guards.

### Planned Full Port (Phase 2 – Phase 4, not yet on `kirz-098`)

> [!NOTE]
> The remaining features from the legacy 0.9.7 `kirz` branch are scheduled for full porting in subsequent phases and are **not yet included** in `kirz-098`:

- **Phase 2 (planned)**: Proxy long-press inspection sheets (Config Info / IP Purity / Connectivity Check) and Connection Detail IP Info sheet.
- **Phase 3 (planned)**: Standalone Speed Test page and rebasing `patches/concord/0001-probe-speed-test.patch` onto the 0.9.8 Concord submodule (the patch file is kept unapplied in the repository for now).
- **Phase 4 (planned)**: Script lock in Rust `services/host` + `customProxyConfigs` preservation, multi-subscription aggregate profiles, single-node intake & landing chain, G1 standard routing template generator, and G3 custom profile YAML export.

> See **[KIRZ_FORK_NOTES.md](KIRZ_FORK_NOTES.md)** for full implementation details, audit fixes, and phase tracking.

## Download & Install

Until tagged releases are published on **[Veylune7/FlClash Releases](https://github.com/Veylune7/FlClash/releases)**, download builds from GitHub Actions artifacts (requires a GitHub login):

| Platform | Target / Format | Signing | Workflow | Artifacts (with `.sha256`) |
| --- | --- | --- | --- | --- |
| **Android** | `arm64-v8a` APK | Fixed Release key (strict guard) | [Kirz Build Android arm64 APK](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-android.yml) | `FlClash-Fork-v<ver>-<sha>-android-arm64-v8a.apk` |
| **Windows** | `x64` (`amd64`) Setup + Portable | Unsigned | [Kirz Build Windows x64](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-windows.yml) | `FlClash-Fork-v<ver>-<sha>-windows-amd64-setup.exe`<br>`FlClash-Fork-v<ver>-<sha>-windows-amd64-portable.zip` |
| **macOS** | Apple Silicon (`arm64`) & Intel (`amd64`) | Unsigned / unnotarized | [Kirz Build macOS (arm64 + amd64)](https://github.com/Veylune7/FlClash/actions/workflows/kirz-build-macos.yml) | `FlClash-Fork-v<ver>-<sha>-macos-<arch>.dmg`<br>`FlClash-Fork-v<ver>-<sha>-macos-<arch>.zip` |

### Platform & Coexistence Notes

- **Android**: Installs alongside upstream FlClash (`com.follow.clash`) with separate data storage. Deep links (`clash://`, `clashmeta://`, `flclash://`) remain enabled; choose your preferred handler in system Default Apps if multiple clients are installed.
- **Desktop (Windows / macOS / Linux) — Does NOT Coexist with Upstream**:
  - Desktop builds keep upstream's application ID, service names, and data directory in this phase, so installing will **overwrite upstream FlClash and share its data directory**.
  - **Windows**: Use the **portable `.zip`** (stores data in its own `portable` folder) to isolate from upstream. Dismiss SmartScreen via **More info → Run anyway** on first unsigned launch.
  - **macOS**: Back up your existing data directory before switching. Pick `arm64` for Apple Silicon or `amd64` for Intel. Because the build is unsigned/unnotarized, after copying to `/Applications` run:
    ```bash
    xattr -cr /Applications/FlClash.app
    ```
    or allow it in **System Settings → Privacy & Security**.
  - **Linux**: Back up your data directory before switching. For Linux packages or other architectures, see **[Upstream Releases](https://github.com/concord-net/FlClash/releases/latest)**.

<details>
<summary><strong>Build from source (0.9.8 toolchain)</strong></summary>

Pinned CI toolchain: [Flutter](https://docs.flutter.dev/get-started/install) `3.50.3`, [Rust](https://rustup.rs/) `1.100.0`, Android NDK `r28c` (plus NASM/LLVM/Inno Setup 6 on Windows; Xcode and Node.js on macOS). Do **not** run `tool/apply_concord_patches.sh` in Phase 0+1.

```bash
git clone --recursive -b kirz-098 https://github.com/Veylune7/FlClash.git
cd FlClash
bash concord/tool/fetch_ca_bundle.sh
flutter pub get
dart tool/package.dart android --arch arm64 --env stable
dart tool/package.dart windows --env stable
dart tool/package.dart macos --arch arm64 --env stable
```

</details>

## Usage & Automation

- **Import links** (`clash://`, `clashmeta://`, `flclash://`):
  ```text
  clash://install-config?url=<URL-encoded subscription link>
  flclash://install-module?url=<URL-encoded module address>
  ```
- **Android automation actions** (Tasker / MacroDroid / adb — scoped to `com.follow.clash.fork` so they never collide with upstream):
  ```text
  com.follow.clash.fork.action.START
  com.follow.clash.fork.action.STOP
  com.follow.clash.fork.action.TOGGLE
  com.follow.clash.fork.action.RESUME
  ```
  Example over adb:
  ```bash
  adb shell am start -a com.follow.clash.fork.action.TOGGLE
  ```
- **AI assistant (MCP)**: Inherited from upstream; see [MCP.md](MCP.md).

## Upstream Sync

[`.github/workflows/kirz-sync-upstream.yml`](.github/workflows/kirz-sync-upstream.yml) runs weekly (Mondays 01:17 UTC) and on manual dispatch to perform a standard 3-way merge from `concord-net/FlClash@main` into `kirz-098`, followed by post-merge invariant guards (Android identity, signing guard, Shizuku declarations, `services/host` update isolation, tile label, multiplier badge, and patch hygiene).

## License

Derived from **[concord-net/FlClash](https://github.com/concord-net/FlClash)** and released under the **[GNU General Public License v3.0 (GPL-3.0)](LICENSE)**. Please report fork-specific issues to **[Veylune7/FlClash Issues](https://github.com/Veylune7/FlClash/issues)** rather than upstream.
