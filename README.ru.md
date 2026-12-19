<h1 align="center">Ligents</h1>

<p align="center"><a href="README.md">English</a> · <b>Русский</b></p>

<p align="center">
  <a href="Package.swift"><img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-48576B?style=flat&amp;logo=apple&amp;logoColor=white&amp;labelColor=242932"></a>
  <a href="Sources/Ligents"><img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-D04930?style=flat&amp;logo=swift&amp;logoColor=white&amp;labelColor=242932"></a>
  <a href="LICENSE"><img alt="Apache License 2.0" src="https://img.shields.io/badge/Apache-2.0-4167A3?style=flat&amp;labelColor=242932"></a>
</p>

<p align="center">Лимиты, кредиты и время сброса для каждого аккаунта в меню macOS.</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/menu-dark.png">
    <img src="docs/assets/menu-light.png" width="324" alt="Меню Ligents с тарифами, кредитами и временем сброса лимитов трёх профилей">
  </picture>
</p>

## Первый запуск

Для сборки нужен Xcode со Swift 6. Для входа установи CLI сервиса в `/opt/homebrew/bin`, `/usr/local/bin` или `/usr/bin`.

```sh
make run
```

Команда установит и запустит `~/Applications/Ligents.app`. В строке меню нажми **—** → **Profiles…** → **Add Profile** → **Continue in browser**. Повтори для каждого аккаунта.

Проценты показывают остаток лимита. Под шкалой видно время сброса в твоём часовом поясе. Активный аккаунт при этом не меняется.

## Профили и уведомления

Открой профиль и нажми **Pin**. Он сразу поднимется наверх. Нажми на булавку со счётчиком, чтобы видеть только закреплённые профили. Ещё одно нажатие вернёт весь список.

Если у профиля есть только недельный лимит, в [настройках уведомлений](docs/assets/notifications.png) для него появится только **Week**.

| В открытом меню | Действие |
| --- | --- |
| `⇧⌘P` | Показать закреплённые или все профили |
| `⌘R` | Обновить лимиты |
| `⌘,` | Открыть настройки |

`swift test` запускает тесты на вымышленных профилях. `make dmg` собирает образ диска в `dist/`.

[Лицензия Apache 2.0](LICENSE) · [Уведомление об авторских правах](NOTICE)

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
