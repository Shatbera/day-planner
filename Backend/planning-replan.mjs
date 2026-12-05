import { PlanningError, durations, isItemID, minute, requestStructured, revisionSchema, validateProposal } from './planner.mjs';
import { dayContextInstructions } from './planning-intent.mjs';

const ids = { type: 'array', items: { type: 'string' } };
const { summary, ...changes } = revisionSchema.properties;
const schema = {
  type: 'object', additionalProperties: false,
  properties: {
    ...changes,
    carryForwardItemIDs: ids,
    keepItemIDs: ids,
    swapItemIDs: ids,
    shiftConflicts: { type: 'boolean' },
    keepFree: { type: 'array', items: {
      type: 'object', additionalProperties: false, required: ['startMinute', 'endMinute'],
      properties: { startMinute: { type: 'integer' }, endMinute: { type: 'integer' } },
    } },
  },
};
schema.required = Object.keys(schema.properties);

const instructions = `Turn the user's command into a useful draft of timeline edits. Reply with edits only.
For an unrelated or already satisfied request, return empty edit arrays. Choose sensible details when
the user leaves them open. Prefer the smallest useful changes. Respect specified times, durations,
ordering, and free time. Put explicit free windows in keepFree. Never change fixedItemIDs.
If the exact request cannot fit, draft a helpful partial edit when it respects hard constraints.
${dayContextInstructions}

Use items for new blocks and updates or removals with saved IDs for existing blocks. Only remove saved
blocks when explicitly requested. Preserve other blocks unless the request calls for rearranging them.
For an explicit swap of two scheduled blocks, give their two IDs in swapItemIDs and omit their updates.
For an extension or a new appointment that can push flexible blocks, give its placement and set
shiftConflicts=true if the user authorized rearranging the day. The scheduler will move conflicting
future flexible blocks later, use gaps, and leave overflowing blocks unscheduled. Put any known fixed
commitments in keepItemIDs so they cannot be shifted. Leave shiftConflicts=false for a targeted edit
that should leave the rest in place.

An in-progress incomplete block can be extended in place when requested. Preserve its start and set
its final duration. Move a started block only if the user identifies it and asks to move it later
today. For those moves include its ID in carryForwardItemIDs. Preserve completed blocks.
Use local wall-clock minutes, null for unscheduled, and durations from 15 through 240 in 15-minute steps.
New or moved blocks must start at or after earliestStartMinute. Use empty strings for notes.`;

const end = block => block.startMinute + block.durationMinutes;
const byStart = (a, b) => a.startMinute - b.startMinute;
const overlaps = (a, b) => a.startMinute !== null && b.startMinute !== null &&
  a.startMinute < end(b) && b.startMinute < end(a);

function readIDs(ids, originals) {
  if (!Array.isArray(ids) || ids.length > originals.size) return null;
  const keys = new Set();
  for (const id of ids) {
    if (!isItemID(id)) return null;
    const key = id.toLowerCase();
    if (!originals.has(key) || keys.has(key)) return null;
    keys.add(key);
  }
  return keys;
}

function nextStart(block, occupied) {
  let start = block.startMinute;
  for (const other of occupied.toSorted(byStart)) {
    if (start + block.durationMinutes <= other.startMinute) break;
    start = Math.max(start, end(other));
  }
  return start + block.durationMinutes <= 1440 ? start : null;
}

function shiftConflicts(plan, context, protectedIDs, free) {
  const changed = new Set([...plan.updates.map(block => block.id), ...plan.removals].map(id => id.toLowerCase()));
  const remaining = context.existingItems.filter(block => block.startMinute !== null && !changed.has(block.id.toLowerCase()));
  const flexible = remaining.filter(block => block.canEdit && !protectedIDs.has(block.id.toLowerCase()));
  const movable = new Set(flexible.map(block => block.id));
  const occupied = [
    ...free, ...plan.items, ...plan.updates, ...remaining.filter(block => !movable.has(block.id)),
  ].filter(block => block.startMinute !== null);
  for (const block of flexible.sort(byStart)) {
    if (!occupied.some(other => overlaps(block, other))) {
      occupied.push(block);
      continue;
    }
    const startMinute = nextStart({ ...block, startMinute: Math.max(block.startMinute, context.earliestStartMinute) },
      occupied);
    const update = { id: block.id, startMinute, durationMinutes: block.durationMinutes };
    plan.updates.push(update);
    if (startMinute !== null) occupied.push(update);
  }
}

export async function generateReplan(context, { apiKey, model = 'gpt-6-luna', signal, fetchImpl = fetch, fixedItemIDs } = {}) {
  const originals = new Map(context.existingItems.map(item => [item.id.toLowerCase(), item]));
  const fixed = readIDs(fixedItemIDs, originals);
  if (!context.allowsRevisions || !fixed) throw new PlanningError(422, 'Invalid timeline context.');
  const input = {
    day: context.day, currentDay: context.currentDay, timeZone: context.timeZone, currentMinute: context.currentMinute,
    earliestStartMinute: context.earliestStartMinute, prompt: context.prompt, existingItems: context.existingItems,
    referenceDay: context.referenceDay, fixedItemIDs: [...fixed],
  };
  const draft = await requestStructured(input, {
    apiKey, model, signal, fetchImpl, instructions, schema, name: 'timeline_command', effort: 'medium', maxOutputTokens: 4000,
  });
  if (!draft || ![draft.items, draft.updates, draft.removals, draft.keepFree].every(Array.isArray) ||
      typeof draft.shiftConflicts !== 'boolean') return null;

  const keep = readIDs(draft.keepItemIDs, originals);
  const carry = readIDs(draft.carryForwardItemIDs, originals);
  const swap = readIDs(draft.swapItemIDs, originals);
  if (!keep || !carry || !swap || (swap.size !== 0 && swap.size !== 2)) return null;
  const protectedIDs = new Set([...fixed, ...keep]);
  const free = [];
  for (const window of draft.keepFree) {
    if (!window || !Number.isInteger(window.startMinute) || !minute(window.startMinute) ||
        !Number.isInteger(window.endMinute) || window.endMinute <= window.startMinute || window.endMinute > 1440) return null;
    free.push({ startMinute: window.startMinute, durationMinutes: window.endMinute - window.startMinute });
  }

  const plan = { summary: '', items: draft.items, updates: draft.updates, removals: draft.removals,
    carryForwardItemIDs: [...carry] };
  if (![...plan.items, ...plan.updates].every(block =>
    block && minute(block.startMinute) && durations.includes(block.durationMinutes))) return null;
  if (swap.size) {
    const pair = [...swap].map(id => originals.get(id));
    if (pair.some(block => !block.canEdit || block.startMinute === null)) return null;
    const [first, second] = pair.sort(byStart);
    const changed = readIDs([...plan.updates.map(block => block.id), ...plan.removals], originals);
    if (!changed || [...swap].some(id => changed.has(id) || protectedIDs.has(id))) return null;
    const reserved = [...free, ...plan.items, ...plan.updates, ...context.existingItems.filter(block => {
      const id = block.id.toLowerCase();
      return !swap.has(id) && !changed.has(id);
    })].filter(block => block.startMinute !== null);
    const startMinute = nextStart({
      startMinute: Math.max(first.startMinute, context.earliestStartMinute), durationMinutes: second.durationMinutes,
    }, reserved);
    if (startMinute === null) return null;
    const earlier = { id: second.id, startMinute, durationMinutes: second.durationMinutes };
    const laterStart = nextStart({
      startMinute: Math.max(second.startMinute, end(earlier)), durationMinutes: first.durationMinutes,
    }, [...reserved, earlier]);
    if (laterStart === null) return null;
    plan.updates.push(earlier, { id: first.id, startMinute: laterStart, durationMinutes: first.durationMinutes });
  }
  const edited = readIDs([...plan.updates.map(block => block?.id), ...plan.removals], originals);
  if (!edited || [...edited].some(id => protectedIDs.has(id))) return null;
  if ([...carry].some(id => {
    const original = originals.get(id);
    return original.canEdit || original.isCompleted || original.startMinute === null ||
      context.day !== context.currentDay ||
      !plan.updates.some(block => block.id.toLowerCase() === id && block.startMinute > original.startMinute);
  })) return null;
  if ([...plan.items, ...plan.updates].some(block => free.some(window => overlaps(block, window)))) return null;
  if (draft.shiftConflicts) shiftConflicts(plan, context, protectedIDs, free);
  if (plan.items.length + plan.updates.length + plan.removals.length === 0) return null;
  try {
    return validateProposal(plan, context, carry, { forReplan: true });
  } catch (error) {
    if (error instanceof PlanningError) return null;
    throw error;
  }
}
