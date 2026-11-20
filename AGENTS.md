# Day Planner

## Product and platform

- Keep the app focused on planning Today and Tomorrow.
- Use Swift 6, SwiftUI, SwiftData, and native Apple APIs.
- Do not add third-party packages without asking.

## Code and UI

- Keep views small. Separate presentation, draft state, scheduling rules, and persistence.
- Keep all persistent mutations in `PlannerStore`; views must not mutate or save models directly.
- Use one concrete persistence service while there is one implementation. Add abstractions when a real second use requires them.
- Use value drafts for add/edit sheets. Cancel must discard the draft, and failed saves must keep it available.
- Keep the planner's warm palette in named asset-catalog colors with matching dark variants. Use Dynamic Type and native controls, and keep sheets readable in both appearances.
- Use structured, cancellable tasks for lifecycle work. Avoid arbitrary delayed callbacks for layout or focus.
- Preserve the selected day's context when opening a sheet, even if the pager or clock changes.

## Persistence

- Every persistent model has a stable UUID and automatic `createdAt`/`updatedAt` timestamps.
- Updates advance `updatedAt` without changing `createdAt`; no-op edits preserve both.
- Save explicitly and report failures. Roll back failed writes; never silently discard errors or delete a store to recover from an opening failure.
- Keep `cloudKitDatabase: .none` explicit until sync is implemented. Keep required attributes defaulted and avoid persistent unique constraints.
- Treat schemas shipped to TestFlight or the App Store as immutable. Version released schema changes and test migration from every supported release.
- Unshipped development changes do not require permanent schema versions. Test compatibility with existing development data when changing stored properties.
- Keep persistence decisions documented in `Docs/Architecture.md`.

## Verification

- Build meaningful structural, behavioral, and persistence changes before finishing.
- Use targeted tests for behavior, risky logic, and data integrity. Keep existing tests.
- Leave final visual validation to the user. Do not add screenshot assertions or layout regression suites solely for appearance changes.
- Keep UI tests focused on real flows: day selection, adding, editing, cancellation, and keyboard behavior.
