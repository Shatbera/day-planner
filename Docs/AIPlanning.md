# AI planning development milestone

The simulator's **Plan my day** action turns a short request into proposed additions for the selected Today or Tomorrow. It sends the request and that day's existing items, shows a chronological timeline preview alongside existing commitments, and lets the user edit or remove proposed items before applying them. Unscheduled overflow stays unscheduled. Estimated durations and planning notes remain visible during review. A clarification can return no items and cannot be applied.

Existing items are context and remain untouched. This version creates additions; it does not schedule existing unscheduled items, learn from history, rearrange existing blocks, import Calendar events, or save conversations. The selected date is captured by `PlannerView` before the sheet opens and survives pager/clock updates. Only Today and Tomorrow are accepted. For Today, new scheduled starts must remain in the future, including when Apply is tapped.

## Run locally

Requires Node.js 22 or newer; the backend uses built-in HTTP and fetch, with no package installation.

1. Copy `.env.example` to `.env.local` if the local file does not already exist.
2. Put the development key in `.env.local` as `OPENAI_API_KEY`. Keep this file private and ignored by Git. The optional `OPENAI_MODEL` defaults to `gpt-6-luna`.
3. From the repository root, run:

```sh
node --env-file=.env.local Backend/server.mjs
```

4. Run the DayPlanner Debug scheme on an iPhone simulator. Open Today or Tomorrow and tap **Plan my day**.

Example request:

> Tomorrow I have class from 2 to 4 PM. I need one hour of Python and 30 minutes for groceries. Keep the evening after 6 PM free.

The backend listens only on `127.0.0.1:8787`. The simulator's default endpoint is `http://localhost:8787/v1/plan`. The Mac must remain running for this local setup. A physical iPhone cannot use this loopback endpoint. A Debug-only `DAY_PLANNER_API_URL` environment override supports transport/UI tests. Only Debug has the narrow ATS local-network exception.

The API key is loaded by the Node process, never by Swift or an Xcode build step. The root env file and Backend directory are not app resources. Do not put `OPENAI_API_KEY` in Xcode settings, an app Info.plist, or the app bundle.

## Boundaries and failures

`AIPlanningService` sends context through `URLSession` to the backend, never directly to OpenAI. The backend uses the Responses API with a strict JSON schema, `store: false`, bounded input/output, a timeout, cancellation on disconnect, and local request/concurrency limits. It rejects browser origins and never logs prompts, keys, or provider bodies. `store: false` disables response storage; it is not a claim of zero retention by the provider.

The provider proposes values; it never receives database write tools. The backend checks basic time bounds and overlaps. `PlannerStore` remains authoritative for local-calendar/DST placement and persistence. `AIPlanSession` and the per-item editor own value drafts. Cancellation changes no records. Failed generation preserves the prompt and any previous proposal; changing the prompt requires generating again before applying.

Applying re-fetches the day's items, validates every addition against existing items and other additions, then inserts and explicitly saves the entire batch once. Failed saves roll back the batch and keep the proposal available. Existing UUIDs, completion states and timestamps are preserved. No stored properties, SwiftData schema, CloudKit setting, or released schema baseline changed. Proposal notes and estimate markers are presentation state, not new persistent attributes. After applying, saved items use the normal manual editor.

## Verification

```sh
node --test Backend/planner.test.mjs
node --env-file=.env.local Backend/smoke.mjs
```

The smoke command makes one paid API request with synthetic tasks and prints safe success/status metadata only. The restricted key requires Responses Write permission; no file, agent, or model-list access is needed.

`AIPlanTests` checks day context, quarter-hour rounding, DST gaps, midnight boundaries, conflicts, stale previews, all-or-nothing insertion, read-only save failure/rollback, and disk reopen. `AIPlanningServiceTests` uses an isolated URL protocol for decoding, HTTP failures, bounded responses and cancellation. `AIPlanningFlowTests` runs a native local HTTP fixture inside the UI test runner, exercising generation, cancellation, draft editing, applying, and day isolation without API credentials or charges. Existing manual-planning tests remain in the scheme. Visual appearance is left to on-device review.

## Production follow-up

For private iPhone testing, use the manual [hosted preview setup](HostedPreview.md). It adds hosted port binding and a device Keychain access code without embedding the OpenAI key. The account, deployment URL and signed device build still need to be configured and verified.

This is a working local prototype, not a publicly deployed AI service. Release builds do not show the action until a valid HTTPS `PlannerAPIURL` is configured. Keep that disabled until a hosted backend with client authentication, per-client quotas, and operational spending controls is ready. The development listener is intentionally not exposed to the internet.

Create a separate OpenAI production project and service-account key; store its key in the host's secret settings. The app knows only the hosted endpoint and any appropriate short-lived client credentials. The production service should work with the Mac turned off. Hosting/account access, production authentication, and TestFlight distribution remain separate work; nothing was deployed by this milestone.
