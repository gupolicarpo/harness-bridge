import { spawn } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const packagePath = resolve(here, '..', 'node_modules', '@concord-ai', 'concord-mcp', 'dist');
const cli = join(packagePath, 'cli', 'index.js');
const operator = 'local-ui:operator';

function command(cwd, args, data, acceptedCodes = [0]) {
  const env = {
    ...process.env,
    CONCORD_REPO_ROOT: cwd,
    CONCORD_TELEMETRY_DISABLED: '1',
    CONCORD_NO_UPDATE_CHECK: '1',
  };
  return new Promise((resolve, reject) => {
    const process = spawn(globalThis.process.execPath, [cli, ...args], { cwd, env, windowsHide: true });
    const timer = setTimeout(() => process.kill(), 20_000);
    let stdout = '';
    let stderr = '';
    process.stdout.setEncoding('utf8').on('data', chunk => { stdout += chunk; });
    process.stderr.setEncoding('utf8').on('data', chunk => { stderr += chunk; });
    process.stdin.on('error', () => {});
    process.on('error', error => { clearTimeout(timer); reject(error); });
    process.on('close', (code, signal) => {
      clearTimeout(timer);
      if (acceptedCodes.includes(code)) { resolve(stdout.trim()); return; }
      if (signal) { reject(new Error('O Concord demorou para responder.')); return; }
      let detail;
      try { detail = JSON.parse(stdout).error; } catch {}
      reject(new Error(detail || stderr.trim() || stdout.trim() || 'O Concord não concluiu a operação.'));
    });
    process.stdin.end(data === undefined ? undefined : JSON.stringify(data), 'utf8');
  });
}

async function workspaceSnapshot(cwd) {
  const [snapshot, status, messages] = await Promise.all([
    readFile(join(cwd, '.concord', 'WORK_STATE.json'), 'utf8')
      .then(JSON.parse).catch(error => {
        if (error.code === 'ENOENT') return { tasks: [], presence: [] };
        throw error;
      }),
    command(cwd, ['work', 'inspect', '--agent', operator]).then(JSON.parse),
    command(cwd, ['messages', '--json', '--limit', '150']).then(JSON.parse),
  ]);
  const roster = new Map(snapshot.presence.map(agent => [agent.agent_id, { kind: agent.kind }]));
  for (const agent of status.presence ?? []) roster.set(agent.agentId, { kind: agent.kind });
  for (const agent of status.communications ?? []) {
    roster.set(agent.agentId, { ...roster.get(agent.agentId), promptable: agent.promptable });
  }
  roster.delete(operator);
  return {
    agents: [...roster].map(([id, agent]) => ({ id, ...agent })),
    tasks: snapshot.tasks,
    overlaps: status.overlaps,
    review: status.review_ready,
    stale: status.stale_claims,
    messages,
  };
}

const taskActions = new Set(['start', 'inspect', 'update', 'transfer', 'finish']);
const reports = {
  status: ['status'],
  doctor: ['doctor'],
  adapters: ['adapters', 'status'],
  export: ['export'],
};

async function operate({ workspace, action, payload }) {
  const cwd = resolve(workspace);
  const { linkedMachine } = await import(pathToFileURL(join(packagePath, 'cloud', 'target.js')));
  if (linkedMachine(process.env)) {
    throw new Error('O Concord deste computador está vinculado ao Cloud. Desvincule-o antes de usar o painel local.');
  }
  if (action === 'setup') {
    return { text: await command(cwd, ['setup', '--no-mcp', '--no-adapters', '--no-auto-adapters']) };
  }
  try { await readFile(join(cwd, '.concord', 'WORK_STATE.json'), 'utf8'); }
  catch (error) {
    if (error.code === 'ENOENT') {
      throw new Error('Esta pasta ainda não tem um projeto Concord local. Use Preparar pasta.');
    }
    throw error;
  }
  if (action === 'snapshot') return workspaceSnapshot(cwd);
  if (action === 'thread') {
    const messages = await command(cwd, ['messages', '--json', '--thread', payload.message_id]).then(JSON.parse);
    return { data: { scope: 'thread', messages } };
  }
  if (action === 'search') {
    const [context, recent] = await Promise.all([
      command(cwd, ['work', 'inspect', '--agent', operator, '--json', '-'], { query: payload.query, limit: 30 }).then(JSON.parse),
      command(cwd, ['messages', '--json', '--limit', '150']).then(JSON.parse),
    ]);
    const query = payload.query.toLocaleLowerCase();
    return { data: {
      scope: 'search',
      results: (context.results ?? []).filter(entry => !entry.message_id),
      messages: recent.filter(entry => entry.content.toLocaleLowerCase().includes(query)).slice(-30),
    } };
  }
  if (taskActions.has(action)) {
    const data = action === 'start' ? { ...payload, kind: 'local-ui' } : payload;
    const output = await command(cwd, ['work', action, '--agent', operator, '--json', '-'], data);
    return { data: JSON.parse(output) };
  }
  if (Object.hasOwn(reports, action)) return { text: await command(cwd, reports[action]) };
  if (action === 'handoff' || action === 'review-packet') {
    return { text: await command(cwd, [action, '--', payload.task_id]) };
  }
  if (action === 'check') {
    return { text: await command(cwd, ['check', '--', ...payload.files], undefined, [0, 1]) };
  }
  throw new Error('Operação do Concord desconhecida.');
}

try {
  process.stdin.setEncoding('utf8');
  let input = '';
  for await (const chunk of process.stdin) input += chunk;
  process.stdout.write(JSON.stringify(await operate(JSON.parse(input))));
} catch (error) {
  process.stdout.write(JSON.stringify({ error: error.message }));
  process.exitCode = 1;
}
