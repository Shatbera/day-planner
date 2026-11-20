// Uses synthetic tasks only. Preview access comes from the private local environment.
const base = new URL(process.argv[2] ?? '');
if (base.protocol !== 'https:') throw new Error('Use the hosted HTTPS address.');
const endpoint = new URL('/v1/plan', base);
const token = process.env.PLANNER_ACCESS_TOKEN;
if (!token) throw new Error('The local preview credential is missing.');
const clock = new Date();
const day = new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Paris', year: 'numeric', month: '2-digit', day: '2-digit' }).format(clock);
const tomorrow = new Date(`${day}T12:00:00Z`);
tomorrow.setUTCDate(tomorrow.getUTCDate() + 1);
const input = {
  day: tomorrow.toISOString().slice(0, 10), currentDay: day, timeZone: 'Europe/Paris', earliestStartMinute: 0,
  prompt: 'Tomorrow I have class from 2 to 4 PM. Please plan one hour of Python and 30 minutes of groceries. Keep the evening after 6 PM free.',
  existingItems: [{ id: 'synthetic', title: 'Existing appointment', startMinute: 720, durationMinutes: 60, isCompleted: false }],
};

try {
  const response = await fetch(endpoint, { method: 'POST', redirect: 'error', signal: AbortSignal.timeout(60_000),
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` }, body: JSON.stringify(input) });
  if (response.status !== 200) {
    console.log(JSON.stringify({ success: false, status: response.status }));
    process.exitCode = 1;
  } else {
    const proposal = await response.json();
    const items = Array.isArray(proposal.items) ? proposal.items : [];
    const checks = {
      fixedClass: items.some(i => i.startMinute === 840 && i.durationMinutes === 120),
      python: items.some(i => /python/i.test(i.title) && i.durationMinutes === 60),
      groceries: items.some(i => /grocer/i.test(i.title) && i.durationMinutes === 30),
      eveningFree: items.every(i => i.startMinute === null || i.startMinute + i.durationMinutes <= 1080),
    };
    const success = Object.values(checks).every(Boolean);
    console.log(JSON.stringify({ success, checks,
      syntheticItems: items.map(i => ({ title: i.title, startMinute: i.startMinute, durationMinutes: i.durationMinutes })) }));
    if (!success) process.exitCode = 1;
  }
} catch {
  console.log(JSON.stringify({ success: false, reason: 'The hosted request could not be completed.' }));
  process.exitCode = 1;
}
