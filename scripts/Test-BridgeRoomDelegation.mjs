import assert from 'node:assert/strict';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js';
import { roomDelegation } from '../app/Bridge Room Delegation.mjs';
import { startRoomHistory } from '../app/Bridge Room History.mjs';

const providers = ['claude', 'codex', 'gemini', 'qwen', 'deepseek'];
const models = Object.fromEntries(providers.map(agent => [agent, { model: agent + '-test', effort: 'low', label: agent }]));
const requests = [];
const frames = [];
const stop = new AbortController();
let notifyRunning;
const running = new Promise(resolve => { notifyRunning = resolve; });
const delegates = roomDelegation({
  models, parent: 'original', depth: 0, budget: { remaining: 8 }, cwd: '/fixture', projectMode: true,
  canEdit: false, native: false, permissionProfile: 'read-only', directory: '/state', signal: stop.signal,
}, {
  modelId: /^[\w-]+$/,
  approve: async (_tool, { task }) => task !== 'decline',
  ask: async request => {
    requests.push(request);
    if (request.transcript[0].content === 'wait') {
      notifyRunning();
      await new Promise((_, reject) => {
        request.signal.addEventListener('abort', () => reject(new Error('aborted')), { once: true });
      });
    }
    return { reply: request.agent + ' result' };
  },
  emit: frame => frames.push(frame),
});
const server = await startRoomHistory([], delegates.register);
const client = new Client({ name: 'bridge-delegation-test', version: '1' });
await client.connect(new StreamableHTTPClientTransport(new URL(server.url)));
async function call(name, args) {
  const result = await client.callTool({ name, arguments: args });
  assert.equal(Boolean(result.isError), false, JSON.stringify(result));
  return JSON.parse(result.content[0].text);
}
try {
  assert.deepEqual((await client.listTools()).tools.map(tool => tool.name),
    ['delegate_task', 'cancel_delegation', 'delegation_status']);
  const jobs = await Promise.all(providers.map(agent => call('delegate_task', { agent, task: 'inspect fixture' })));
  for (const [index, job] of jobs.entries()) {
    const agent = providers[index];
    assert.deepEqual(await call('delegation_status', { id: job.id, wait: true }),
      { id: job.id, status: 'completed', result: agent + ' result' });
    assert.equal(frames.find(frame => frame.id === job.id && frame.kind === 'delegation-start').parent, 'original');
    assert.equal(frames.find(frame => frame.id === job.id && frame.kind === 'delegation-result').reply, agent + ' result');
    const request = requests.find(entry => entry.agent === agent);
    assert.equal(request.model, models[agent].model);
    assert.equal(request.effort, 'low');
    assert.equal(request.permissionProfile, 'read-only');
    assert.equal(request.nativeTools, false);
    assert.deepEqual(request.transcript, [{ role: 'user', content: 'inspect fixture' }]);
    assert.equal(request.delegation.parent, job.id);
  }
  assert.equal((await call('delegate_task', { agent: 'codex', task: 'change', access: 'edit' })).status, 'edit_unavailable');
  const refused = await call('delegate_task', { agent: 'claude', task: 'decline' });
  assert.equal((await call('delegation_status', { id: refused.id, wait: true })).status, 'declined');
  assert.equal(frames.some(frame => frame.id === refused.id), false);
  const cancelled = await call('delegate_task', { agent: 'codex', task: 'wait' });
  await running;
  stop.abort();
  assert.equal((await call('delegation_status', { id: cancelled.id, wait: true })).status, 'cancelled');
  assert.equal(frames.find(frame => frame.id === cancelled.id && frame.kind === 'delegation-result').cancelled, true);
  console.log('PASS five delegation routes, child results, permission ceiling, refusal, and cancellation');
} finally {
  stop.abort();
  await delegates.finish();
  await client.close();
  server.close();
}
