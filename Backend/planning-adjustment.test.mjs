import test from 'node:test';
import assert from 'node:assert/strict';
import { generateAdjustment } from './planning-adjustment.mjs';
import { validateContext } from './planner.mjs';
import { createPlanningServer } from './server.mjs';

const now = new Date('2026-11-14T09:00:00Z');
const studyID = 'aaaaaaaa-0000-0000-0000-000000000000';
const errandsID = 'bbbbbbbb-0000-0000-0000-000000000000';
const classID = 'cccccccc-0000-0000-0000-000000000000';
const item = (title, startMinute, extra) => ({
  title, startMinute, durationMinutes: 30, durationIsEstimate: false, note: '', ...extra,
});
const patch = extra => ({
  outcome: 'draft', summary: 'Updated', items: [], updates: [], removals: [], restores: [],
  carryForwardItemIDs: [], ...extra,
});
const payload = () => ({
  day: '2026-11-15', currentDay: '2026-11-14', timeZone: 'Europe/Paris', earliestStartMinute: 0,
  allowsRevisions: true, checksIntent: true, prompt: 'Plan study and errands. Keep the evening free.',
  clarifications: [{ question: 'Which subject?', answer: 'Python' }],
  existingItems: [{ id: classID, title: 'Class', startMinute: 840, durationMinutes: 60, isCompleted: false }],
  referenceDay: { day: '2026-11-14', items: [
    { title: 'Morning walk', startMinute: 540, durationMinutes: 30, isCompleted: true },
  ] },
  adjustment: {
    draft: { items: [item('Python practice', 660, { id: studyID }), item('Errands', 720, { id: errandsID })],
      updates: [], removals: [], carryForwardItemIDs: [] },
    request: { instruction: 'Move errands to 1 PM.', clarifications: [] },
    history: [{ instruction: 'Keep the time before 10 free.', clarifications: [] }],
  },
});

function mockResponse(reply) {
  const requests = [];
  const fetchImpl = async (_, options) => {
    requests.push(JSON.parse(options.body));
    return Response.json({ status: 'completed', output: [{ type: 'message', content: [
      { type: 'output_text', text: JSON.stringify(reply) },
    ] }] });
  };
  return { fetchImpl, requests };
}

test('adjustment receives the original exchange and changes only the selected draft block', async () => {
  const ctx = validateContext(payload(), now);
  const updated = patch({ updates: [{ id: errandsID.toUpperCase(), title: null, startMinute: 780, durationMinutes: 30 }] });
  const { fetchImpl, requests } = mockResponse(updated);
  const plan = await generateAdjustment(ctx, { apiKey: 'test', fetchImpl });
  assert.equal(requests.length, 1);
  assert.equal(requests[0].text.format.name, 'day_plan_adjustment');
  const input = JSON.parse(requests[0].input);
  assert.equal(input.prompt, ctx.prompt);
  assert.deepEqual(input.clarifications, ctx.clarifications);
  assert.deepEqual(input.referenceDay, ctx.referenceDay);
  assert.deepEqual(input.adjustment, ctx.adjustment);
  assert.deepEqual(plan.items, [
    ctx.adjustment.draft.items[0],
    { ...ctx.adjustment.draft.items[1], startMinute: 780 },
  ]);
  assert.deepEqual(plan.updates, []);
  assert.deepEqual(plan.removals, []);
});

test('adjustment can add, remove, or restore without turning a draft item into a saved edit', async () => {
  const input = payload();
  input.adjustment.draft.removals = [classID];
  const revised = patch({
    items: [item('Walk', 780)], removals: [errandsID], restores: [classID],
  });
  const { fetchImpl } = mockResponse(revised);
  const plan = await generateAdjustment(validateContext(input, now), { apiKey: 'test', fetchImpl });
  assert.deepEqual(plan.items, [input.adjustment.draft.items[0], item('Walk', 780)]);
  assert.deepEqual(plan.updates, []);
  assert.deepEqual(plan.removals, []);
});

test('adjustment preserves the title of a manually renamed saved block', async () => {
  const input = payload();
  input.adjustment.draft.updates = [{ id: classID, startMinute: 840, durationMinutes: 60, title: 'French class' }];
  const ctx = validateContext(input, now);
  const { fetchImpl } = mockResponse(patch({
    updates: [{ id: classID, startMinute: 900, durationMinutes: 60, title: null }],
  }));
  const plan = await generateAdjustment(ctx, { apiKey: 'test', fetchImpl });
  assert.deepEqual(plan.updates, [{ id: classID, startMinute: 900, durationMinutes: 60, title: 'French class' }]);
});

test('adjustment validates collisions and rejects unknown and protected IDs', async () => {
  const input = payload();
  input.existingItems[0].isCompleted = true;
  const ctx = validateContext(input, now);
  for (const reply of [
    patch({ updates: [{ id: studyID, title: null, startMinute: 720, durationMinutes: 30 }] }),
    patch({ removals: ['dddddddd-0000-0000-0000-000000000000'] }),
    patch({ removals: [classID] }),
  ]) {
    await assert.rejects(generateAdjustment(ctx, { apiKey: 'test', fetchImpl: mockResponse(reply).fetchImpl }),
      { status: 502 });
  }
  assert.equal(ctx.adjustment.draft.items[0].startMinute, 660);
});

test('a question preserves the draft and an explicit removal can clear its last suggestion', async () => {
  const input = payload();
  input.adjustment.draft.items = [input.adjustment.draft.items[0]];
  const ctx = validateContext(input, now);
  const question = patch({ outcome: 'question', summary: 'Which part should change?' });
  const ask = await generateAdjustment(ctx, { apiKey: 'test', fetchImpl: mockResponse(question).fetchImpl });
  assert.equal(ask.outcome, 'question');
  const clear = await generateAdjustment(ctx, {
    apiKey: 'test', fetchImpl: mockResponse(patch({ removals: [studyID] })).fetchImpl,
  });
  assert.equal(clear.outcome, 'draft');
  assert.deepEqual(clear.items, []);
  assert.equal(ctx.adjustment.draft.items.length, 1);
});

test('the plan endpoint dispatches adjustment payloads to the adjustment generator', async t => {
  const server = createPlanningServer({ apiKey: 'test', now: () => now,
    generate: async () => assert.fail('An adjustment must not generate a fresh plan'),
    adjust: async context => {
      assert.equal(context.adjustment.request.instruction, 'Move errands to 1 PM.');
      return patch({ outcome: 'no_change', summary: 'No changes needed.' });
    },
  });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => { server.closeAllConnections(); server.close(); });
  const response = await fetch(`http://127.0.0.1:${server.address().port}/v1/plan`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(payload()),
  });
  assert.equal(response.status, 200);
  assert.equal((await response.json()).outcome, 'no_change');
});
