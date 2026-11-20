# Day Planner

An iPhone daily planner built with Swift 6, SwiftUI, and SwiftData.

## Milestone 1: Plan Today and Tomorrow

The first milestone focuses on one job: creating a useful plan for today or tomorrow in under a minute.

- Add an item with the floating **+** button and a native sheet
- Swipe between **Today** and **Tomorrow**, with native page dots and Today selected by default
- Start each page with the day name and date, using the warm palette and open timeline layout from `day-planner-temp`
- Keep an item unscheduled for the selected day or assign a start time and duration
- See a vertical day timeline with arbitrary gaps, even before adding the first block
- Long-press empty timeline space to add a scheduled item, snapped to the nearest 15 minutes
- Hold and drag a timeline block to reschedule it, with 15-minute snapping, edge scrolling, and conflict protection
- Use clear AM/PM times throughout the timeline, active item, and native time picker
- See today's completed/total summary, tomorrow's planned total, and subtle section counts
- Edit, complete, unschedule, or delete any item
- See the active item in a focused **Now** card
- Persist the plan locally with SwiftData
- Reject overlapping scheduled items with a clear message
- Follow the system's light or dark appearance

The released manual-planning milestone deliberately excludes accounts, iCloud, Calendar, reminders, widgets, notifications, goals, points, and drag-and-resize interactions.

A **Plan my day** AI prototype is available in Debug simulator builds: describe Today or Tomorrow, review and edit proposed items, then apply them together. The OpenAI key stays in a local backend, outside the app. See [AI planning setup](Docs/AIPlanning.md) for the server command, tests, and production follow-up.

## Requirements

- Xcode 26 or newer (for the native glass button, with an iOS 17 fallback)
- iOS 17 or newer

Open `DayPlanner.xcodeproj`, choose an iPhone simulator, and run the `DayPlanner` scheme.

## Structure

```text
DayPlanner/
├── Models/          SwiftData entities
├── Data/            Container configuration and the persistence write boundary
├── Services/        Scheduling and timeline calculations
├── Theme/           Visual tokens
└── Views/           Day pager, add/edit sheet, and reusable UI
```

See [AGENTS.md](AGENTS.md) for development conventions and [Docs/Architecture.md](Docs/Architecture.md) for responsibilities and persistence decisions.

Use the shared scheme's Test action to run behavior, persistence, and UI flow tests. UI tests use an isolated in-memory store, so they do not alter a saved plan. Visual appearance should also be reviewed on a device in light and dark mode; screenshots are not used as automated layout assertions.

