import test from 'node:test';
import assert from 'node:assert/strict';
import { validateContext } from './planner.mjs';
import { generateReplan } from './planning-replan.mjs';
import { createPlanningServer } from './server.mjs';

const now = new Date('2026-11-14T09:00:00Z');
const today = '2026-11-14';
const id = number => `12345678-9abc-4def-8abc-${String(number).padStart(12, '0')}`;
const study = { id: id(1), title: 'Study', startMinute: 570, durationMinutes: 60, isCompleted: false };
const groceries = { id: id(2), title: 'Groceries', startMinute: 630, durationMinutes: 45, isCompleted: false };
const fixedClass = { id: id(3), title: 'Class', startMinute: 720, durationMinutes: 50, isCompleted: false };
const reading = { id: id(4), title: 'Reading', startMinute: 870, durationMinutes: 30, isCompleted: false };
const command = (prompt, items = []) => ({
  day: today, currentDay: today, timeZone: 'Europe/Paris', earliestStartMinute: 600, prompt,
  allowsRevisions: true, existingItems: items,
});
const draft = changes => ({
  items: [], updates: [], removals: [], keepItemIDs: [], carryForwardItemIDs: [],
  swapItemIDs: [], keepFree: [], shiftConflicts: false, ...changes,
});

async function generate(input, output, fixedItemIDs = []) {
  const context = validateContext(input, now, { forReplan: true });
  let calls = 0;
  const result = await generateReplan(context, { apiKey: 'test', fixedItemIDs, fetchImpl: async (_, options) => {
    calls++;
    const body = JSON.parse(options.body);
    assert.equal(body.text.format.name, 'timeline_command');
    assert.equal(body.store, false);
    assert.equal(JSON.parse(body.input).prompt, input.prompt);
    return Response.json({ status: 'completed', output: [{ type: 'message', content: [
      { type: 'output_text', text: JSON.stringify(output) },
    ] }] });
  } });
  assert.equal(calls, 1);
  return result;
}

test('one command extends an active block and shifts only its conflict around a fixed event', async () => {
  const input = command('Give study another hour. Adjust the rest of the day.', [study, groceries, fixedClass, reading]);
  const extension = { id: study.id, startMinute: study.startMinute, durationMinutes: 120 };
  const result = await generate(input, draft({ updates: [extension], shiftConflicts: true }), [fixedClass.id]);
  assert.deepEqual(result.updates, [
    extension, { id: groceries.id, startMinute: 770, durationMinutes: 45 },
  ]);
  assert.deepEqual(result.removals, []);
});

test('a swap of differently sized blocks preserves their durations and avoids overlap', async () => {
  const input = command('Swap gym and studying.', [
    { ...study, startMinute: 630, durationMinutes: 30 },
    { ...groceries, title: 'Gym', startMinute: 660, durationMinutes: 90 },
  ]);
  const result = await generate(input, draft({ swapItemIDs: [study.id, groceries.id] }));
  assert.deepEqual(result.updates, [
    { id: groceries.id, startMinute: 630, durationMinutes: 90 },
    { id: study.id, startMinute: 720, durationMinutes: 30 },
  ]);
});

test('a swap can use the next open slots when the earlier one is too short', async () => {
  const appointment = { ...fixedClass, startMinute: 675 };
  const input = command('Swap gym and studying.', [
    { ...study, startMinute: 630, durationMinutes: 30 }, appointment,
    { ...groceries, title: 'Gym', startMinute: 750, durationMinutes: 90 },
  ]);
  const result = await generate(input, draft({ swapItemIDs: [study.id, groceries.id] }), [appointment.id]);
  assert.deepEqual(result.updates, [
    { id: groceries.id, startMinute: 725, durationMinutes: 90 },
    { id: study.id, startMinute: 815, durationMinutes: 30 },
  ]);
});

test('a new meeting can push a flexible block into Later Today when the remaining time is reserved', async () => {
  const input = command('Add a 4 PM meeting for an hour. Adjust the schedule and keep after 5 PM free.',
    [{ ...groceries, startMinute: 960 }]);
  const meeting = { title: 'Meeting', startMinute: 960, durationMinutes: 60, durationIsEstimate: false, note: '' };
  const result = await generate(input, draft({ items: [meeting], shiftConflicts: true,
    keepFree: [{ startMinute: 1020, endMinute: 1440 }] }));
  assert.deepEqual(result.items, [meeting]);
  assert.deepEqual(result.updates, [{ id: groceries.id, startMinute: null, durationMinutes: 45 }]);
});

test('unrelated input and forbidden moves produce no draft', async () => {
  assert.equal(await generate(command('Can penguins fly?'), draft()), null);
  const input = command('Move class.', [fixedClass]);
  assert.equal(await generate(input, draft({ removals: [fixedClass.id] }), [fixedClass.id]), null);
  const past = command('Extend study.', [{ ...study, startMinute: 480 }]);
  assert.equal(await generate(past, draft({
    updates: [{ id: study.id, startMinute: 480, durationMinutes: 180 }],
  })), null);
});

test('the separate Replan endpoint gives an empty HTTP response when nothing should change', async t => {
  const server = createPlanningServer({ apiKey: 'test', now: () => now,
    generate: async () => assert.fail('Replan is a separate route'),
    replan: async (context, options) => {
      assert.equal(context.prompt, 'Can penguins fly?');
      assert.deepEqual(options.fixedItemIDs, []);
      return null;
    },
  });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => { server.closeAllConnections(); server.close(); });
  const response = await fetch(`http://127.0.0.1:${server.address().port}/v1/replan`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ context: command('Can penguins fly?'), fixedItemIDs: [] }),
  });
  assert.equal(response.status, 204);
  assert.equal(await response.text(), '');
});
