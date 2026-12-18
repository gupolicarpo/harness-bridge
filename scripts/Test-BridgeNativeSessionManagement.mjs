import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { mkdir, mkdtemp, readdir, realpath, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import test from 'node:test';
import { nativeHistory } from '../app/Native History.mjs';

async function fixture(t) {
  const tmp = await realpath(tmpdir());
  const directory = await mkdtemp(join(tmp, 'bridge-session-test-'));
  t.after(async () => {
    assert.equal(dirname(await realpath(directory)), tmp);
    await rm(directory, { recursive: true, force: true });
  });
  return directory;
}

test('Codex session actions use native RPCs and reject Bridge-owned sessions', async t => {
  const directory = await fixture(t);
  const id = randomUUID();
  const request = { agent: 'codex', id, directory };
  for (const operation of ['archive', 'unarchive', 'delete']) {
    const codex = async (method, params) => {
      assert.equal(method, `thread/${operation}`);
      assert.deepEqual(params, { threadId: id });
      return {};
    };
    assert.deepEqual(await nativeHistory({ ...request, action: `native-${operation}` }, codex), { session: id, operation });
  }
  await writeFile(join(directory, 'sala.sessions.json'), JSON.stringify({ codex: { id } }));
  await assert.rejects(nativeHistory({ ...request, action: 'native-delete' }, async () => {
    assert.fail('The native delete request must never be sent for Bridge-owned session IDs.');
  }), /pela sala do Bridge/);
});

test('Claude archives, restores and deletes a local session within an isolated config', async t => {
  const directory = await fixture(t);
  const config = join(directory, 'claude-config');
  const project = join(config, 'projects', directory.replace(/[^A-Za-z0-9]/g, '-'));
  const previous = process.env.CLAUDE_CONFIG_DIR;
  process.env.CLAUDE_CONFIG_DIR = config;
  t.after(() => {
    if (previous === undefined) delete process.env.CLAUDE_CONFIG_DIR;
    else process.env.CLAUDE_CONFIG_DIR = previous;
  });
  await mkdir(project, { recursive: true });
  const id = randomUUID();
  const transcript = `${id}.jsonl`;
  await writeFile(join(project, transcript), JSON.stringify({
    type: 'user', uuid: randomUUID(), sessionId: id, parentUuid: null,
    timestamp: new Date().toISOString(), cwd: directory, message: { role: 'user', content: 'Fixture' },
  }) + '\n');
  const request = { agent: 'claude', id, directory };
  const list = async archived => (await nativeHistory({ ...request, action: 'native-list', archived })).sessions.map(session => session.id);
  assert.deepEqual(await list(false), [id]);
  await nativeHistory({ ...request, action: 'native-archive' });
  assert.deepEqual(await list(false), []);
  assert.deepEqual(await list(true), [id]);
  await nativeHistory({ ...request, action: 'native-unarchive' });
  assert.deepEqual(await list(false), [id]);
  assert.deepEqual(await list(true), []);
  await nativeHistory({ ...request, action: 'native-delete' });
  assert.deepEqual(await list(false), []);
  assert.ok(!(await readdir(project)).includes(transcript));
});
