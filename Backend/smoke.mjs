// One real, small request with synthetic tasks. Never prints credentials or provider bodies.
import { generatePlan, validateContext, PlanningError } from './planner.mjs';

const now = new Date();
const currentDay = now.toISOString().slice(0, 10);
const tomorrow = new Date(now);
tomorrow.setUTCDate(tomorrow.getUTCDate() + 1);
const context = validateContext({ day: tomorrow.toISOString().slice(0, 10), currentDay, timeZone: 'UTC',
  earliestStartMinute: 0, prompt: 'Tomorrow I have class from 2 to 4 PM. Plan one hour of Python and 30 minutes of groceries. Keep the evening after 6 PM free.',
  existingItems: [{ id: 'synthetic', title: 'Existing appointment', startMinute: 720, durationMinutes: 60, isCompleted: false }],
}, now);

try {
  const existingBefore = JSON.stringify(context.existingItems);
  const plan = await generatePlan(context, { apiKey: process.env.OPENAI_API_KEY,
    model: process.env.OPENAI_MODEL, signal: AbortSignal.timeout(55_000) });
  if (!plan.items.length) throw new Error('No tasks returned');
  const hasFixedClass = plan.items.some(item => item.startMinute === 840 && item.durationMinutes === 120);
  const eveningFree = plan.items.every(item => item.startMinute === null || item.startMinute + item.durationMinutes <= 1080);
  if (!hasFixedClass || !eveningFree) throw new PlanningError(502, 'The proposal did not honor the synthetic request.');
  console.log(JSON.stringify({ success: true, itemCount: plan.items.length,
    hasFixedClass, eveningFree,
    existingAppointmentPreserved: JSON.stringify(context.existingItems) === existingBefore }));
} catch (error) {
  console.log(JSON.stringify({ success: false, status: error.status ?? null,
    providerStatus: error.providerStatus ?? null, providerCode: error.providerCode ?? null,
    reason: error instanceof PlanningError ? error.message : 'Could not complete the API request.' }));
  process.exitCode = 1;
}
