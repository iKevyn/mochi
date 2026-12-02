<p align="center">
  <img src="Resources/Brand/AppIcon-Default.png" width="160" alt="Mochi app icon">
</p>

# Mochi — a personal fork of [Vorssaint](https://github.com/vorssaint/vorssaint-utils)

Mochi is my personal, daily-driver build of **Vorssaint**, the open-source macOS
menu bar toolkit by the Vorssaint project
([vorssaint/vorssaint-utils](https://github.com/vorssaint/vorssaint-utils),
GPL-3.0-or-later). It is a snapshot of my fork, shared to show the work.
It is **not** an official Vorssaint build and is not endorsed by the
Vorssaint maintainers. For the real thing, use upstream.

The upstream README is kept as [UPSTREAM_README.md](UPSTREAM_README.md).

## What is different from upstream

- **Rebrand to Mochi.** New name, app icon, menu bar glyph and mascot; strings
  across all locales say "Mochi" instead of "Vorssaint".
- **Glass look.** The Dynamic Island, the Command Bar and the notification
  cards use a Dock-style glass material that follows the system Liquid Glass
  setting (Clear or Tinted), with an adjustable dim for the opened island.
  Flat pastel palette (lavender / sakura), rounded type, no gradients.
- **Clock and weather on the island.** When nothing is playing, the resting
  island shows the date and time or the current weather (Open-Meteo).
- **Calls on the island.** Ongoing WhatsApp / FaceTime calls show a strip with
  the call timer, mute, hang up and a volume shortcut to the mixer.
- **"Pingo" notifications.** Notifications drip out of the island (or the
  Dock) as compact cards; hovering opens the full message. Music lyrics can
  play line by line inside the island, and the Spotify cover is used as the
  notification picture.
- **Animation styles.** Five island motion styles (Default, Jelly, Soft, Fast,
  Drop) with a "Try it" button in Settings.
- **Gestures.** Two-finger swipe moves between island pages; a three-finger
  double swipe down opens the notifications.
- **"zapdaemon" mascot.** A small pixel-art devil from one of my own apps,
  available as an island companion style next to the upstream mascots.
- **Claude Code integration.** An optional hook binary
  (`Tools/fork/mochi-claude.swift`) lets Claude Code sessions ask for attention
  on the island. Off by default.
- **Command Bar extras.** Ask Claude Code or search the web with the typed text.
- **Dock divider.** An optional line drawn to match the system Dock separator.
- **Trimmed build.** Only a curated set of features ships (island,
  notifications, lyrics, brightness, system monitor, shelf, mixer, clipboard,
  Command Bar, screenshot / OCR / screen recording and a few utilities).
  Everything else is hidden from Settings and never starts. The menu bar icon
  opens a compact popover with Music / Notices / Clipboard / System / Tools tabs.
- **Native Settings.** Settings pages restyled to look like macOS System
  Settings, with a live island preview.
- **Optimized dev build.** `./build.sh --dev` compiles with `-O` instead of
  `-Onone`, since this is the build I run every day.

Some pages (the island "Home" cards for an Echo speaker and a to-do list) talk
to small companion apps of mine over `127.0.0.1`. Those apps are not part of
this repository; without them the cards simply stay hidden.

## Build

Requirements: Apple Silicon Mac, macOS 14 or newer, Xcode Command Line Tools.

```sh
./build.sh --dev            # build the Mochi app
./build.sh --dev --install  # build, install to /Applications/Mochi.app and launch
```

Only the `--dev` variant is the Mochi build. Running `./build.sh` without
`--dev` produces the upstream release variant, which you should not
redistribute under the Vorssaint name (see [TRADEMARKS.md](TRADEMARKS.md)).

Note: some UI strings added by the fork are in Brazilian Portuguese.

## License

Mochi is licensed under the **GNU General Public License v3.0 or later**, the
same license as upstream. See [LICENSE](LICENSE).

- Based on [Vorssaint](https://github.com/vorssaint/vorssaint-utils),
  copyright 2026 Vorssaint and its contributors. Upstream copyright and SPDX
  notices in the source files are kept as is.
- Changes in this fork by **Kevyn Jesus**, also under GPL-3.0-or-later.
- The Vorssaint name, logo and look belong to the Vorssaint project and are
  covered by [TRADEMARKS.md](TRADEMARKS.md), not by the GPL. Mochi uses its own
  name and icon and is not affiliated with or endorsed by Vorssaint.
