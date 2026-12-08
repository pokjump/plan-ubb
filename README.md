# Plan UBB

A native macOS app with desktop widgets that shows your class timetable from [plany.ubb.edu.pl](https://plany.ubb.edu.pl), the official schedule site of the University of Bielsko-Biala (UBB).

The schedule is read live from the timetable web page, so what you see in the app always matches the site.

## Features

- **Live data** parsed straight from the timetable HTML page, refreshed automatically every hour and after waking the Mac.
- **Full names** of subjects, lecturers (with academic titles) and rooms (with descriptions from the legend).
- **Exact times**, including irregular ones like 12:35 to 14:05, plus notes such as lecturer changes and room moves.
- **Automatic date**: opens on the current week and jumps to the next one on a free weekend.
- **Now and Next** cards with a live countdown and a progress bar for the ongoing class.
- **Countdowns on widgets**: minutes left until the current class ends, or until the next one starts.
- **Week view** with one column per day, today highlighted, and a detail popover for every class.
- **Menu bar item** showing the next class and room at a glance.
- **Stays out of the Dock**: closing the window keeps the app running in the background. Open it again from the menu bar or by clicking a widget.
- **Widgets** in small, medium, large and extra large sizes. They update at the start and end of every class and fetch fresh data on their own, even when the app is closed.
- **Group picker**: choose your faculty, field, degree, semester and group from the same list as on the website, or paste a plan ID.
- **Readable group names**: `Inf/S/Ist/5sem/3gr/a/SI` is shown as *Informatyka, I stopień · Semestr 5 · Grupa 3a · spec. SI*.

## Requirements

- macOS 14 Sonoma or later
- Xcode 15 or later to build
- An Apple Development certificate (a free Apple ID account is enough)

## Building

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
xcodegen generate
open PlanUBB.xcodeproj
```

Before building, replace the team ID `YMC38X248V` with your own in:

- `project.yml` (`DEVELOPMENT_TEAM`)
- `Shared/Models.swift` (`AppConfig.appGroup`)
- `PlanUBB/PlanUBB.entitlements` and `PlanWidget/PlanWidget.entitlements`

Then build and install with:

```bash
./scripts/install.sh
```

The script builds a release version, copies it to `/Applications` and restarts the widget service, so widgets pick up the new version right away. To add a widget, right click the desktop, choose **Edit Widgets** and search for **Plan UBB**.

## Choosing your timetable

Open **Settings** (⌘,) and pick your group step by step: faculty, mode of study, field, degree, semester and group. The list is loaded live from the website, so new groups show up automatically.

You can also paste the address of a plan, for example:

```
https://plany.ubb.edu.pl/plan.php?type=0&id=146185
```

or just the number after `id=`.

## Versioning

The version is set automatically at build time as `1.0.N`, where `N` is the number of commits in the repository.

## How it works

The timetable page draws every class as an absolutely positioned block on a time grid. The app reads the grid geometry (top offset and pixels per hour) and converts each block's position and height into start and end times, rounded to five minutes. When a block contains an explicit time range, that value wins. Subject names come from the page legend, and lecturer names are looked up once from their own timetable pages and cached.

Data is stored in a shared App Group container, so the app and the widgets use the same cache.

## Project structure

| Folder | Contents |
| --- | --- |
| `Shared` | Models, HTML parser and the networking service used by both targets |
| `PlanUBB` | The main app: window, menu bar item and settings |
| `PlanWidget` | The WidgetKit extension |

## Disclaimer

This is an unofficial project and is not affiliated with the University of Bielsko-Biala. It only reads publicly available timetable pages.
