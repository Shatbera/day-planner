# Day Planner

Day Planner is a native iPhone app for planning today and tomorrow. It uses Swift 6, SwiftUI, SwiftData, and EventKit. See the [case study](https://tornikeshatberashvili.com/day-planner.html) for the design, engineering decisions, and preview evaluation.

<img src="https://tornikeshatberashvili.com/images/previews/replan-before.jpg" alt="Day Planner's Today timeline showing Study, Groceries, and an imported class" width="280">

## What it does

- Plan **Today** or **Tomorrow** with scheduled blocks and a list for unscheduled tasks. The **Now** card shows the active block and its remaining time.
- Long-press the timeline to create a block, or drag a block to a new time with 15-minute snapping and overlap checks.
- Import timed Apple Calendar events for the selected day. The app checks for duplicates and scheduling conflicts locally.
- Save plans on-device. The app keeps edits in a draft until Save and retains the draft if a write fails.

In the optional AI development preview, **Plan my day** and **Replan** turn a plain-language request into an editable schedule draft. The Node.js backend validates proposed changes, and the app checks them against the current schedule before applying the approved draft. The preview uses separate backend configuration. See [local AI setup](Docs/AIPlanning.md) and the [hosted preview guide](Docs/HostedPreview.md).

## Run locally

Open `DayPlanner.xcodeproj` in Xcode 26 or newer, choose an iPhone simulator, and run the shared **DayPlanner** scheme. The app targets iOS 17 and newer. The local planner runs without a backend or API key.

Use **Product → Test** on the same scheme to run the Swift and UI tests. Coverage includes scheduling conflicts, Calendar import, SwiftData persistence and migration, rollback, and add/edit/cancel flows. UI tests use an isolated in-memory store.

The backend fixtures run with Node.js 22 or newer.

```sh
node --test Backend/*.test.mjs
```

See [Architecture](Docs/Architecture.md) for the scheduling rules, persistence boundary, and AI review flow.
