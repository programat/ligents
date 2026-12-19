<h1 align="center">Ligents</h1>

<p align="center"><b>English</b> · <a href="README.ru.md">Русский</a></p>

<p align="center">
  <a href="Package.swift"><img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-48576B?style=flat&amp;logo=apple&amp;logoColor=white&amp;labelColor=242932"></a>
  <a href="Sources/Ligents"><img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-D04930?style=flat&amp;logo=swift&amp;logoColor=white&amp;labelColor=242932"></a>
  <a href="LICENSE"><img alt="Apache License 2.0" src="https://img.shields.io/badge/Apache-2.0-4167A3?style=flat&amp;labelColor=242932"></a>
</p>

<p align="center">See remaining limits, credits and reset times for each account in the macOS menu bar.</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/menu-dark.png">
    <img src="docs/assets/menu-light.png" width="324" alt="Ligents showing plans, credits and reset times for three profiles">
  </picture>
</p>

## Get started

Build with Xcode and Swift 6. To sign in, install the service’s CLI in `/opt/homebrew/bin`, `/usr/local/bin` or `/usr/bin`.

```sh
make run
```

This installs and opens `~/Applications/Ligents.app`. Click **—** in the menu bar, then choose **Profiles…** → **Add Profile** → **Continue in browser**. Repeat for each account.

Each percentage shows how much you have left. The time below it is the next reset in your time zone. Checking a profile leaves your active account unchanged.

## Profiles and alerts

Open a profile and click **Pin** to move it to the top. Click the pin count to show only pinned profiles. Click again to bring the rest back.

If a profile has only a weekly limit, its [notification settings](docs/assets/notifications.png) show just **Week**.

| With the menu open | Action |
| --- | --- |
| `⇧⌘P` | Toggle between pinned and all profiles |
| `⌘R` | Refresh limits |
| `⌘,` | Open settings |

`swift test` runs the tests with sample profiles. `make dmg` builds a disk image in `dist/`.

[Apache 2.0](LICENSE) · [Notice](NOTICE)

```text
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⣿⣿⡇⢸⣧⠀⠀⡄⢰⡀⣦⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⣿⡿⣸⣿⣿⠀⢨⠇⣿⡇⢹⡆⠘⡄⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⢀⡄⡜⠀⠀⠀⠀⠀⢢⢹⣳⣿⣿⡏⢀⠞⣪⣶⡿⣾⡇⡴⣿⡀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⢠⣾⠁⣿⠀⠀⢰⠀⢠⠸⣥⢿⣿⠟⠁⡰⢞⡋⠁⢁⠀⢡⣵⣿⣗⠀⢀⣴⠶⡄
⠀⠀⠀⠀⢀⠀⡈⣷⡀⣿⠀⡄⠸⠆⢘⢾⣿⠟⠁⠀⣠⣦⠈⠡⢀⡾⣾⣾⣿⣿⠟⠀⣼⣯⣿⣏
⠀⠀⠀⠀⢘⠀⠛⠚⠓⠿⠇⢿⣄⢈⣄⣿⣧⣴⣶⣼⣿⣻⣭⣽⣷⣾⡿⢟⣫⣴⠇⠀⣿⣿⣿⡟
⠀⠀⠀⢼⠼⠗⢉⣉⡀⠶⠀⢀⣷⣿⣿⣾⣿⣿⣿⣿⣿⣿⣿⣿⣻⣽⣾⣿⣿⣛⣴⢾⣿⣿⡿⠁
⠀⠀⠀⠘⢵⣦⣼⣿⠿⣠⣭⣼⣿⣿⣯⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣻⣾⣿⣿⣼⣾⡿⠁⠀
⠀⠀⢀⠀⠢⣿⣿⣷⣿⣿⣿⣿⣿⣿⡿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⠃⣡⠀⠀⠀
⠀⠀⠸⣯⡆⢤⢭⣛⡻⢿⣿⣿⣿⣿⣤⣜⣿⣿⣿⣿⡿⠟⢻⣿⣿⣿⣿⣿⣿⣿⣷⢹⣿⡆⠀⠀
⠀⠀⠀⠿⣯⣿⣟⢿⣿⣿⣿⣿⣿⣿⣿⡿⠟⢛⣩⡤⢖⣵⣿⣿⣿⣿⡿⠿⠛⠛⠉⠉⠉⠀⠀⠀
⠀⠀⠀⠀⠈⠙⠿⣾⢿⢟⣿⣿⣿⣿⣧⣄⣛⣩⣭⣾⡿⠟⠛⠋⠉⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⢿⣿⣿⣿⣿⣿⣿⡿⠟⠁⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠙⢻⣿⠿⠛⠁⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
```
