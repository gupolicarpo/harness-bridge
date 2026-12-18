import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { link, copyFile, lstat, mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const repo = resolve(fileURLToPath(new URL('../', import.meta.url)));
const runner = join(repo, 'app', 'Concord Room.mjs');

async function fixture(t) {
  const root = await mkdtemp(join(repo, 'specialist-check-'));
  t.after(async () => {
    const target = resolve(root);
    if (dirname(target) === repo && (await lstat(target)).isDirectory()) await rm(target, { recursive: true, force: true });
  });
  return root;
}

function request(root, fields, extraEnv) {
  const result = spawnSync(process.execPath, [runner], {
    input: JSON.stringify({ directory: root, question: 'Synthetic question', ...fields }) + '\n',
    encoding: 'utf8',
    env: { ...process.env, APPDATA: root, LOCALAPPDATA: root, ...extraEnv },
    timeout: 15_000,
  });
  assert.ifError(result.error);
  return JSON.parse(result.stdout.trim());
}

test('DeepSeek specialists send text through the account harness and require web tool evidence', async t => {
  const root = await fixture(t);
  const cli = join(root, 'npm', 'node_modules', '@deepseek-ai', 'dsh', 'lib', 'bin.js');
  await mkdir(dirname(cli), { recursive: true });
  await writeFile(cli, String.raw`
const assert = require('node:assert/strict');
const lines = require('node:readline').createInterface({ input: process.stdin });
const send = value => console.log(JSON.stringify({ jsonrpc: '2.0', ...value }));
const value = JSON.stringify(['deepseek-account', 'deepseek-flash']);
const model = { category: 'model', id: 'model', options: [{ group: 'deepseek-account', options: [{ value }] }] };
const effort = { category: 'thought_level', id: 'thought_level', options: [{ value: 'high' }] };
const update = data => send({ method: 'session/update', params: { sessionId: 'fixture', update: data } });
let selectedModel, selectedEffort;
lines.on('line', line => {
  const { id, method, params } = JSON.parse(line);
  let result = {};
  if (method === 'session/new') {
    assert.deepEqual(params.mcpServers, []);
    assert.equal(process.env.DSH_PERMISSION_MODE, 'read-only');
    result = { sessionId: 'fixture', configOptions: [model, effort] };
  }
  if (method === 'session/set_config_option') {
    if (params.configId === 'model') selectedModel = params.value;
    if (params.configId === 'thought_level') selectedEffort = params.value;
    result = { configOptions: [model, effort] };
  }
  if (method === 'session/prompt') {
    assert.equal(selectedModel, value);
    assert.equal(selectedEffort, 'high');
    assert.match(params.prompt[0].text, /Synthetic question/);
    if (process.env.BRIDGE_TEST_WEB === 'yes') {
      update({ sessionUpdate: 'tool_call', title: 'web_search', toolCallId: 'web-1' });
      update({ sessionUpdate: 'tool_call_update', toolCallId: 'web-1', status: 'completed', content: [{ type: 'content', content: { type: 'text', text: 'https://example.com/source' } }] });
    }
    update({ sessionUpdate: 'agent_message_chunk', content: { type: 'text', text: 'Fixture reply https://example.com/source' } });
    result = { stopReason: 'end_turn' };
  }
  send({ id, result });
});
`);
  const selection = { harness: 'deepseek', model: 'deepseek-flash', effort: 'high' };
  for (const action of ['email-compose', 'report-summary', 'discord-answer']) {
    const result = request(root, { ...selection, action, request: 'Synthetic Discord request' });
    assert.ok(result.reply, result.error);
    assert.match(result.reply, /Fixture reply/);
  }
  const web = { ...selection, action: 'web-research' };
  assert.match(request(root, web, { BRIDGE_TEST_WEB: 'no' }).error, /pesquisa web verificável/);
  assert.match(request(root, web, { BRIDGE_TEST_WEB: 'yes' }).reply, /example.com/);
});

test('Qwen specialists send the selected model with tools and recording disabled', async t => {
  const root = await fixture(t);
  const runtime = join(root, 'Qwen Code Desktop', 'runtime', 'qwen-code');
  const executable = join(runtime, 'node', 'node.exe');
  const cli = join(runtime, 'lib', 'cli-entry.js');
  await Promise.all([mkdir(dirname(executable), { recursive: true }), mkdir(dirname(cli), { recursive: true })]);
  try { await link(resolve(process.execPath), executable); }
  catch { await copyFile(process.execPath, executable); }
  await writeFile(cli, String.raw`
const assert = require('node:assert/strict');
const args = process.argv.slice(2);
assert.equal(args[args.indexOf('--max-tool-calls') + 1], '0');
assert.equal(args[args.indexOf('--model') + 1], 'qwen4-max');
assert.ok(args.includes('--chat-recording=false'));
let input = '';
process.stdin.setEncoding('utf8').on('data', chunk => { input += chunk; }).on('end', () => {
  assert.match(input, /Synthetic question/);
  console.log(JSON.stringify([{ type: 'result', subtype: 'success', result: 'Fixture Qwen reply' }]));
});
`);
  const selection = { harness: 'qwen', model: 'qwen4-max' };
  const report = request(root, { ...selection, action: 'report-summary' });
  assert.equal(report.reply, 'Fixture Qwen reply', report.error);
  assert.match(request(root, { ...selection, action: 'web-research' }).error, /harness, modelo e esforço válidos/);
});
