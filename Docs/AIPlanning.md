# AI planning development milestone

Both AI planning flows are temporarily disabled by default. To exercise the timeline command in a Debug build, set `DAY_PLANNER_ENABLE_PLAN_COMMAND=1` in the scheme’s Run environment. The action shows **Plan my day** on an empty day and **Replan** when that day has saved blocks. It submits one instruction to `/v1/replan` and returns to the timeline with a draft when there are valid edits to review. Use `DAY_PLANNER_ENABLE_AI_PLANNER=1` to exercise the conversational preview instead.

The command flow uses one model call to interpret the instruction. The backend can swap two blocks and shift flexible conflicts around fixed commitments using their saved durations. The command can resize a block that was in progress when submitted, keeping its original start and an end time in the future. Imported events anchor general replans. A direct request can move or resize the named imported block, and Apply saves the edit to Day Planner’s local copy. The app validates the draft again at review and Apply. An empty result returns to the timeline without opening a review.

`PlannerRoutineSummary` uses the last 14 days with saved blocks before Today. It looks for titles repeated across distinct weekdays or weekend days and records typical start times and durations for scheduled blocks. Completion is ignored. The app caches the compact summary in local defaults and checks it on foregrounding, on a local day change, and before sending a command. The timeline command can pass up to eight patterns to OpenAI alongside the current request and schedule. Commands and current commitments take priority. Set `DAY_PLANNER_ENABLE_ROUTINE_SUMMARY=0` in the Xcode scheme’s Run environment to compare Debug builds with the summary disabled.

## Conversational preview

The **Plan my day** action drafts additions, moves, duration changes, and removals for the selected Today or Tomorrow. Both days’ saved blocks are sent to OpenAI so the other day can provide context. For example, open Tomorrow and ask to copy Today’s blocks. The selected day is the destination. The other day is read-only and copies start as new incomplete items. A successful generation closes the sheet and shows changes on the timeline. Edited blocks show their prior time or duration. Removals appear above the timeline with their original times, including when a new block uses the same slot. Clarification stays in the request sheet.

During review, the planner shows the captured day and allows vertical scrolling. Tap a suggestion to edit it or remove it from the draft. Hold and drag a scheduled suggestion to change its time. Undoing a suggested edit or removal restores the saved block to the preview. The pager, add button, and long-press creation on empty timeline space return after review. **Apply** and **Discard** float above the bottom edge using native glass on iOS 26 and standard button styles on earlier releases. Apply re-fetches and validates the entire plan before saving once. If it fails, an alert explains the problem and the draft stays available. Discard clears the in-memory draft and returns to normal planning.

**Adjust** opens the same composer from review. It sends the original request, its clarification answers, the current draft, and the adjustment request. The four most recent successful adjustments supply additional context. The backend merges edits by ID into the draft, validates the final schedule, and returns it for review. Cancel, a failed adjustment, or a clarification leaves the previous draft available. A successful adjustment still needs Apply to save.

The backend prompt gives general planning guidance: interpret intent, build a coherent day, account for practical supporting steps and dependencies, and balance focused effort with recovery and flexible time. It allows sensible splitting and grouping while preserving requested total durations. It does not prescribe activities, session lengths, or a fixed default planning window. Explicit constraints, existing commitments, and the output/scheduling contract remain authoritative. Notes explain meaningful assumptions rather than repeating time ranges or generic estimate advice. Prompt changes take effect only after the backend is redeployed.

The scheduling preference **Plan with no gaps** remains in the prompt, with explicit user constraints and existing commitments taking precedence.

A request to add activities fits them around saved items. A general replan moves future flexible blocks and can schedule unfinished items from the unscheduled list. Resize, unschedule, and removal require an explicit request. **Replan from now** applies to Today. An unchecked earlier block alone gives no evidence that the user missed it. When the user identifies a missed or in-progress block to move, the planner moves that saved block to a later time today and keeps its ID. Completed blocks are protected. When the target is unclear, the planner asks a focused question in the request sheet and uses the answer alongside the original request.

The planner estimates flexible details and drafts whenever it can. A request for more time on a named editable block delegates the amount unless the user specifies it. The planner chooses a feasible increase and keeps the block’s original start unless the user authorizes a move. A clarification reply such as “30 minutes more” extends the duration of the original block while preserving the rest of the request.

The private preview uses `OPENAI_MODEL=gpt-6-luna` by default. For clients that opt into intent checks, the backend first extracts explicit tasks, time windows, durations, ordering, and saved-block changes with low reasoning effort. A second request creates the schedule with medium reasoning. The backend checks it against the extracted requirements and tries one correction if time remains. Clients without the capability flag retain the single-pass response. Unscheduled saved items are accepted whether older builds omit the start or newer builds send it as null.

## Run locally

Requires Node.js 22 or newer; the backend uses built-in HTTP and fetch, with no package installation.

1. Copy `.env.example` to `.env.local` if the local file does not already exist.
2. Put the development key in `.env.local` as `OPENAI_API_KEY`. Keep this file private and ignored by Git. The optional `OPENAI_MODEL` defaults to `gpt-6-luna`.
3. From the repository root, run:

```sh
node --env-file=.env.local Backend/server.mjs
```

4. Set `DAY_PLANNER_ENABLE_AI_PLANNER=1` in the DayPlanner Debug scheme’s Run environment. Run the app on an iPhone simulator, open Today or Tomorrow, and tap **Plan my day**.

Example request:

> Tomorrow I have class from 2 to 4 PM. I need one hour of Python and 30 minutes for groceries. Keep the evening after 6 PM free.

The backend listens only on `127.0.0.1:8787`. The simulator's default endpoint is `http://localhost:8787/v1/plan`. The Mac must remain running for this local setup. A physical iPhone cannot use this loopback endpoint. A Debug-only `DAY_PLANNER_API_URL` environment override supports transport/UI tests. Only Debug has the narrow ATS local-network exception.

The API key is loaded by the Node process, never by Swift or an Xcode build step. The root env file and Backend directory are not app resources. Do not put `OPENAI_API_KEY` in Xcode settings, an app Info.plist, or the app bundle.

## Boundaries and failures

`AIPlanningService` sends context through `URLSession` to the backend, never directly to OpenAI. The backend uses the Responses API with a strict JSON schema, `store: false`, bounded input/output, a timeout, cancellation on disconnect, and local request/concurrency limits. It rejects browser origins and never logs prompts, keys, or provider bodies. `store: false` disables response storage; it is not a claim of zero retention by the provider.

The provider proposes values and the backend checks time bounds, overlaps, and whether the draft fulfills the extracted intent. The intent pass interprets natural language, so command-level examples are needed to measure how often that interpretation matches the user’s request. `PlannerStore` remains authoritative for local-calendar/DST placement and persistence. The request stays in its sheet if generation fails. Apply checks the current saved schedule again before writing.

Apply re-fetches the day's items, compares each revision target to the original saved version, and checks the final schedule before saving the batch once. Failed saves roll back and keep the proposal available. Moves and resizes retain the original item's UUID, creation time, and completion state, and advance its update time. Drafts and snapshots live in memory, so the change requires no SwiftData migration.

## Verification

To evaluate the timeline command with six synthetic schedules, run:

```sh
node --env-file=.env.local Backend/replan-eval.mjs
```

This sends six live model requests through a local instance of `/v1/replan`. The JSON report includes
the expected-outcome checks, additional edits, fixed-block preservation, end-to-end latency, and
provider token usage. The cost estimate uses standard GPT-6 Luna token rates, including cache writes.
A failed case gives the command a nonzero exit status after the report is printed.

```sh
node --test Backend/planner.test.mjs
node --env-file=.env.local Backend/smoke.mjs
```

The smoke command makes one paid API request with synthetic tasks and prints safe success/status metadata only. The restricted key requires Responses Write permission; no file, agent, or model-list access is needed.

```sh
node --env-file=.env.local Backend/planning-eval.mjs --compare
```

The comparison sends the same synthetic requests and model setting to the current planner and a local single-call candidate. Both support additions, edits by saved ID, and moving missed blocks, and both use the same schedule validator. The cases check the result, unwanted edits, and whether a question was needed. The report includes model calls and response time. Each comparison uses paid API calls. Add `--runs=3` to repeat each case three times.

The candidate lives in the evaluation runner. Its three outcomes are a draft, a focused question, and no change. The legacy `--baseline` option still exercises the older client path, which cannot move missed blocks.

`AIPlanTests` checks day context, quarter-hour rounding, DST gaps, midnight boundaries, conflicts, stale previews, all-or-nothing insertion, read-only save failure/rollback, and disk reopen. `AIPlanningServiceTests` uses an isolated URL protocol for decoding, HTTP failures, bounded responses and cancellation. `AIPlanningFlowTests` uses a local HTTP fixture to cover generation, request cancellation, the review lock, vertical scrolling, Discard, Apply, and day isolation. Existing manual-planning tests remain in the scheme. Visual appearance is left to on-device review.

## Production follow-up

For private iPhone testing, use the manual [hosted preview setup](HostedPreview.md). It adds hosted port binding and a device Keychain access code without embedding the OpenAI key. The account, deployment URL and signed device build still need to be configured and verified.

Hosted previews require a valid HTTPS `PlannerAPIURL`. Public distribution needs client authentication, per-client quotas, and operational spending controls. The development listener is intentionally not exposed to the internet.

Create a separate OpenAI production project and service-account key. Store its key in the host's secret settings. The app knows only the hosted endpoint and its client credentials.
