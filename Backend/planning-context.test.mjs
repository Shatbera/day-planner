import test from 'node:test';
import assert from 'node:assert/strict';
import { generatePlan, validateContext, validateProposal } from './planner.mjs';

const now = new Date('2026-11-14T09:00:00Z');
const today = '2026-11-14';
const tomorrow = '2026-11-15';
const sourceID = 'aaaaaaaa-0000-0000-0000-000000000000';
const sourceItems = [
  { id: sourceID, title: 'Gym', startMinute: 540, durationMinutes: 45, isCompleted: true },
  { title: 'Groceries', durationMinutes: 30, isCompleted: false },
];
const request = {
  day: tomorrow, currentDay: today, timeZone: 'Europe/Paris', earliestStartMinute: 0,
  allowsRevisions: true, checksIntent: true, prompt: 'Copy everything from today to tomorrow.',
  existingItems: [], referenceDay: { day: today, items: sourceItems },
};

test('the other day is read-only and its blocks are not revision targets', () => {
  const context = validateContext(request, now);
  assert.deepEqual(context.existingItems, []);
  assert.deepEqual(context.referenceDay, { day: today, items: [
    { title: 'Gym', startMinute: 540, durationMinutes: 45, isCompleted: true },
    { title: 'Groceries', startMinute: null, durationMinutes: 30, isCompleted: false },
  ] });
  assert.throws(() => validateProposal({ summary: '', items: [], updates: [], removals: [sourceID] }, context),
    { status: 502 });
});

test('reference day follows the selected day and cannot include a different date', () => {
  const referenceDay = { day: tomorrow, items: [] };
  assert.deepEqual(validateContext({ ...request, day: today, referenceDay }, now).referenceDay, referenceDay);
  for (const invalid of [referenceDay, { day: '2026-11-13', items: [] }, { day: today, items: [{}] }]) {
    assert.throws(() => validateContext({ ...request, referenceDay: invalid }, now), { status: 422 });
  }
});

test('the copy request carries both days through intent extraction and proposal generation', async () => {
  const context = validateContext(request, now);
  const tasks = context.referenceDay.items.map((item, index) => ({
    key: `task-${index + 1}`, title: item.title, totalMinutes: item.durationMinutes,
    earliestStart: item.startMinute, latestStart: item.startMinute, finishBy: null, after: [],
    canSplit: false, unscheduled: item.startMinute === null, repeatExisting: false,
  }));
  const items = context.referenceDay.items.map(({ title, startMinute, durationMinutes }) => ({
    title, startMinute, durationMinutes, durationIsEstimate: false, note: '',
  }));
  const outputs = [
    { question: null, replan: false, tasks, changes: [], keep: [], free: [] },
    { summary: '', items: items.map((item, index) => ({ ...item, taskKey: tasks[index].key })),
      updates: [], removals: [] },
  ];
  const result = await generatePlan(context, { apiKey: 'test', fetchImpl: async (_, options) => {
    const body = JSON.parse(options.body);
    const input = JSON.parse(body.input);
    assert.equal(input.day, tomorrow);
    assert.deepEqual(input.referenceDay, context.referenceDay);
    assert.deepEqual(input.existingItems, []);
    assert.match(body.instructions, /referenceDay describes the other day/);
    return Response.json({ status: 'completed', output: [{ type: 'message', content: [
      { type: 'output_text', text: JSON.stringify(outputs.shift()) },
    ] }] });
  } });
  assert.equal(outputs.length, 0);
  assert.deepEqual(result.items, items);
  assert.deepEqual(result.updates, []);
  assert.deepEqual(result.removals, []);
});
