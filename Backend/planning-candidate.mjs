import { PlanningError, requestStructured, revisionSchema, validateProposal } from './planner.mjs';
import { conversationInstructions } from './planning-intent.mjs';

const outcomes = ['draft', 'question', 'no_change'];
const schema = {
  ...revisionSchema,
  required: [...revisionSchema.required, 'outcome', 'carryForwardItemIDs'],
  properties: {
    ...revisionSchema.properties,
    outcome: { type: 'string', enum: outcomes },
    carryForwardItemIDs: { type: 'array', items: { type: 'string' } },
  },
};

const instructions = `Draft concrete edits to the selected Today or Tomorrow from the full request.
${conversationInstructions}
Honor explicit times, durations, ordering, free time, and existing commitments. Choose sensible defaults
for open choices and make the smallest useful edit for a targeted request. For a full-day plan, account
for practical steps and transitions. Aim for a compact schedule with room for meaningful breaks and travel.

Use new items for new activities, and updates or removals with existing IDs for changes to saved items.
Keep completed blocks protected. A general replan can move future flexible blocks while preserving their
durations. Resize, unschedule, or cancel saved blocks only when requested. An incomplete block that has
started can move later today when the user identifies it and asks to move it or says they missed it and
want it fit in. List its ID in both updates and carryForwardItemIDs. Use the original ID for a move.

Use minutes after local midnight, null for unscheduled, durations from 15 through 240 in 15-minute steps,
and no overlaps. Start new or moved activities at or after earliestStartMinute. Keep a flexible task
unscheduled when it cannot fit, and say what was left unresolved. Use short titles and set note to an
empty string unless an assumption matters to that block.

Return outcome=draft with concrete changes when possible. Ask one focused question with outcome=question
when a real conflict or unclear target requires a decision. Use outcome=no_change with a brief explanation
when the request is already satisfied or there is no useful change to offer. For either of these outcomes,
return empty changes. Put the question or explanation in summary. Use the user's language.`;

// This candidate is used by the local comparison runner.
export async function generateCandidate(context, { apiKey, model = 'gpt-6-luna', fetchImpl = fetch, signal } = {}) {
  if (!context.allowsRevisions) throw new PlanningError(422, 'The candidate requires revision support.');
  const result = await requestStructured(context, {
    apiKey, model, fetchImpl, signal, instructions, schema, name: 'day_plan_candidate',
    effort: 'medium', maxOutputTokens: 5000,
  });
  const invalid = () => new PlanningError(502, 'The candidate could not produce a valid proposal.');
  if (!result || !outcomes.includes(result.outcome) || !Array.isArray(result.carryForwardItemIDs) ||
      result.carryForwardItemIDs.some(id => typeof id !== 'string')) {
    throw invalid();
  }

  const { outcome, carryForwardItemIDs, ...draft } = result;
  const startedMoves = new Set(carryForwardItemIDs.map(id => id.toLowerCase()));
  validateProposal(draft, context, startedMoves);
  const updatedIDs = new Set(draft.updates.map(update => update.id.toLowerCase()));
  const eligibleIDs = new Set(context.existingItems.filter(item =>
    !item.canEdit && !item.isCompleted && item.startMinute !== null && context.day === context.currentDay
  ).map(item => item.id.toLowerCase()));
  if (startedMoves.size !== carryForwardItemIDs.length ||
      [...startedMoves].some(id => !updatedIDs.has(id) || !eligibleIDs.has(id))) {
    throw invalid();
  }

  const changeCount = draft.items.length + draft.updates.length + draft.removals.length;
  if ((outcome === 'draft') !== (changeCount > 0) || (outcome !== 'draft' && !draft.summary.trim())) {
    throw invalid();
  }
  return result;
}
