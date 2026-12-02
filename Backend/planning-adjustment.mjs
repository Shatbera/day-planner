import {
  PlanningError, durations, isItemID, minute, requestStructured, revisionSchema, text, validateProposal,
} from './planner.mjs';
import { dayContextInstructions } from './planning-intent.mjs';

const outcomes = ['draft', 'question', 'no_change'];
const ids = { type: 'array', items: { type: 'string' } };
const savedEdit = revisionSchema.properties.updates.items;
const schema = {
  ...revisionSchema,
  required: [...revisionSchema.required, 'outcome', 'restores', 'carryForwardItemIDs'],
  properties: {
    ...revisionSchema.properties,
    outcome: { type: 'string', enum: outcomes },
    restores: ids,
    carryForwardItemIDs: ids,
    updates: { type: 'array', items: {
      ...savedEdit,
      required: [...savedEdit.required, 'title'],
      properties: { ...savedEdit.properties, title: { type: ['string', 'null'] } },
    } },
  },
};

const instructions = `Revise the current Day Planner draft with the smallest useful set of edits.
${dayContextInstructions}
The original request, its answers, and earlier adjustment turns give context. The current draft
includes any manual edits and is authoritative. Read the latest adjustment request and its answers
together. Questions provide context for their answers. Honor any earlier user constraints that the
latest instruction does not change. Choose
sensible amounts when the user delegates them, and ask only when a decision blocks a useful edit.

Return only the changes to make, using IDs from draft.items (new suggestions) or existingItems
(saved blocks). Compute availability after applying the current draft, whose saved updates and
removals override the existing schedule. An identical occurrence already in the draft counts as
present when copying. Omit anything that should stay as it is.
- Use items only for genuinely new suggestions.
- Use updates with the target ID, its final local startMinute (null for unscheduled), and final
  durationMinutes. Use title=null to keep its current draft title. Read relative times and
  duration changes against the draft block the user refers to.
- Use removals to drop a draft suggestion or propose removing a saved block when requested.
- Use restores to undo a proposed edit or removal of a saved block and return it to its saved state.
  To restore it with a different time or duration, use updates instead.
- Preserve completed blocks. Only explicitly requested moves of incomplete started blocks to later
  today can change their old start. For a newly requested move like this, include its ID in both
  updates and carryForwardItemIDs. An earlier carry-forward stays in place when untouched.

Keep changes on the selected day, without overlaps. Use 15-minute durations from 15 to 240 minutes.
Start new or moved blocks at or after earliestStartMinute. Keep fixed commitments and honor explicitly
requested free time. Return outcome=draft for edits. If a real ambiguity requires a question, use
outcome=question. If no change is needed or possible, use outcome=no_change. In both cases provide a
brief summary in the user's language and leave all edit arrays empty.`;

function invalidRequest() {
  return new PlanningError(422, 'The current draft or adjustment could not be read.');
}

function invalidEdit() {
  return new PlanningError(502, 'The adjustment could not be applied to this draft. Try a different request.');
}

function validTurn(turn) {
  return turn && text(turn.instruction, 2000) && Array.isArray(turn.clarifications) &&
    turn.clarifications.length <= 8 && turn.clarifications.every(entry =>
      entry && text(entry.question, 2000) && text(entry.answer, 2000)) &&
    turn.instruction.length + turn.clarifications.reduce((size, entry) => size + entry.answer.length, 0) <= 2000;
}

function validTiming(block) {
  return block && minute(block.startMinute) && durations.includes(block.durationMinutes);
}

function readDraft(value, saved) {
  if (!value || !Array.isArray(value.items) || !Array.isArray(value.updates) || !Array.isArray(value.removals) ||
      !Array.isArray(value.carryForwardItemIDs) ||
      value.items.length + value.updates.length + value.removals.length > 24 ||
      value.carryForwardItemIDs.length > value.updates.length) throw invalidRequest();

  const allIDs = new Set();
  function readID(id, isSaved) {
    if (!isItemID(id)) throw invalidRequest();
    const key = id.toLowerCase();
    if (allIDs.has(key) || saved.has(key) !== isSaved) throw invalidRequest();
    allIDs.add(key);
    return key;
  }

  const items = value.items.map(item => {
    const startMinute = item?.startMinute ?? null;
    if (!item || !validTiming({ ...item, startMinute }) || !text(item.title, 200) ||
        typeof item.durationIsEstimate !== 'boolean' || !text(item.note, 500, true)) throw invalidRequest();
    return { id: readID(item.id, false), title: item.title, startMinute, durationMinutes: item.durationMinutes,
      durationIsEstimate: item.durationIsEstimate, note: item.note };
  });
  const updates = value.updates.map(update => {
    const startMinute = update?.startMinute ?? null;
    if (!update || !validTiming({ ...update, startMinute }) ||
        (update.title != null && !text(update.title, 200))) throw invalidRequest();
    return { id: readID(update.id, true), startMinute, durationMinutes: update.durationMinutes,
      title: update.title ?? null };
  });
  const removals = value.removals.map(id => readID(id, true));
  const updateIDs = new Set(updates.map(update => update.id));
  const carryForwardItemIDs = value.carryForwardItemIDs.map(id => {
    if (!isItemID(id) || !updateIDs.has(id.toLowerCase())) throw invalidRequest();
    return id.toLowerCase();
  });
  if (new Set(carryForwardItemIDs).size !== carryForwardItemIDs.length) throw invalidRequest();
  return { items, updates, removals, carryForwardItemIDs };
}

export async function generateAdjustment(context, { apiKey, model = 'gpt-6-luna', fetchImpl = fetch, signal } = {}) {
  const adjustment = context.adjustment;
  if (!context.allowsRevisions || !adjustment || !validTurn(adjustment.request) ||
      !Array.isArray(adjustment.history) || adjustment.history.length > 4 ||
      !adjustment.history.every(validTurn)) throw invalidRequest();
  const saved = new Map(context.existingItems.map(item => [item.id.toLowerCase(), item]));
  const draft = readDraft(adjustment.draft, saved);
  const patch = await requestStructured({ ...context, adjustment: {
    request: adjustment.request, history: adjustment.history, draft,
  } }, {
    apiKey, model, fetchImpl, signal, instructions, schema, name: 'day_plan_adjustment',
    effort: 'medium', maxOutputTokens: 5000,
  });
  return mergeAdjustment(context, draft, saved, patch);
}

function mergeAdjustment(context, draft, saved, patch) {
  if (!patch || !outcomes.includes(patch.outcome) || !text(patch.summary, 2000, patch.outcome === 'draft') ||
      ![patch.items, patch.updates, patch.removals, patch.restores, patch.carryForwardItemIDs].every(Array.isArray)) {
    throw invalidEdit();
  }
  const count = patch.items.length + patch.updates.length + patch.removals.length + patch.restores.length;
  if (patch.outcome !== 'draft') {
    if (count || patch.carryForwardItemIDs.length) throw invalidEdit();
    return { outcome: patch.outcome, summary: patch.summary, items: [], updates: [], removals: [] };
  }
  if (!count || count > 24 || patch.carryForwardItemIDs.length > patch.updates.length) throw invalidEdit();

  const items = new Map(draft.items.map(item => [item.id, item]));
  const updates = new Map(draft.updates.map(update => [update.id, update]));
  const removals = new Set(draft.removals);
  const carry = new Set(draft.carryForwardItemIDs);
  const touched = new Set();
  function take(id) {
    if (!isItemID(id)) throw invalidEdit();
    const key = id.toLowerCase();
    if (touched.has(key) || (!items.has(key) && !saved.has(key))) throw invalidEdit();
    touched.add(key);
    return key;
  }

  for (const id of patch.restores.map(take)) {
    if (!updates.has(id) && !removals.has(id)) throw invalidEdit();
    updates.delete(id);
    removals.delete(id);
    carry.delete(id);
  }
  for (const id of patch.removals.map(take)) {
    if (!items.delete(id)) {
      updates.delete(id);
      carry.delete(id);
      removals.add(id);
    }
  }
  const movedSaved = new Set();
  for (const update of patch.updates) {
    const id = take(update?.id);
    if (!validTiming(update) || (update.title !== null && !text(update.title, 200))) throw invalidEdit();
    const { startMinute, durationMinutes } = update;
    const item = items.get(id);
    if (item) {
      items.set(id, { ...item, title: update.title ?? item.title, startMinute, durationMinutes,
        durationIsEstimate: item.durationIsEstimate && durationMinutes === item.durationMinutes });
      continue;
    }
    const original = saved.get(id);
    const title = update.title ?? updates.get(id)?.title ?? original.title;
    removals.delete(id);
    if (startMinute === original.startMinute && durationMinutes === original.durationMinutes && title === original.title) {
      updates.delete(id);
      carry.delete(id);
    } else {
      updates.set(id, { id, title: title === original.title ? null : title, startMinute, durationMinutes });
      movedSaved.add(id);
    }
  }
  for (const id of patch.carryForwardItemIDs) {
    if (!isItemID(id)) throw invalidEdit();
    const key = id.toLowerCase();
    const original = saved.get(key);
    if (!movedSaved.has(key) || original.canEdit || original.isCompleted || original.startMinute === null ||
        context.day !== context.currentDay) throw invalidEdit();
    carry.add(key);
  }
  const result = {
    outcome: 'draft', summary: patch.summary, items: [...items.values(), ...patch.items],
    updates: [...updates.values()], removals: [...removals], carryForwardItemIDs: [...carry],
  };
  return validateProposal(result, context, carry);
}
