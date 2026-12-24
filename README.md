# Day Planner

Day Planner is a native iPhone app for planning today and tomorrow. It uses Swift 6, SwiftUI, SwiftData, and EventKit. See the [case study](https://tornikeshatberashvili.com/day-planner.html) for the design, engineering decisions, and preview evaluation.

<img src="https://tornikeshatberashvili.com/images/previews/replan-before.jpg" alt="Day Planner's Today timeline showing Study, Groceries, and an imported class" width="280">

## What it does

- Plan **Today** or **Tomorrow** with scheduled blocks and a list for unscheduled tasks. The **Now** card shows the active block and its remaining time.
- Long-press empty time to create a block. Drag over the upper or lower half of a neighbor to insert before or after it. The dragged block moves in 15-minute steps while its neighbors make room.
- Import timed Apple Calendar events for the selected day. The app checks for duplicates and scheduling conflicts locally.
- Save plans on-device. The app keeps edits in a draft until Save and retains the draft if a write fails.

AI planning is temporarily disabled by default. Developers can opt into the command or conversational preview in a Debug build. See [local AI setup](Docs/AIPlanning.md) and the [hosted preview guide](Docs/HostedPreview.md).

## Run locally

Open `DayPlanner.xcodeproj` in Xcode 26 or newer, choose an iPhone simulator, and run the shared **DayPlanner** scheme. The app targets iOS 17 and newer. The local planner runs without a backend or API key.

Use **Product → Test** on the same scheme to run the Swift and UI tests. Coverage includes scheduling conflicts, Calendar import, SwiftData persistence and migration, rollback, and add/edit/cancel flows. UI tests use an isolated in-memory store.

The backend fixtures run with Node.js 22 or newer.

```sh
node --test Backend/*.test.mjs
```

See [Architecture](Docs/Architecture.md) for the scheduling rules, persistence boundary, and AI review flow.
