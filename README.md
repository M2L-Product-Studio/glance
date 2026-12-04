<div align="center">

<img src="assets/logo.png" width="128" alt="Glance logo">

# Glance

**CPU and RAM at a glance, right in your macOS menu bar.**

Native Swift · no Dock icon · no dependencies · ~160 KB

A product by [M2L Product Studio](https://m2l.studio)

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-111?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white)
![Universal](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-2AA8F2)
![License: MIT](https://img.shields.io/badge/license-MIT-6BF0B8)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/preview-dark.png">
  <img src="assets/preview-light.png" width="480" alt="Glance in the menu bar with its panel open: CPU, memory, pressure and swap on top, then the apps using the most CPU, with a quit button on the hovered row">
</picture>

<sub>Illustrative values.</sub>

</div>

---

## Why

Most system monitors do a lot: graphs, sensors, network, disks, widgets. Glance does one thing.
It shows how busy your CPU is and how much memory you're using, and it stays out of the way.

- **Just numbers.** `CPU 12%  RAM 68%` in the menu bar.
- **What's using it.** Click for a panel with the apps using the most CPU or memory, helper processes grouped under their app, and a button to quit an app on hover.
- **Native and tiny.** Pure AppKit, no Electron, no SwiftUI, no frameworks to download. The binary is ~160 KB.
- **Reads straight from the kernel.** Mach `host_statistics` and `sysctl`. No spawning `top` or `vm_stat`.
- **Memory the way Activity Monitor counts it.** Used = App + Wired + Compressed, plus memory pressure and swap.
- **Sleeps when you do.** Sampling stops when the screen sleeps, the Mac sleeps or you switch users.
- **Open at Login** built in, using the modern `SMAppService` API.

## Install

### Homebrew

```bash
brew tap m2l-product-studio/tap
brew trust m2l-product-studio/tap
brew install --cask glance
```

`brew trust` is a one-time approval Homebrew asks for any tap outside its official repository.
Update later with `brew upgrade --cask glance`.

### Download

Grab `Glance-x.y.z.zip` from the [latest release](https://github.com/M2L-Product-Studio/glance/releases/latest),
unzip it and drag `Glance.app` to `/Applications`.

### Build from source

You need the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/M2L-Product-Studio/glance.git
cd glance
make install
```

This builds a universal app, copies it to `/Applications/Glance.app` and opens it.

Other targets:

| Command        | What it does                                   |
| -------------- | ---------------------------------------------- |
| `make app`     | Builds `build/Glance.app`                      |
| `make run`     | Builds and launches it from `build/`           |
| `make install` | Builds and installs to `/Applications`         |
| `make zip`     | Builds the release zip and prints its SHA-256  |
| `make preview` | Regenerates the README screenshots from the panel code |
| `make notarize` | Signs with Developer ID and notarizes (maintainers, see [docs/SIGNING.md](docs/SIGNING.md)) |
| `make release` | Publishes a GitHub release and bumps the Homebrew cask (maintainers) |
| `make clean`   | Removes build output                           |

> **First launch (any method):** Glance is not notarized by Apple yet, so macOS blocks it the first time.
> Open **System Settings › Privacy & Security** and click **Open Anyway**, or run
> `xattr -dr com.apple.quarantine /Applications/Glance.app`.

## Resource usage

Measured on an Apple Silicon Mac running macOS 27:

| | |
| --- | --- |
| Memory | ~20 MB |
| CPU, values steady | ~0.3% |
| CPU, values changing, 3 displays | ~1% |
| Extra while the panel is open | ~5 ms per sample, every 2 s |

Almost all of the CPU cost is macOS redrawing the menu bar item, not reading stats.
It grows with the number of displays, because every display has its own copy of the menu bar.
To keep it down, Glance:

- redraws only when a displayed number actually changes,
- ignores CPU jitter under 3 points (catching up within 10 s),
- hands the menu bar a pre-rendered bitmap for each screen scale, so nothing gets resampled.

The list of apps is only collected while the panel is open. When it closes, Glance drops everything it knew about other processes.

The sampling interval lives in [`AppDelegate.swift`](Sources/Glance/AppDelegate.swift) (`interval`, 2 s by default).

## How it works

| Metric        | Source                                                              |
| ------------- | ------------------------------------------------------------------- |
| CPU           | `host_statistics(HOST_CPU_LOAD_INFO)`, tick delta between samples   |
| Memory used   | `host_statistics64(HOST_VM_INFO64)`: (internal − purgeable) + wired + compressor pages |
| Pressure      | `sysctl kern.memorystatus_vm_pressure_level`                         |
| Swap          | `sysctl vm.swapusage`                                               |
| Top apps      | `proc_listallpids` + `proc_pid_rusage`: memory footprint (like Activity Monitor) and CPU time delta, as a share of the whole machine |
| App grouping  | The process's responsible app, falling back to its parent chain    |

Only your own processes are readable without admin rights, so system daemons running as root are not in the list.

```
Sources/Glance/
├── main.swift          # App entry point (accessory app, no Dock icon)
├── AppDelegate.swift          # Menu bar item, timer, panel
├── PanelViewController.swift  # The panel: summary, CPU / Memory switch, top apps
├── AppRowView.swift           # One app row, with the quit button on hover
├── ProcessMonitor.swift       # Per-process CPU and memory, grouped by app
├── StatsView.swift            # Label / value rows of the summary
└── SystemStats.swift          # Kernel reads for CPU, memory, pressure, swap
```

## Contributing

Issues and pull requests are welcome. Glance is meant to stay small, so before you add a feature,
ask whether it fits "CPU and RAM at a glance". Forks that take it somewhere else are just as welcome.

To regenerate the app icon after editing `assets/logo.svg`:

```bash
swift scripts/make-icon.swift
```

## License

[MIT](LICENSE) © [M2L Product Studio](https://m2l.studio)

<sub>Built by [M2L Product Studio](https://m2l.studio): we build digital products with speed, clarity and scale.</sub>
