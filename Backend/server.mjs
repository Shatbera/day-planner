import { createServer } from 'node:http';
import { fileURLToPath } from 'node:url';
import { resolve } from 'node:path';
import { timingSafeEqual } from 'node:crypto';
import { PlanningError, generatePlan, validateContext } from './planner.mjs';
import { generateAdjustment } from './planning-adjustment.mjs';
import { generateReplan } from './planning-replan.mjs';

export function createPlanningServer({ apiKey, model, accessToken,
                                       generate = generatePlan, adjust = generateAdjustment, replan = generateReplan,
                                       now = () => new Date() }) {
  let active = 0;
  let recent = [];
  let daily = [];
  return createServer(async (request, response) => {
    response.setHeader('Content-Type', 'application/json');
    response.setHeader('Cache-Control', 'no-store');
    response.setHeader('X-Content-Type-Options', 'nosniff');
    const send = (status, value) => { response.writeHead(status); response.end(JSON.stringify(value)); };
    if (request.url === '/health' && request.method === 'GET') return send(200, { status: 'ok' });
    const isReplan = request.url === '/v1/replan';
    if (request.url !== '/v1/plan' && !isReplan) return send(404, { error: 'Not found.' });
    if (request.method !== 'POST') return send(405, { error: 'Use POST.' });
    if (accessToken) {
      const supplied = Buffer.from(request.headers.authorization?.replace(/^Bearer /i, '') ?? '');
      const expected = Buffer.from(accessToken);
      if (supplied.length !== expected.length || !timingSafeEqual(supplied, expected)) {
        return send(401, { error: 'Preview access is required.' });
      }
    }
    // The development server is loopback-only, with no browser/CORS access.
    if (request.headers.origin || request.headers['content-type']?.split(';')[0] !== 'application/json') {
      return send(403, { error: 'Use the planner app.' });
    }
    const timestamp = Date.now();
    recent = recent.filter(t => timestamp - t < 60_000);
    daily = daily.filter(t => timestamp - t < 86_400_000);
    if (recent.length >= 6 || daily.length >= 100 || active >= 2) {
      response.setHeader('Retry-After', '60');
      return send(429, { error: 'Please try again in a minute.' });
    }
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 55_000);
    response.on('close', () => { if (!response.writableEnded) controller.abort(); });
    let counted = false;
    try {
      const chunks = [];
      let length = 0;
      for await (const chunk of request) {
        length += chunk.length;
        if (length > 64_000) throw new PlanningError(413, 'The request is too long.');
        chunks.push(chunk);
      }
      let body;
      try { body = JSON.parse(Buffer.concat(chunks).toString('utf8')); }
      catch { throw new PlanningError(422, 'Send a valid planning request.'); }
      const context = validateContext(isReplan ? body?.context : body, now(), { forReplan: isReplan });
      recent.push(timestamp); daily.push(timestamp); active++; counted = true;
      const plan = isReplan ? replan : context.adjustment === undefined ? generate : adjust;
      const options = isReplan ? { fixedItemIDs: body.fixedItemIDs, allowsCalendarEdits: body.allowsCalendarEdits === true,
        routineSummary: body.routineSummary } : {};
      const proposal = await plan(context, { apiKey, model, signal: controller.signal, ...options });
      if (!controller.signal.aborted) {
        if (isReplan && proposal === null) response.writeHead(204).end();
        else send(200, proposal);
      }
      else if (!response.destroyed) send(504, { error: 'Planning timed out. Please try again.' });
    } catch (error) {
      if (!response.destroyed) send(error instanceof PlanningError ? error.status : 503,
        { error: error instanceof PlanningError ? error.message : 'Planning is unavailable. Try again shortly.' });
    } finally {
      clearTimeout(timer);
      if (counted) active--;
    }
  });
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const hosted = process.env.NODE_ENV === 'production' || Boolean(process.env.PORT);
  const accessToken = process.env.PLANNER_ACCESS_TOKEN;
  const port = Number(process.env.PORT ?? 8787);
  if (!process.env.OPENAI_API_KEY?.startsWith('sk-')) {
    process.stderr.write('Set the server-side OPENAI_API_KEY secret.\n');
    process.exitCode = 1;
  } else if (!Number.isInteger(port) || port < 1 || port > 65535) {
    process.stderr.write('Set PORT to a valid listening port.\n');
    process.exitCode = 1;
  } else if (hosted && (!accessToken || !/^[A-Za-z0-9_-]{32,256}$/.test(accessToken))) {
    process.stderr.write('Hosted mode requires a strong PLANNER_ACCESS_TOKEN secret.\n');
    process.exitCode = 1;
  } else {
    const server = createPlanningServer({ apiKey: process.env.OPENAI_API_KEY, model: process.env.OPENAI_MODEL, accessToken });
    server.headersTimeout = 10_000;
    server.requestTimeout = 60_000;
    server.listen(port, hosted ? '0.0.0.0' : '127.0.0.1', () => {
      process.stdout.write(hosted ? 'Day Planner private preview backend ready.\n'
        : `Day Planner development backend: http://localhost:${port} (simulator only)\n`);
    });
    for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => server.close());
  }
}
