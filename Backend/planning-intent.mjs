const string = { type: 'string' };
const boolean = { type: 'boolean' };
const minuteOrNull = { type: ['integer', 'null'] };
const stringOrNull = { type: ['string', 'null'] };
const array = items => ({ type: 'array', items });
const object = properties => ({
  type: 'object', additionalProperties: false, properties, required: Object.keys(properties),
});
const timing = {
  earliestStart: minuteOrNull,
  latestStart: minuteOrNull,
  finishBy: minuteOrNull,
  totalMinutes: minuteOrNull,
  after: array(string),
};
const actions = ['move', 'resize', 'moveAndResize', 'unschedule', 'remove'];

export const intentSchema = object({
  question: stringOrNull,
  replan: boolean,
  keep: array(string),
  free: array(object({ start: { type: 'integer' }, end: { type: 'integer' } })),
  tasks: array(object({
    key: string, title: string, canSplit: boolean, unscheduled: boolean, repeatExisting: boolean, ...timing,
  })),
  changes: array(object({
    id: string, action: { type: 'string', enum: actions }, carryForward: boolean,
    requestExcerpt: string, ...timing,
  })),
});

export const intentInstructions = `Read the user's request and selected day. Return requirements for a separate
scheduler. Capture every requested activity, its requested total duration, fixed start or start window,
deadline, ordering, explicit free time, and saved items to keep fixed. Use local minutes after midnight.
Use clarification answers to complete or correct the original request. Planner questions are context only.
Use the same earliestStart and latestStart for an exact start. Only encode a time, order, or duration as
a requirement when stated or clearly implied. Use null when the scheduler should choose, and a short unique
key for each new task (task-1, task-2, ...). Each after entry is a task key or saved ID whose activity must
finish first. Capture stated travel time and other requested steps separately when they have distinct durations.
Use canSplit for totals that may be spread over the day. Use unscheduled when the user asks to leave it off
the timeline. Only set repeatExisting if the user asks for another occurrence of a saved activity.

Resolve named saved blocks to their IDs. Put explicit operations on saved blocks in changes, and include the
exact excerpt of the request authorizing each operation. Replan alone means replan future flexible blocks,
keeping durations and commitments identified as fixed. When a user asks to move a named earlier block,
or says it was missed and wants to fit it into the rest of the day, use the original ID in changes and set
carryForward=true if the block has started already. This is only for an incomplete block on Today, and
only for moving it to a new future start. For a request to carry forward all missed blocks, use what the
user tells you was missed. An explicitly identified group may match several saved IDs. An unchecked
earlier block alone does not prove it was missed.
Never create a second task to represent a saved block that is being moved. Keep completed blocks protected.
Use keep for named protected commitments. Only allow a resize, unschedule, or removal when requested.

If a consequential ambiguity prevents a useful schedule, return one focused question in the user's language,
preserving the useful information in the request for when the user answers. Ask which blocks were missed if
the request doesn't identify them. Ask to select Today for "from now" when a different day is open. If a fixed
appointment has no end or duration, ask for that. Times must fit on the selected day. The app uses durations
in 15-minute increments, with a maximum 240 minutes per block. Ask what to use for an incompatible explicit
duration. Otherwise leave question null and let the scheduler decide flexible details.`;

const localMinute = value => Number.isInteger(value) && value >= 0 && value <= 1440;
const normalize = value => value.normalize('NFKC').trim().replace(/\s+/g, ' ').toLowerCase();
const invalidIntent = () => new Error('The requirements could not be read.');

export function compileIntent(value, context) {
  if (value && typeof value.question === 'string' && value.question.trim() && value.question.length <= 500) {
    return { question: value.question };
  }
  if (!value || value.question !== null || typeof value.replan !== 'boolean' ||
      !Array.isArray(value.tasks) || !Array.isArray(value.changes) || !Array.isArray(value.keep) ||
      !Array.isArray(value.free) || value.tasks.length + value.changes.length > 24 || value.free.length > 24) {
    throw invalidIntent();
  }
  const originals = new Map(context.existingItems.map(item => [item.id.toLowerCase(), item]));
  const keep = new Set(value.keep.map(id => typeof id === 'string' ? id.toLowerCase() : ''));
  if ([...keep].some(id => !originals.has(id))) throw invalidIntent();

  const tasks = new Map();
  for (const task of value.tasks) {
    if (!task || typeof task.key !== 'string' || !/^task-\d{1,2}$/.test(task.key) || tasks.has(task.key) ||
        typeof task.title !== 'string' || !task.title.trim() || task.title.length > 200 ||
        [task.canSplit, task.unscheduled, task.repeatExisting].some(flag => typeof flag !== 'boolean')) {
      throw invalidIntent();
    }
    tasks.set(task.key, task);
  }

  const changes = new Map();
  const startedMoves = new Set();
  const userText = [context.prompt, ...(context.clarifications ?? []).map(entry => entry.answer)].map(normalize);
  for (const change of value.changes) {
    const id = typeof change?.id === 'string' ? change.id.toLowerCase() : '';
    const original = originals.get(id);
    if (!original || changes.has(id) || keep.has(id) || !actions.includes(change.action) ||
        typeof change.carryForward !== 'boolean' || typeof change.requestExcerpt !== 'string' ||
        !normalize(change.requestExcerpt) || !userText.some(source => source.includes(normalize(change.requestExcerpt)))) {
      throw invalidIntent();
    }
    if (!original.canEdit) {
      if (!change.carryForward || original.isCompleted || original.startMinute === null ||
          context.day !== context.currentDay || !['move', 'moveAndResize'].includes(change.action)) {
        throw invalidIntent();
      }
      startedMoves.add(id);
    }
    changes.set(id, change);
  }

  for (const [key, entry] of [...tasks, ...changes]) {
    const { earliestStart, latestStart, finishBy, totalMinutes, after } = entry;
    if ([earliestStart, latestStart, finishBy].some(time => time !== null && !localMinute(time)) ||
        (earliestStart !== null && latestStart !== null && earliestStart > latestStart) ||
        (totalMinutes !== null && (!Number.isInteger(totalMinutes) || totalMinutes < 15 ||
          totalMinutes > 1440 || totalMinutes % 15 !== 0)) ||
        !Array.isArray(after) || after.length > 24 || after.some(id => typeof id !== 'string' ||
          id.toLowerCase() === key || (!tasks.has(id) && !originals.has(id.toLowerCase())))) {
      throw invalidIntent();
    }
  }
  if (value.free.some(window => !window || !localMinute(window.start) || !localMinute(window.end) ||
      window.start >= window.end)) throw invalidIntent();

  return { tasks, changes, keep, originals, startedMoves, free: value.free, replan: value.replan };
}

function end(block) { return block.startMinute + block.durationMinutes; }

export function checkIntent(plan, intent) {
  const fail = message => { throw new Error(message); };
  const final = new Map([...intent.originals].map(([id, item]) => [id, [item]]));
  const savedTitles = new Set([...intent.originals.values()].map(item => normalize(item.title)));
  const additions = new Map();

  for (const item of plan.items) {
    const task = intent.tasks.get(item.taskKey);
    if (!task && item.taskKey !== null) fail('Use the provided task keys for requested tasks.');
    if (!task?.repeatExisting &&
        (savedTitles.has(normalize(item.title)) || (task && savedTitles.has(normalize(task.title))))) {
      fail('Use the saved block ID for a move instead of creating a duplicate.');
    }
    if (!task) continue;
    if (!additions.has(item.taskKey)) additions.set(item.taskKey, []);
    additions.get(item.taskKey).push(item);
  }

  const revised = new Set();
  for (const update of plan.updates) {
    const id = update.id.toLowerCase();
    const original = intent.originals.get(id);
    const change = intent.changes.get(id);
    const moved = update.startMinute !== original.startMinute;
    const resized = update.durationMinutes !== original.durationMinutes;
    if (intent.keep.has(id) || (!change && (!intent.replan || resized || update.startMinute === null))) {
      fail('Keep protected blocks fixed and only move future blocks during a general replan.');
    }
    const action = change?.action ?? 'move';
    const matches = {
      move: moved && !resized && update.startMinute !== null,
      resize: !moved && resized,
      moveAndResize: moved && resized && update.startMinute !== null,
      unschedule: moved && !resized && update.startMinute === null,
      remove: false,
    };
    if (!matches[action]) fail('Use only the type of edit the user requested for each saved block.');
    final.set(id, [update]);
    revised.add(id);
  }
  for (const removal of plan.removals) {
    const id = removal.toLowerCase();
    if (intent.changes.get(id)?.action !== 'remove') fail('Only remove blocks the user asked to cancel.');
    final.delete(id);
    revised.add(id);
  }
  for (const id of intent.changes.keys()) {
    if (!revised.has(id)) fail('Include every requested edit to a saved block.');
  }
  for (const [key, task] of intent.tasks) {
    const blocks = additions.get(key) ?? [];
    if (!blocks.length) fail('Include a block for every requested task.');
    if (!task.canSplit && blocks.length > 1) fail('Keep activities that cannot be split in a single block.');
    if (blocks.some(block => (block.startMinute === null) !== task.unscheduled)) {
      fail('Put requested tasks on the timeline or unscheduled list as specified.');
    }
    final.set(key, blocks);
  }
  for (const [key, entry] of [...intent.tasks, ...intent.changes]) {
    const blocks = final.get(key);
    if (!blocks) continue;
    if (entry.totalMinutes !== null &&
        blocks.reduce((total, block) => total + block.durationMinutes, 0) !== entry.totalMinutes) {
      fail('Match the requested total duration for every task and edit.');
    }
    const scheduled = blocks.filter(block => block.startMinute !== null);
    const first = Math.min(...scheduled.map(block => block.startMinute));
    if ((entry.earliestStart !== null && (!scheduled.length || first < entry.earliestStart)) ||
        (entry.latestStart !== null && (!scheduled.length || first > entry.latestStart)) ||
        (entry.finishBy !== null && (!scheduled.length || scheduled.some(block => end(block) > entry.finishBy)))) {
      fail('Honor the requested start windows and deadlines.');
    }
    for (const dependency of entry.after) {
      const earlier = final.get(dependency.toLowerCase());
      if (!scheduled.length || !earlier?.length ||
          earlier.some(block => block.startMinute === null || end(block) > first)) {
        fail('Finish prerequisite activities before dependent activities begin.');
      }
    }
  }
  for (const block of [...plan.items, ...plan.updates]) {
    if (block.startMinute !== null && intent.free.some(window =>
        block.startMinute < window.end && window.start < end(block))) {
      fail('Keep the requested free-time windows clear.');
    }
  }
}
