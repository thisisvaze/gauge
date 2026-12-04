<p align="center"><img src="docs/logo.svg" width="128" alt="gauge logo"></p>

# gauge

A small macOS menu bar app that shows how much memory, disk and CPU you're using, and what's taking it up.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/gauge-dark.png">
    <img src="docs/gauge-light.png" width="640" alt="gauge open from the menu bar: 21 GB of 32 GB memory used, 241 GB of 995 GB disk free, 23% CPU used, and the top apps by memory, with the pointer on Google Chrome's Quit button">
  </picture>
</p>

The icon is two bars by default - memory on the left, disk on the right. Memory turns orange or red when macOS reports memory pressure, disk turns red once it's over 90% full. Right-click the icon to also show CPU, GPU and Battery bars in the menu bar.

## Memory

- Used out of total, split into apps, wired and compressed, plus the pressure level and a recent-history sparkline
- Your top apps by memory. Helpers count toward their app and XPC services toward the app they work for, so Safari's tabs show up under Safari
- Command line tools like `node` or `claude` get their own row, with the command and the folder they're running in
- Click an app to switch to it. Hover a row to quit it, or right-click it to force quit. If it's still running 10 seconds after Quit, gauge force quits it - unless the app opened a window to ask you something, like Save changes?
- macOS's own processes are never offered

## Storage

- Free space out of total
- The biggest apps, files and folders (500 MB and up) in Applications and your home folder, with when you last opened them
- Click any folder to drill down inside it right in gauge, or switch to **Safe to clear** to move safe rebuildable caches (Xcode build data, old iOS versions, Simulator caches, Homebrew, npm, uv, pip) to the Trash
- Show in Finder or Move to Trash

## CPU & GPU

- Total CPU used across your cores, split into user and system, plus current GPU utilization and a recent-history sparkline
- Your top apps and command line tools by CPU, with the same click-to-switch and Quit actions

## Battery & Network

- Battery percentage, live wattage, time remaining, health, cycle count and top apps by energy impact (CPU + wakeups + GPU energy) on laptops
- Live download and upload speed across your hardware interfaces, recent-history sparkline and top apps by live bandwidth (sampled only while the Network tab is open)

Right-click the icon for Menu Bar bars, opt-in Alerts (memory pressure, low disk, sustained high CPU, low battery), Activity Monitor, Storage Settings, Open at Login, Check for Updates and Quit.

## How light it is

Measured on an M5 Pro with macOS 27.2, gauge sitting in the menu bar:

| | |
|---|---|
| Memory | 54 MB |
| CPU | 0.18% on average (0.21 s of CPU time in 2 minutes) |
| App size | 1.7 MB (711 KB to download), Apple silicon and Intel |
| Code | 2,086 lines of Swift, no dependencies |

- Memory, CPU, battery, interface network totals and per-app energy come straight from the kernel, no `ps` or `top` running in the background
- Per-app network bandwidth (`nettop`) runs only while the window is open on the Network tab
- The icon updates every 5 seconds with a bit of slack so macOS can group the wakeups with others, and free disk space is only checked once a minute. With CPU or GPU bars in the menu bar it updates every 2 seconds instead
- The window refreshes every 2 seconds only while it's open, and its views are thrown away when it closes
- The storage scan is one low priority `du` run that only reports things over 100 MB. It's saved to disk so it doesn't run again on every launch

## Install

Download [gauge.zip](https://github.com/thisisvaze/gauge/releases/latest/download/gauge.zip), unzip it and drag gauge.app to Applications. Runs on macOS 13 or later, Apple silicon and Intel. After that gauge keeps itself up to date: once a day it checks GitHub for a new release, and if there is one it installs it and restarts. You can also right-click the icon and choose **Check for Updates…** at any time.

### Build it yourself

Needs Xcode 26 (Swift 6.2).

```sh
git clone https://github.com/thisisvaze/gauge.git
cd gauge
./bundle.sh install
```

That builds a release, copies gauge.app to /Applications and opens it. `./bundle.sh` on its own just builds `build/gauge.app`, and `./bundle.sh release` makes the universal, notarized `build/gauge.zip` (set `NOTARY_PROFILE` first, see the top of the script). Builds you make yourself don't update themselves, since they aren't signed like the releases.

### Full Disk Access

For a complete storage scan, give gauge Full Disk Access in System Settings > Privacy & Security (the app has a button that takes you there). When you build it yourself, `bundle.sh` signs with your Apple Development certificate if you have one, so the permission sticks across rebuilds. Without one it signs ad hoc, and you may have to allow it again after each build.

## Tests

```sh
swift test
```

## License

[MIT](LICENSE)
