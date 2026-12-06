---
title: Settings
description: Every setting in the settings panel, what it does and when it takes effect.
---

Open the settings with the sliders button in the title bar, or `Ctrl+,`
(`Cmd+,` on macOS). Each change is saved as soon as you make it, so there is
nothing to confirm. Close the panel with its close button or by clicking
outside it.

| Setting | Choices | Default | Takes effect |
| --- | --- | --- | --- |
| Open on | All, Projects, Apps, System | All | Next launch |
| Sorted by | Last used, Opened, Port, Project, Opened by | Last used | Next launch |
| UDP on launch | On, Off | Off | Next launch |
| Refresh every | 1 s, 2 s, 5 s, 10 s | 2 s | At once |
| Background motion | Full, Reduced, Off | Full | At once |
| Look inside WSL (Windows only) | On, Off | On | At once |
| Look inside Docker | On, Off | On | At once |
| Favourites | Any port numbers | 3000, 5173, 8080 | At once |

## Open on

The scope the list starts in. Switching scope with the controls under the
title bar still works as before; this only sets where it starts.

## Sorted by

The order the list starts in. **Last used** keeps whatever order the list was
in when Port Why closed. Choosing an order from the sort bar always updates
it, even when another option is selected here. Pick a specific order to
always start with it instead.

## UDP on launch

Whether UDP sockets are listed alongside TCP listeners from the start. The
**UDP** switch in the title bar still turns them on and off for the current
session.

## Refresh every

How often the list rescans while **Live** is on. A longer interval does less
work, which helps on battery. `F5` (`Cmd+R`) still rescans at any time.

## Background motion

How much of the backdrop moves.

- **Full**: drifting lights, grid and scan beam.
- **Reduced**: the same scene, redrawn a third as often.
- **Off**: nothing moves, and entrances and other flourishes are skipped.

With motion on, a port that opens while the list is up glitches into the deck,
and the card of a port that closes glitches out before the deck closes up.
With **Off**, or when more than six ports come or go at once, cards simply
appear and disappear.

If your system asks for reduced motion (on Windows: **Settings >
Accessibility > Visual effects > Animation effects** off), nothing moves
whatever is chosen here.

## Look inside WSL and Docker

These control whether Port Why follows forwarded ports to the process or
container behind them, as described in [Docker & WSL](../../guides/docker-wsl/).
With **Look inside WSL** off, ports forwarded from WSL show as
`wslrelay.exe`. With **Look inside Docker** off, ports published by a
container show as Docker's own forwarder (`com.docker.backend.exe`,
`docker-proxy` or Docker Desktop). Turn them off if you don't use WSL or
Docker, or to keep Port Why from running `wsl.exe` or `docker`. Changing
either one rescans from scratch.

**Look inside WSL** only appears on Windows.

## Favourites

The ports pinned to the favourites bar. Remove one with its ×, type a port
number into **add port** and press `Enter` to add one, or choose **Reset** to
go back to 3000, 5173 and 8080. The star on a card and the + in the
favourites bar do the same.

## Where settings are kept

| System | File |
| --- | --- |
| Windows | `%APPDATA%\Port Why\settings.json` |
| macOS | `~/Library/Application Support/Port Why/settings.json` |
| Linux | `$XDG_CONFIG_HOME/port-why/settings.json` (usually `~/.config/port-why/`) |

Favourites are kept in `favorites.json` in the same folder. A setting missing
from the file, or one Port Why does not recognise, falls back to its
default. Delete the file to reset everything.
