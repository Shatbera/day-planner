import test from 'node:test';
import assert from 'node:assert/strict';
import { createPlanningServer } from './server.mjs';
import { generatePlan, validateContext, validateProposal } from './planner.mjs';
import { generateCandidate } from './planning-candidate.mjs';

const now = new Date('2026-11-14T09:00:00Z');
const context = () => ({ day: '2026-11-15', currentDay: '2026-11-14', timeZone: 'Europe/Paris',
  earliestStartMinute: 0, prompt: 'Study Python and class from 2 to 4 PM', existingItems: [] });
const item = (startMinute = 600, title = 'Python') => ({ title, startMinute, durationMinutes: 60,
  durationIsEstimate: true, note: 'Estimated one hour' });
const timed = fields => ({ earliestStart: null, latestStart: null, finishBy: null,
  totalMinutes: null, after: [], ...fields });
const requirements = fields => ({ question: null, replan: false, tasks: [], changes: [],
  keep: [], free: [], ...fields });
const proposal = fields => ({ summary: 'Ready', items: [], updates: [], removals: [], ...fields });

function mockResponses(...outputs) {
  const requests = [];
  const fetchImpl = async (_, options) => {
    const output = outputs[requests.length];
    assert.ok(output, 'Unexpected extra generation call');
    requests.push(JSON.parse(options.body));
    return Response.json({ status: 'completed', output: [{ type: 'message', content: [
      { type: 'output_text', text: JSON.stringify(output) },
    ] }] });
  };
  return { requests, fetchImpl };
}

test('context checks Today/Tomorrow, time zone, input bounds, and remaining time', () => {
  assert.equal(validateContext(context(), now).earliestStartMinute, 0);
  const today = { ...context(), day: '2026-11-14' };
  assert.equal(validateContext(today, new Date('2026-11-14T09:00:00.500Z')).earliestStartMinute, 615);
  for (const invalid of [{ ...context(), day: '2026-11-13' }, { ...context(), day: '2026-11-16' },
    { ...context(), prompt: '' }, { ...context(), prompt: 'x'.repeat(4001) },
    { ...context(), timeZone: 'invalid' }, { ...context(), earliestStartMinute: -1 }]) {
    assert.throws(() => validateContext(invalid, now), { status: 422 });
  }
});

test('older requests can omit the start of an unscheduled item', () => {
  const ctx = validateContext({ ...context(), allowsRevisions: true, existingItems: [
    { id: 'aaaaaaaa-0000-0000-0000-000000000000', title: 'Later', durationMinutes: 30, isCompleted: false },
  ] }, now);
  assert.equal(ctx.existingItems[0].startMinute, null);
  assert.equal(ctx.existingItems[0].canEdit, true);
});

test('proposal permits touching boundaries, midnight finish, and unscheduled overflow', () => {
  const ctx = { ...context(), existingItems: [item(600, 'Existing')] };
  const value = { summary: 'One task stays unscheduled', items: [item(660), item(null, 'Overflow'),
    { ...item(1425, 'Read'), durationMinutes: 15 }] };
  assert.equal(validateProposal(value, ctx), value);
});

test('proposal rejects mutual/existing conflicts, including completed commitments', () => {
  assert.throws(() => validateProposal({ summary: '', items: [item(600), item(630)] }, context()), { status: 502 });
  const ctx = { ...context(), existingItems: [{ ...item(600), isCompleted: true }] };
  assert.throws(() => validateProposal({ summary: '', items: [item(600)] }, ctx), { status: 502 });
});

test('revisions validate the final schedule and protect started or completed items', () => {
  const id = n => `00000000-0000-0000-0000-${String(n).padStart(12, '0')}`;
  const saved = (n, startMinute, isCompleted = false) => ({ ...item(startMinute), id: id(n), isCompleted });
  const ctx = validateContext({
    ...context(), day: '2026-11-14', allowsRevisions: true,
    existingItems: [saved(1, 660), saved(2, 720), saved(3, 570), saved(4, 780, true), saved(5, null)],
  }, now);
  assert.deepEqual(ctx.existingItems.map(block => block.canEdit), [true, true, false, false, true]);

  const update = { id: id(1), startMinute: 720, durationMinutes: 45 };
  const revision = { summary: '', items: [item(660)], updates: [update], removals: [id(2)] };
  assert.equal(validateProposal(revision, ctx), revision);
  const removalOnly = { summary: '', items: [], updates: [], removals: [id(5)] };
  assert.doesNotThrow(() => validateProposal(removalOnly, ctx));
  for (const protectedID of [id(3), id(4), id(99)]) {
    assert.throws(() => validateProposal({ ...removalOnly, removals: [protectedID] }, ctx), { status: 502 });
  }
  for (const invalid of [
    { ...revision, removals: [] },
    { ...revision, removals: [id(2), id(1)] },
    { ...revision, updates: [{ ...update, startMinute: 585 }] },
    { ...revision, updates: [{ ...update, startMinute: 660, durationMinutes: 60 }] },
  ]) {
    assert.throws(() => validateProposal(invalid, ctx), { status: 502 });
  }
});

test('malformed, late, and unrepresentable suggestions are rejected', () => {
  for (const changed of [{ startMinute: -1 }, { startMinute: 1440 }, { startMinute: 1425 },
    { durationMinutes: 25 }, { title: '' }, { durationIsEstimate: 'yes' }]) {
    assert.throws(() => validateProposal({ summary: '', items: [{ ...item(), ...changed }] }, context()), { status: 502 });
  }
  assert.throws(() => validateProposal({ summary: '', items: [item()] }, { ...context(), earliestStartMinute: 700 }));
  assert.throws(() => validateProposal({ summary: '', items: Array.from({ length: 25 }, () => item(null)) }, context()));
  assert.deepEqual(validateProposal({ summary: 'When does class finish?', items: [] }, context()).items, []);
});

test('OpenAI uses only Responses, strict schema, and nonstored synthetic context', async () => {
  let body;
  const result = await generatePlan(context(), { apiKey: 'synthetic-test-key', fetchImpl: async (url, options) => {
    assert.equal(url, 'https://api.openai.com/v1/responses');
    body = JSON.parse(options.body);
    return Response.json({ status: 'completed', output: [{ type: 'message', content: [
      { type: 'output_text', text: JSON.stringify({ summary: 'Ready', items: [item()] }) },
    ] }] });
  } });
  assert.equal(body.store, false);
  assert.equal(body.text.format.strict, true);
  assert.equal(body.text.format.type, 'json_schema');
  assert.deepEqual(body.text.format.schema.required, ['summary', 'items']);
  assert.equal(result.items.length, 1);
});

test('revision-aware clients get a schema that supports edits and removal-only drafts', async () => {
  const id = 'aaaaaaaa-0000-0000-0000-000000000000';
  const ctx = validateContext({ ...context(), allowsRevisions: true,
    existingItems: [{ ...item(660), id, isCompleted: false }] }, now);
  const draft = { summary: '', items: [], updates: [], removals: [id.toUpperCase()] };
  const result = await generatePlan(ctx, { apiKey: 'test', fetchImpl: async (_, options) => {
    const body = JSON.parse(options.body);
    assert.deepEqual(body.text.format.schema.required, ['summary', 'items', 'updates', 'removals']);
    return Response.json({ status: 'completed', output: [{ type: 'message', content: [
      { type: 'output_text', text: JSON.stringify(draft) },
    ] }] });
  } });
  assert.deepEqual(result, draft);
});

test('checked planning repairs an omitted task before returning a proposal', async () => {
  const ctx = validateContext({ ...context(), allowsRevisions: true, checksIntent: true,
    prompt: 'Travel for 30 minutes, then study for an hour.' }, now);
  const task = (key, title, totalMinutes, after = []) =>
    timed({ key, title, totalMinutes, after, canSplit: false, unscheduled: false, repeatExisting: false });
  const travel = { ...item(570, 'Travel'), durationMinutes: 30, taskKey: 'task-1' };
  const study = { ...item(600, 'Study'), taskKey: 'task-2' };
  const { fetchImpl, requests } = mockResponses(
    requirements({ tasks: [task('task-1', 'Travel', 30), task('task-2', 'Study', 60, ['task-1'])] }),
    proposal({ items: [study] }),
    proposal({ items: [travel, study] }),
  );
  const result = await generatePlan(ctx, { apiKey: 'test', fetchImpl });
  assert.deepEqual(requests.map(request => request.text.format.name),
    ['day_plan_intent', 'checked_day_plan', 'checked_day_plan']);
  assert.match(JSON.parse(requests[2].input).repairFeedback, /every requested task/);
  assert.deepEqual(result.items.map(block => block.title), ['Travel', 'Study']);
  assert.ok(result.items.every(block => !('taskKey' in block)));
});

test('an open-ended request for more time uses a feasible increase on the same block', async () => {
  const id = 'aaaaaaaa-0000-0000-0000-000000000000';
  const prompt = 'I need more time for Study.';
  const ctx = validateContext({ ...context(), prompt, allowsRevisions: true, checksIntent: true,
    existingItems: [{ ...item(660, 'Study'), id, isCompleted: false }],
  }, now);
  const intent = requirements({ changes: [timed({
    id, action: 'resize', carryForward: false, durationDirection: 'longer', requestExcerpt: prompt,
  })] });
  const longer = proposal({ updates: [{ id, startMinute: 660, durationMinutes: 90 }] });
  const attempts = [
    [proposal({ summary: 'How much more time do you need?' }), /reasonable estimates/],
    [proposal({ updates: [{ id, startMinute: 660, durationMinutes: 45 }] }), /requested direction/],
  ];
  for (const [firstDraft, feedback] of attempts) {
    const { fetchImpl, requests } = mockResponses(intent, firstDraft, longer);
    assert.deepEqual(await generatePlan(ctx, { apiKey: 'test', fetchImpl }),
      { ...longer, carryForwardItemIDs: [] });
    assert.match(JSON.parse(requests[2].input).repairFeedback, feedback);
  }
});

test('a relative clarification keeps the original target and verifies the final duration', async () => {
  const id = 'aaaaaaaa-0000-0000-0000-000000000000';
  const prompt = 'I need more time for Study. Keep the afternoon free after 2 PM.';
  const clarifications = [{ question: 'How much more time for Study?', answer: '30 minutes more' }];
  const ctx = validateContext({ ...context(), prompt, clarifications, allowsRevisions: true, checksIntent: true,
    existingItems: [{ ...item(660, 'Study'), id, isCompleted: false }],
  }, now);
  const intent = requirements({ free: [{ start: 840, end: 1440 }], changes: [timed({
    id, action: 'resize', carryForward: false, durationDirection: 'longer',
    requestExcerpt: 'I need more time for Study.', totalMinutes: 90,
  })] });
  const shorter = proposal({ updates: [{ id, startMinute: 660, durationMinutes: 75 }] });
  const longer = proposal({ updates: [{ id, startMinute: 660, durationMinutes: 90 }] });
  const { fetchImpl, requests } = mockResponses(intent, shorter, longer);
  assert.deepEqual(await generatePlan(ctx, { apiKey: 'test', fetchImpl }),
    { ...longer, carryForwardItemIDs: [] });
  for (const request of requests) {
    const input = JSON.parse(request.input);
    assert.equal(input.prompt, prompt);
    assert.deepEqual(input.clarifications, clarifications);
  }
  assert.match(JSON.parse(requests[2].input).repairFeedback, /requested total duration/);
});

test('a missed or started block can be moved by ID when the user identifies it', async () => {
  const id = 'aaaaaaaa-0000-0000-0000-000000000000';
  const completedID = 'bbbbbbbb-0000-0000-0000-000000000000';
  const prompt = 'I missed Study. Move it to 11.';
  const ctx = validateContext({ ...context(), day: '2026-11-14', prompt, allowsRevisions: true, checksIntent: true,
    existingItems: [
      { ...item(585, 'Study'), id, isCompleted: false },
      { ...item(500, 'Read'), id: completedID, isCompleted: true },
    ],
  }, now);
  const change = timed({ id, action: 'move', carryForward: true, durationDirection: null, requestExcerpt: prompt,
    earliestStart: 660, latestStart: 660 });
  const moved = proposal({ updates: [{ id, startMinute: 660, durationMinutes: 60 }] });
  const requests = mockResponses(requirements({ changes: [change] }),
    proposal({ items: [{ ...item(660, 'Study'), taskKey: null }] }), moved);
  assert.throws(() => validateProposal(moved, ctx), { status: 502 });
  const result = await generatePlan(ctx, { apiKey: 'test', fetchImpl: requests.fetchImpl });
  assert.deepEqual(result, { ...moved, carryForwardItemIDs: [id] });
  assert.match(JSON.parse(requests.requests[2].input).repairFeedback, /duplicate/);

  const protectedRequest = mockResponses(requirements({ changes: [{ ...change, id: completedID }] }));
  const protectedResult = await generatePlan(ctx, { apiKey: 'test', fetchImpl: protectedRequest.fetchImpl });
  assert.deepEqual(protectedResult.updates, []);
  assert.ok(protectedResult.summary);
});

test('clarification can identify a missed block without replacing the original request', async () => {
  const id = 'aaaaaaaa-0000-0000-0000-000000000000';
  const question = 'Which block did you miss?';
  const ctx = validateContext({ ...context(), day: '2026-11-14', prompt: 'Replan my missed tasks.',
    allowsRevisions: true, checksIntent: true, existingItems: [
      { ...item(510, 'Study'), id, isCompleted: false },
    ],
  }, now);
  const clarification = mockResponses(requirements({ question }));
  assert.deepEqual(await generatePlan(ctx, { apiKey: 'test', fetchImpl: clarification.fetchImpl }),
    proposal({ summary: question }));

  const answer = 'I missed Study. Move it to noon.';
  const change = timed({ id, action: 'move', carryForward: true, durationDirection: null, requestExcerpt: answer,
    earliestStart: 720, latestStart: 720 });
  const draft = proposal({ updates: [{ id, startMinute: 720, durationMinutes: 60 }] });
  const replies = mockResponses(requirements({ changes: [change] }), draft);
  const followup = validateContext({ ...ctx, clarifications: [{ question, answer }] }, now);
  assert.deepEqual(await generatePlan(followup, { apiKey: 'test', fetchImpl: replies.fetchImpl }),
    { ...draft, carryForwardItemIDs: [id] });
});

test('comparison candidate can carry a missed block forward in one call with the full request', async () => {
  const id = 'aaaaaaaa-0000-0000-0000-000000000000';
  const prompt = 'I missed Study. Move it later today.';
  const clarifications = [{ question: 'What time would you like?', answer: 'Noon' }];
  const input = { ...context(), day: '2026-11-14', prompt, clarifications, allowsRevisions: true, checksIntent: true,
    existingItems: [{ ...item(510, 'Study'), id, isCompleted: false }],
  };
  const ctx = validateContext(input, now);
  const moved = { ...proposal({ updates: [{ id, startMinute: 720, durationMinutes: 60 }] }),
    outcome: 'draft', carryForwardItemIDs: [id] };
  const { fetchImpl, requests } = mockResponses(moved);
  assert.deepEqual(await generateCandidate(ctx, { apiKey: 'test', fetchImpl }), moved);
  assert.equal(requests.length, 1);
  assert.equal(requests[0].text.format.name, 'day_plan_candidate');
  assert.deepEqual(JSON.parse(requests[0].input), ctx);

  const completed = validateContext({ ...input,
    existingItems: input.existingItems.map(block => ({ ...block, isCompleted: true })),
  }, now);
  await assert.rejects(generateCandidate(completed, {
    apiKey: 'test', fetchImpl: mockResponses(moved).fetchImpl,
  }), { status: 502 });
});

test('comparison candidate distinguishes a question from an already satisfied request', async () => {
  const ctx = validateContext({ ...context(), allowsRevisions: true, checksIntent: true }, now);
  const noChange = { ...proposal({ summary: 'Study is already at 1 PM.' }),
    outcome: 'no_change', carryForwardItemIDs: [] };
  const question = { ...noChange, outcome: 'question', summary: 'Which Study block should I move?' };
  for (const output of [noChange, question]) {
    const { fetchImpl } = mockResponses(output);
    assert.deepEqual(await generateCandidate(ctx, { apiKey: 'test', fetchImpl }), output);
  }
  const emptyDraft = { ...noChange, outcome: 'draft' };
  await assert.rejects(generateCandidate(ctx, {
    apiKey: 'test', fetchImpl: mockResponses(emptyDraft).fetchImpl,
  }), { status: 502 });
});

test('provider refusals, incomplete results, failures and invalid JSON are handled', async () => {
  const cases = [
    [Response.json({ status: 'incomplete' }), 502],
    [Response.json({ status: 'completed', output: [{ type: 'message', content: [{ type: 'refusal' }] }] }), 422],
    [Response.json({ status: 'completed', output: [] }), 502],
    [Response.json({ error: 'sensitive diagnostic' }, { status: 401 }), 503],
    [Response.json({ error: 'sensitive diagnostic' }, { status: 429 }), 429],
  ];
  for (const [response, status] of cases) {
    await assert.rejects(generatePlan(context(), { apiKey: 'test', fetchImpl: async () => response }), error => {
      assert.equal(error.status, status);
      assert.ok(!error.message.includes('sensitive'));
      return true;
    });
  }
});

test('HTTP route validates before calling OpenAI, blocks browser access, and caps request rate', async t => {
  let calls = 0;
  const server = createPlanningServer({ apiKey: 'test', now: () => now,
    generate: async () => { calls++; return { summary: 'Ready', items: [item()] }; } });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => { server.closeAllConnections(); server.close(); });
  const url = `http://127.0.0.1:${server.address().port}`;
  const send = (body, extra = {}) => fetch(`${url}/v1/plan`, { method: 'POST',
    headers: { 'Content-Type': 'application/json', ...extra }, body: JSON.stringify(body) });
  assert.equal((await fetch(`${url}/health`)).status, 200);
  assert.equal((await send(context(), { Origin: 'https://untrusted.example' })).status, 403);
  assert.equal((await send({ ...context(), prompt: '' })).status, 422);
  assert.equal(calls, 0);
  for (let i = 0; i < 6; i++) assert.equal((await send(context())).status, 200);
  assert.equal((await send(context())).status, 429);
  assert.equal(calls, 6);
});

test('oversized HTTP input is rejected without forwarding it', async t => {
  const server = createPlanningServer({ apiKey: 'test', now: () => now, generate: async () => assert.fail('Must not call') });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => { server.closeAllConnections(); server.close(); });
  const response = await fetch(`http://127.0.0.1:${server.address().port}/v1/plan`, { method: 'POST',
    headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ padding: 'x'.repeat(65_000) }) });
  assert.equal(response.status, 413);
});

test('hosted access rejects missing or incorrect credentials before generation', async t => {
  const accessToken = 'synthetic_preview_access_token_for_tests';
  let calls = 0;
  const server = createPlanningServer({ apiKey: 'test', accessToken, now: () => now,
    generate: async () => { calls++; return { summary: 'Ready', items: [item()] }; } });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => { server.closeAllConnections(); server.close(); });
  const url = `http://127.0.0.1:${server.address().port}`;
  const send = authorization => fetch(`${url}/v1/plan`, { method: 'POST',
    headers: { 'Content-Type': 'application/json', ...(authorization ? { Authorization: authorization } : {}) },
    body: JSON.stringify(context()) });
  assert.equal((await fetch(`${url}/health`)).status, 200);
  for (const credential of [undefined, 'Bearer wrong', `Bearer ${'x'.repeat(accessToken.length)}`]) {
    assert.equal((await send(credential)).status, 401);
  }
  assert.equal(calls, 0);
  assert.equal((await send(`Bearer ${accessToken}`)).status, 200);
  assert.equal(calls, 1);
});
