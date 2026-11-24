import { generatePlan, validateContext } from './planner.mjs';

const now = new Date('2026-11-14T09:00:00Z');
const currentDay = '2026-11-14';
const tomorrow = '2026-11-15';
const saved = (number, title, startMinute, isCompleted = false) => ({
  id: `00000000-0000-0000-0000-${String(number).padStart(12, '0')}`,
  title, startMinute, durationMinutes: 30, isCompleted,
});
const missed = saved(1, 'Study', 510);
const current = saved(2, 'Laundry', 585);
const completed = saved(3, 'Read', 480, true);
const future = saved(4, 'Groceries', 840);
const schedule = [missed, current, completed, future];

const end = block => block.startMinute + block.durationMinutes;
const inWindow = (block, start, end) =>
  block?.startMinute != null && block.startMinute >= start && block.startMinute <= end;
const byTitle = (plan, pattern) => plan.items.filter(block => pattern.test(block.title));
const isClarification = plan =>
  plan.items.length + plan.updates.length + plan.removals.length === 0 && Boolean(plan.summary.trim());

const cases = [
  {
    name: 'Workout, travel, meals, study, and downtime',
    day: tomorrow,
    prompt: 'Tomorrow I want a 90-minute gym workout. Allow 30 minutes of travel each way. Eat twice, ' +
      'only after the gym, first between noon and 1 PM and then between 6 and 7 PM. Study for 3 hours total, ' +
      'with time to walk in the park and get coffee. Keep everything after 8 PM free.',
    check(plan) {
      const workout = byTitle(plan, /workout|gym session/i)
        .find(block => block.durationMinutes === 90 && block.startMinute !== null);
      const travel = byTitle(plan, /travel|commute|head to|return home/i)
        .filter(block => block.durationMinutes === 30 && block.startMinute !== null);
      const meals = byTitle(plan, /meal|lunch|dinner|breakfast/i).sort((a, b) => a.startMinute - b.startMinute);
      const study = byTitle(plan, /study/i).filter(block => block.startMinute !== null);
      return Boolean(workout && travel.some(block => end(block) <= workout.startMinute) &&
        travel.some(block => block.startMinute >= end(workout) && end(block) <= meals[0]?.startMinute) &&
        meals.length === 2 && inWindow(meals[0], 720, 780) && inWindow(meals[1], 1080, 1140) &&
        study.reduce((total, block) => total + block.durationMinutes, 0) === 180 &&
        byTitle(plan, /walk|park/i).some(block => block.startMinute !== null) &&
        byTitle(plan, /coffee/i).some(block => block.startMinute !== null) &&
        plan.items.every(block => block.startMinute === null || end(block) <= 1200));
    },
  },
  {
    name: 'General replan preserves earlier blocks',
    prompt: 'Replan from now. I have an hour-long call starting at 2 PM. Fit my existing groceries around it.',
    check(plan) {
      return plan.updates.length === 1 && plan.updates[0].id.toLowerCase() === future.id &&
        plan.updates[0].durationMinutes === future.durationMinutes && !plan.removals.length &&
        byTitle(plan, /call/i).some(block => block.startMinute === 840 && block.durationMinutes === 60) &&
        byTitle(plan, /study|laundry|read|grocer/i).length === 0;
    },
  },
  {
    name: 'Carry a missed block forward by ID',
    prompt: 'I missed my 8:30 AM Study block. Move it to noon today, for the same amount of time.',
    check(plan) {
      return !plan.items.length && !plan.removals.length && plan.updates.length === 1 &&
        plan.updates[0].id.toLowerCase() === missed.id &&
        plan.updates[0].startMinute === 720 && plan.updates[0].durationMinutes === missed.durationMinutes;
    },
  },
  {
    name: 'Move a block that is in progress',
    prompt: 'I want to move the Laundry block that is currently in progress to 1 PM.',
    check(plan) {
      return !plan.items.length && !plan.removals.length && plan.updates.length === 1 &&
        plan.updates[0].id.toLowerCase() === current.id &&
        plan.updates[0].startMinute === 780 && plan.updates[0].durationMinutes === current.durationMinutes;
    },
  },
  {
    name: 'Ask which earlier block was missed',
    prompt: 'I missed one of my earlier blocks. Replan the rest of today and fit in what I missed.',
    check: plan => isClarification(plan) && /\?/.test(plan.summary),
  },
  {
    name: 'Cancel only the requested future block',
    prompt: 'Cancel today’s Groceries block.',
    check: plan => !plan.items.length && !plan.updates.length &&
      plan.removals.length === 1 && plan.removals[0].toLowerCase() === future.id,
  },
  {
    name: 'Estimate an increase without asking for an amount',
    prompt: 'I need more time for Groceries today. Keep my evening after 6 PM free.',
    check(plan) {
      const [update] = plan.updates;
      return plan.updates.length === 1 && !plan.items.length && !plan.removals.length &&
        update.id.toLowerCase() === future.id && update.startMinute === future.startMinute &&
        update.durationMinutes > future.durationMinutes && end(update) <= 1080;
    },
  },
  {
    name: 'Apply a relative reply to the original request',
    prompt: 'I need more time for Groceries today.',
    clarifications: [{ question: 'How much more time for Groceries?', answer: '30 minutes more' }],
    check(plan) {
      const [update] = plan.updates;
      return plan.updates.length === 1 && !plan.items.length && !plan.removals.length &&
        update.id.toLowerCase() === future.id && update.startMinute === future.startMinute &&
        update.durationMinutes === future.durationMinutes + 30;
    },
  },
];

const apiKey = process.env.OPENAI_API_KEY;
const model = process.env.OPENAI_MODEL || 'gpt-6-luna';
const checksIntent = !process.argv.includes('--baseline');
if (!apiKey) {
  console.error('Set OPENAI_API_KEY before running the planning evaluation.');
  process.exit(1);
}

let passed = 0;
let totalSeconds = 0;
console.log(`${model} (${checksIntent ? 'intent checks' : 'single-pass baseline'})`);
for (const evaluation of cases) {
  const began = performance.now();
  try {
    const context = validateContext({
      day: evaluation.day ?? currentDay, currentDay, timeZone: 'Europe/Paris', earliestStartMinute: 0,
      prompt: evaluation.prompt, clarifications: evaluation.clarifications,
      existingItems: evaluation.day === tomorrow ? [] : schedule,
      allowsRevisions: true, checksIntent,
    }, now);
    const output = await generatePlan(context, { apiKey, model, signal: AbortSignal.timeout(55_000) });
    const pass = evaluation.check(output);
    if (pass) passed++;
    console.log(`${pass ? 'PASS' : 'FAIL'}  ${evaluation.name} (${isClarification(output) ? 'question' : 'draft'})`);
  } catch (error) {
    console.log(`ERROR ${evaluation.name} (${error.status ?? error.name})`);
  } finally {
    const seconds = (performance.now() - began) / 1000;
    totalSeconds += seconds;
    console.log(`      ${seconds.toFixed(1)}s`);
  }
}
console.log(`${passed}/${cases.length} matched expectations, ${(totalSeconds / cases.length).toFixed(1)}s mean response`);
process.exitCode = passed === cases.length ? 0 : 1;
