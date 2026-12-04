# Pulse for macOS

Pulse is a native macOS system monitor built with SwiftUI. It shows live CPU, memory, disk, network, GPU, and battery statistics.

[Download the latest Apple Silicon build](https://github.com/DaedricKnight/pulse-macos/releases/latest)

## Screenshots

| English · CPU cores | Svenska · Energi |
| --- | --- |
| ![Pulse performance dashboard in English](screenshots/pulse-en.png) | ![Pulse energy dashboard in Swedish](screenshots/pulse-sv.png) |

The screenshots show live macOS readings. Private process names and IDs are masked.

<details>
<summary>All 28 screenshots</summary>

| Screen | English | Svenska |
| --- | --- | --- |
| CPU · All cores | [English](screenshots/pulse-en.png) | [Svenska](screenshots/sv/cpu-cores.png) |
| CPU · Total | [English](screenshots/en/cpu-total.png) | [Svenska](screenshots/sv/cpu-total.png) |
| CPU · Processes | [English](screenshots/en/cpu-processes.png) | [Svenska](screenshots/sv/cpu-processes.png) |
| Memory · Total | [English](screenshots/en/memory.png) | [Svenska](screenshots/sv/memory.png) |
| Memory · Processes | [English](screenshots/en/memory-processes.png) | [Svenska](screenshots/sv/memory-processes.png) |
| Disks · Total | [English](screenshots/en/disks.png) | [Svenska](screenshots/sv/disks.png) |
| Disks · Processes | [English](screenshots/en/disk-processes.png) | [Svenska](screenshots/sv/disk-processes.png) |
| Network · Total | [English](screenshots/en/network.png) | [Svenska](screenshots/sv/network.png) |
| Network · Processes | [English](screenshots/en/network-processes.png) | [Svenska](screenshots/sv/network-processes.png) |
| Graphics · Total | [English](screenshots/en/graphics.png) | [Svenska](screenshots/sv/graphics.png) |
| Graphics · Processes | [English](screenshots/en/gpu-processes.png) | [Svenska](screenshots/sv/gpu-processes.png) |
| Resources | [English](screenshots/en/resources.png) | [Svenska](screenshots/sv/resources.png) |
| Energy | [English](screenshots/en/energy.png) | [Svenska](screenshots/pulse-sv.png) |
| Language | [English](screenshots/en/language.png) | [Svenska](screenshots/sv/language.png) |

</details>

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
