import { once } from 'node:events';
import { isDeepStrictEqual } from 'node:util';
import { generateReplan } from './planning-replan.mjs';
import { createPlanningServer } from './server.mjs';

const apiKey = process.env.OPENAI_API_KEY;
const model = process.env.OPENAI_MODEL ?? 'gpt-6-luna';
if (!apiKey?.trim()) {
  console.error('Set OPENAI_API_KEY before running the live Replan evaluation.');
  process.exit(1);
}

const now = new Date('2026-11-14T07:24:00Z');
const day = '2026-11-14';
const saved = (number, title, startMinute, durationMinutes, isCompleted = false) => ({
  id: `12345678-9abc-4def-8abc-${String(number).padStart(12, '0')}`,
  title, startMinute, durationMinutes, isCompleted,
});
const walk = saved(1, 'Morning walk', 435, 45, true);
const study = saved(2, 'Study', 480, 60);
const groceries = saved(3, 'Groceries', 540, 60);
const fixedClass = saved(4, 'Class', 600, 45);
const brief = saved(5, 'Write the brief', 660, 30);
const gym = saved(6, 'Gym', 690, 90);
const update = ({ id, durationMinutes }, startMinute, duration = durationMinutes) =>
  ({ id, startMinute, durationMinutes: duration });

const cases = [
  {
    name: 'Extend the active block and shift its conflict',
    prompt: 'Give study another hour. Adjust the rest of the day and keep class at its current time.',
    items: [walk, study, groceries, fixedClass],
    fixed: [fixedClass.id],
    updates: [update(study, 480, 120), update(groceries, 645)],
  },
  {
    name: 'Swap blocks with different durations',
    prompt: 'Swap the order of Write the brief and Gym. Keep their original durations.',
    items: [brief, gym],
    updates: [update(gym, 660), update(brief, 750)],
  },
  {
    name: 'Add a timed block and preserve a free window',
    prompt: 'Schedule 45 minutes for writing at 2 PM. Keep everything from 3 PM onward free.',
    items: [fixedClass],
    fixed: [fixedClass.id],
    addition: { title: /writ/i, startMinute: 840, durationMinutes: 45 },
  },
  {
    name: 'Move an explicitly named imported event',
    prompt: 'Move Class to 1 PM and keep its duration.',
    items: [fixedClass],
    fixed: [fixedClass.id],
    updates: [update(fixedClass, 780)],
  },
  {
    name: 'Remove only the requested block',
    prompt: 'Cancel Groceries and keep the rest of the day unchanged.',
    items: [walk, study, groceries, fixedClass],
    fixed: [fixedClass.id],
    removals: [groceries.id],
  },
  {
    name: 'Return no draft for an unrelated question',
    prompt: 'Can penguins fly?',
    items: [fixedClass],
    fixed: [fixedClass.id],
  },
];

const byID = (a, b) => a.id.localeCompare(b.id);
let provider;
const server = createPlanningServer({
  apiKey, model, now: () => now,
  replan: (context, options) => generateReplan(context, {
    ...options,
    fetchImpl: async (url, request) => {
      const response = await fetch(url, request);
      const body = await response.clone().json().catch(() => ({}));
      provider = { status: response.status, model: body.model, usage: body.usage };
      return response;
    },
  }),
});

function estimateCost(usage, responseModel) {
  if (!/^gpt-6-luna(?:-|$)/.test(responseModel) ||
      !Number.isInteger(usage?.input_tokens) || !Number.isInteger(usage.output_tokens)) return null;
  const details = usage.input_tokens_details;
  const cached = details?.cached_tokens ?? 0;
  const longWrites = details?.cache_write_tokens_details?.ttl_12h_tokens ?? 0;
  const shortWrites = details?.cache_write_tokens_details?.ttl_30m_tokens ??
    ((details?.cache_write_tokens ?? 0) - longWrites);
  const uncached = usage.input_tokens - cached - shortWrites - longWrites;
  return (uncached * 0.10 + cached * 0.01 + shortWrites * 0.125 + longWrites * 0.25 +
    usage.output_tokens * 0.50) / 1_000_000;
}

try {
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const url = `http://127.0.0.1:${server.address().port}/v1/replan`;
  const results = [];
  for (const example of cases) {
    provider = undefined;
    const started = performance.now();
    const response = await fetch(url, {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        context: { day, currentDay: day, timeZone: 'Europe/Paris', earliestStartMinute: 510,
          prompt: example.prompt, allowsRevisions: true, existingItems: example.items },
        fixedItemIDs: example.fixed ?? [], allowsCalendarEdits: true,
      }),
    });
    const proposal = response.status === 200 ? await response.json() : null;
    const expectedUpdates = example.updates ?? [];
    const expectedRemovals = example.removals ?? [];
    const actualUpdates = (proposal?.updates ?? []).map(({ id, startMinute, durationMinutes }) =>
      ({ id: id.toLowerCase(), startMinute, durationMinutes }));
    const actualRemovals = (proposal?.removals ?? []).map(id => id.toLowerCase());
    const actualAdditions = proposal?.items ?? [];
    const expectedStatus = expectedUpdates.length || expectedRemovals.length || example.addition ? 200 : 204;
    const updatesToMake = new Set(expectedUpdates.map(({ id }) => id));
    const removalsToMake = new Set(expectedRemovals);
    const expectedIDs = new Set([...updatesToMake, ...removalsToMake]);
    const fixedToKeep = (example.fixed ?? []).filter(id => !expectedIDs.has(id));
    const touched = new Set([...actualUpdates.map(({ id }) => id), ...actualRemovals]);
    const addedOnlyExpectedBlock = actualAdditions.length === (example.addition ? 1 : 0) &&
      actualAdditions.every(block => example.addition.title.test(block.title) &&
        example.addition.startMinute === block.startMinute && example.addition.durationMinutes === block.durationMinutes);
    const passed = response.status === expectedStatus && addedOnlyExpectedBlock &&
      isDeepStrictEqual(actualUpdates.toSorted(byID), expectedUpdates.toSorted(byID)) &&
      isDeepStrictEqual(actualRemovals.toSorted(), expectedRemovals.toSorted());
    results.push({
      name: example.name, passed, status: response.status, providerStatus: provider?.status ?? null,
      model: provider?.model ?? model, milliseconds: Math.round(performance.now() - started),
      preservedFixedBlocks: fixedToKeep.length ? response.ok && fixedToKeep.every(id => !touched.has(id)) : null,
      noExtraEdits: response.ok && actualUpdates.every(({ id }) => updatesToMake.has(id)) &&
        actualRemovals.every(id => removalsToMake.has(id)) &&
        actualAdditions.every(block => example.addition?.title.test(block.title)) &&
        actualAdditions.length <= (example.addition ? 1 : 0),
      usage: provider?.usage ?? null, estimatedCostUSD: estimateCost(provider?.usage, provider?.model ?? model),
      delta: { additions: actualAdditions.map(({ title, startMinute, durationMinutes }) => ({ title, startMinute, durationMinutes })),
        updates: actualUpdates, removals: actualRemovals },
    });
    if ([401, 403, 404, 429].includes(provider?.status)) break;
  }
  console.log(JSON.stringify({ requestedModel: model, plannedCases: cases.length, results }, null, 2));
  if (results.filter(result => result.passed).length !== cases.length) process.exitCode = 1;
} finally {
  server.closeAllConnections();
  server.close();
}
