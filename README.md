# Pulse for macOS

Pulse is a native macOS system monitor built with SwiftUI. It shows live CPU, memory, disk, network, GPU, and battery statistics.

[Download the latest Apple Silicon build](https://github.com/DaedricKnight/pulse-macos/releases/latest)

## Screenshots

| English · Performance | Svenska · Energi |
| --- | --- |
| ![Pulse performance dashboard in English](screenshots/pulse-en.png) | ![Pulse energy dashboard in Swedish](screenshots/pulse-sv.png) |

The screenshots show sample readings.

## Features

- One-minute charts for overall CPU and per-core utilization, memory and swap, disk and network throughput, and GPU activity.
- Process lists ranked by CPU, memory, disk activity, network traffic, and GPU activity where the Mac exposes the relevant counters.
- An Energy tab with CPU power attributed to processes, session energy, GPU activity, sleep assertions, and a 12-hour battery charge history collected by Pulse.
- Russian, English, and Swedish interfaces. Change the language from the **Language** tab.

## Requirements

Pulse requires macOS 14 or later. The prebuilt application targets Apple Silicon. Some readings depend on the hardware and the counters that macOS makes available.

## Build from source

With Xcode installed and selected as the active developer directory, run:

```sh
./build.sh
open build/Pulse.app
```

The script builds for the Mac's native architecture and signs the bundle locally. The prebuilt application is ad-hoc signed.
