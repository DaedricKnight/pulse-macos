# Pulse for macOS

Pulse is a native macOS system monitor built with SwiftUI. It shows live CPU, memory, disk, network, GPU, and battery statistics.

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
open 'build/Пульс.app'
```

The script builds for the Mac's native architecture and signs the bundle locally. The prebuilt application is ad-hoc signed.
