# Day Planner

## Product vision

Help people live their days more intentionally, maintain control over their time, and finish each day feeling fulfilled rather than drained.

Day Planner is not about maximizing productivity or filling every available hour. Planning is a mechanism for helping people spend their time consciously, not the ultimate goal.

### Core objectives

- **Awareness:** Prevent unconscious drifting and unnecessary time wasting.
- **Control:** Make conscious decisions about time and schedule changes.
- **Alignment:** Spend time on things that genuinely matter.
- **Energy:** Maintain a sustainable balance between effort and recovery.
- **Self-understanding:** Discover what makes a good day personally.

### Product principles

- Minimalist, seamless and timeless design.
- Minimize required interaction and time spent inside the app.
- Preserve user control; quick actions must never have hidden consequences.
- Avoid guilt, streaks, productivity scores and engagement-driven notifications.
- Planning and reflection are optional. Unplanned days are not unsuccessful days.
- AI should provide meaningful value without dominating the interface.

## Daily experience

| Stage | Purpose | Capability |
|---|---|---|
| Morning | Intention | Planning reminder when needed |
| Throughout the day | Control and awareness | Timeline, Now card, Live Activities |
| Evening | Reflection | Brief optional check-in |
| History | Remember | Personal archive of days and reflections |
| Over time | Discovery | Proactive, evidence-based AI insights |

## 1. Existing planning foundation

Today and Tomorrow remain the primary experience. The timeline supports planned activities, completion, rescheduling and extensions. The Now card shows the current activity and remaining time. In the main app, extending an activity may move subsequent overlapping blocks, where the consequences can be seen in the timeline.

## 2. Live Activities

Extend the existing Now card to the iPhone Lock Screen and Dynamic Island using ActivityKit.

- Show current activity, remaining time and progress.
- Allow completion directly from the Live Activity.
- Offer +15 min, +30 min and +1 hour only when the extension fits before the next planned block.
- Revalidate available time when the action is performed; displayed state may be stale.
- Never move subsequent blocks from a Live Activity. Open the app for changes that require rearranging the schedule.
- Tapping the Live Activity opens Day Planner.
- End the Live Activity when the activity is completed or its scheduled time expires.
- Do not maintain a persistent Live Activity during unplanned periods.

**Technical investigation:** ActivityKit background execution, automatic starts and transitions, synchronization, duration limits, and whether server-driven push notifications are necessary. Reliable automatic transitions are not yet established.

## 3. Notifications

Notifications should serve an identifiable user benefit, not drive engagement. Avoid repeated reminders and guilt-inducing copy.

### Morning planning reminder

- Proposed default: 9 AM, configurable.
- Send only if nothing is planned for today.
- Cancel if the user plans before the reminder.
- Do not repeat if ignored.
- Tapping opens Today.

Suggested copy: **What's your plan for today?** Take a moment to plan your day.

### Evening reflection reminder

Send at 8 PM or after the last planned activity ends, whichever is later, provided the user has not reflected and something was planned that day. Proposed latest notification time: 10 PM (inclusive). Skip later notifications rather than disturbing users at night.

| Last activity ends | Notification |
|---|---|
| 5 PM | 8 PM |
| 7 PM | 8 PM |
| 8:30 PM | 8:30 PM |
| 9:30 PM | 9:30 PM |
| Midnight or later | None |
| Nothing planned | None |
| Already reflected | None |

Reschedule or cancel pending notifications when plans change. Tapping opens the relevant day's reflection sheet. Local notifications are the initial approach; verify scheduling behavior on iOS.

Suggested copy: **How was your day?** Take a moment to reflect on how you spent your time.

## 4. Evening reflection

### Placement and timing

Replace the Now card with a reflection card when it is 7 PM or later and there are no active or upcoming planned activities. The card also appears on unplanned days, without a notification. It is not a scheduled block and does not affect activity counts. If another activity is added, the Now card can regain its position without losing saved reflection data.

### Reflection sheet

A brief optional check-in, targeting five to ten seconds:

1. **How satisfied are you with how you spent your time?** Five-point scale from unsatisfied to very satisfied.
2. **How do you feel right now?** Drained, neutral or energized.
3. **Anything that influenced your day?** Optional free text.

### After submission

Dismiss the sheet immediately, provide subtle visual/haptic feedback, and transition to a completed day card. A compact daily snapshot may show recorded activity completions, planned time, satisfaction and energy. Allow reviewing and editing the reflection. Do not automatically generate AI feedback after every submission.

### User value

Reflection provides conscious closure and a daily snapshot. Over time it creates a personal archive and enables meaningful discoveries. The cold-start challenge is that AI insights may take time; the standalone reflection experience should be worth using before those insights arrive.

### Midnight edge case

Reflections belong to the original planned day even when activities extend past midnight. The UX for accessing an unfinished previous-day reflection remains to be decided. Avoid late-night notifications.

## 5. History

A quiet personal archive, not a performance dashboard.

- Reverse chronological, single-row list grouped by collapsible years and months.
- Latest year and month expanded by default; older groups collapsed.
- No calendar grid, complex filters or productivity analytics initially.
- Each row shows date, weekday, recorded activity completion and reflection status (satisfaction and energy where available).
- Tapping opens the historical timeline and reflection.
- Historical schedules are primarily read-only; reflections and recorded completion states can be corrected.
- Do not mark missing reflections as failures.

| Day | Include in history? |
|---|---|
| Planned activities and reflection | Yes |
| Planned activities without reflection | Yes |
| Reflection without planned activities | Yes |
| Neither activities nor reflection | No |

## 6. AI: Personal discovery

The goal is to discover meaningful things about users that they would not easily discover themselves. The desired reaction is: *Oh, that's interesting. I didn't expect that.*

Inspired by the proactive intelligence of ChatGPT Dot, the system should independently decide which questions are worth investigating rather than merely answer predefined analytics questions. It is not primarily a chatbot, day generator or automatic replanning assistant.

### Illustrative discoveries

- Your busiest days are not your most satisfying ones.
- Switching between unrelated projects may be associated with lower evening energy, even when planned work time is similar.
- Days with more unscheduled time may be associated with higher satisfaction.

These are hypothetical examples, not established findings.

### Quality requirements

Insights must be personal, unexpected, meaningful, novel and supported by sufficient evidence. Distinguish correlation from causation. Avoid generic advice and repeated discoveries. Prefer one valuable insight every two weeks to daily filler. The system must be comfortable producing nothing.

### Experimental architecture

```mermaid
flowchart TD
    A[Personal data] --> B[Semantic understanding]
    B --> C[Hypothesis generation]
    C --> D[Autonomous investigation]
    D --> E[Statistical verification and insight evaluation]
    E --> F{Worth sharing?}
    F -->|Yes| G[Personal discovery]
    F -->|No| H[Retain or discard hypothesis]
```

An agent may use analytical tools, structured queries, statistical tests and persistent memory of prior hypotheses and discoveries. The architecture is a research question, not a finalized implementation. Reflection can trigger background analysis later, but discoveries should surface only when worthwhile.

## 7. Data collection

| Data | Collection |
|---|---|
| Initial and final daily plans | Automatic |
| Schedule changes, extensions, postponements and deletions | Automatic |
| Recorded completion states | Existing interactions |
| Satisfaction and energy | Evening reflection |
| Personal thoughts | Optional reflection text |

Preserve schedule evolution internally without exposing every modification in History. Planned activities are not necessarily completed activities. Missing information is not negative information. Do not infer that an unplanned day was wasted or that a missing reflection indicates dissatisfaction.

Potential future context sources include occasional intelligent questions, optional voice reflections, personal goals and Apple Health integration with explicit permission. Explore the initial dataset before adding more input requirements. Privacy and user control over personal data must be central to the design.

## 8. AI engineering research and learning

**Research question:** Can an autonomous AI agent discover valuable, unexpected insights about a person from how they plan, spend and experience their time?

Start with real personal usage data and an independent Python analysis pipeline before integrating AI into the product. Design and evaluate the core AI pipeline deliberately rather than delegating understanding to coding agents.

Relevant learning areas: agentic workflows, tool calling, structured outputs, embeddings, retrieval, temporal reasoning, long-term memory, statistical analysis, evaluation, privacy and model cost/latency optimization. Use these techniques only where they solve actual problems.

## 9. Proposed roadmap

| Phase | Scope | Status |
|---|---|---|
| 1. Daily planning | Today, Tomorrow, timeline, Now card, completion and rescheduling | Existing foundation |
| 2. Awareness | Lock Screen Live Activities, Dynamic Island, morning reminders | Proposed |
| 3. Reflection and history | Evening check-in, notifications, completed day card, archive and data collection | Proposed |
| 4. Experimentation | Daily personal use, Python analysis pipeline, insight evaluation | Proposed |
| 5. Personal intelligence | Integrate proven proactive discoveries | Future |

## 10. Open decisions

- Reliable automatic Live Activity transitions and background synchronization.
- Accessing previous-day reflections after midnight.
- Validate proposed reminder defaults (9 AM, 7 PM card, 8 PM notification, 10 PM cutoff) through actual usage.
- Final completed day card and History presentation.
- Whether the initial dataset supports genuinely useful discoveries or needs additional context.
- AI analysis architecture, evaluation methodology and discovery presentation.

## 11. Success criteria

- Users feel more in control of their days.
- Users spend less time unconsciously drifting.
- Users are more satisfied with how they spend their time.
- Users maintain more sustainable energy levels.
- Users discover meaningful things about themselves.
- The app remains simple and enjoyable to use.

Do not optimize primarily for task counts, streaks, scheduled hours or time spent in the app.

---

**Day Planner helps you live your days intentionally and gradually understand what makes a good day for you.**

This is a working product direction. Proposed defaults and future capabilities should be validated through usage and technical investigation before being treated as final requirements.
