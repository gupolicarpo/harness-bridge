import assert from 'node:assert/strict';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js';
import { startRoomHistory } from '../app/Bridge Room History.mjs';
import { deepSeekHistoryServers } from '../app/DeepSeek Room.mjs';
import { prepareSharedMcpProxy, sharedMcpAuth, startSharedMcpProxy } from '../app/Bridge MCP OAuth.mjs';
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { addQwenMcp, claudeMcpCatalog, geminiMcpCatalog, nativeMcpRegistration, qwenMcpCatalog,
  reuseNativeMcps, roomExtensions, toggleClaudeMcp, toggleQwenMcp } from '../app/Room Extensions.mjs';

const root = await mkdtemp(join(tmpdir(), 'bridge-mcp-'));
const endpoint = 'https://example.invalid/mcp';
const config = { url: endpoint, autoApprove: ['issue_read'] };
const imported = { servers: { bridge_github: config }, blocked: [], skills: [] };
const native = { name: 'github-native', enabled: true, config: { url: endpoint } };

try {
  const room = await startRoomHistory([
    { role: 'user', content: 'Decisão: uso a conta original', attachments: [{ path: 'PRIVATE_ATTACHMENT' }] },
    ...Array.from({ length: 7 }, (_, index) => ({ role: 'claude', content: `comparação ${index}` })),
    { role: 'mail', content: 'PRIVATE_EMAIL' },
  ]);
  assert.deepEqual(deepSeekHistoryServers({}, room.url), []);
  assert.deepEqual(deepSeekHistoryServers({ mcpCapabilities: { http: true } }, room.url), [
    { type: 'http', name: 'bridge_room_history', url: room.url, headers: [] },
  ]);
  const otherRoom = await startRoomHistory([{ role: 'user', content: 'OTHER_ROOM_SECRET' }]);
  const client = new Client({ name: 'bridge-history-test', version: '1.0.0' });
  try {
    await client.connect(new StreamableHTTPClientTransport(new URL(room.url)));
    const toolList = await client.listTools();
    assert.deepEqual(toolList.tools.map(tool => tool.name), ['search_history']);
    async function lookup(args) {
      const result = await client.callTool({ name: 'search_history', arguments: args });
      assert.notEqual(result.isError, true);
      return JSON.parse(result.content[0].text);
    }
    const decision = await lookup({ query: 'DECISAO' });
    assert.equal(decision.matches[0].excerpt, 'Decisão: uso a conta original');
    for (const query of ['PRIVATE_ATTACHMENT', 'PRIVATE_EMAIL', 'OTHER_ROOM_SECRET']) {
      assert.deepEqual((await lookup({ query })).matches, []);
    }
    const first = await lookup({ query: 'comparacao' });
    assert.equal(first.matches.length, 5);
    assert.deepEqual((await lookup({ query: 'comparacao', before: first.nextBefore })).matches.map(match => match.number), [3, 2]);
    assert.equal((await fetch(new URL('/wrong', room.url), { method: 'POST' })).status, 404);
    assert.equal((await fetch(room.url, { method: 'POST', headers: { Origin: 'https://other.invalid' } })).status, 404);
  } finally {
    await client.close();
    room.close();
    otherRoom.close();
  }
  assert.deepEqual(reuseNativeMcps(imported, [native]).servers, {});
  assert.deepEqual(reuseNativeMcps(imported, [native]).reused, ['github-native']);
  assert.deepEqual(reuseNativeMcps(imported, [{ ...native, enabled: false }]).reused, []);
  assert.throws(() => reuseNativeMcps(imported, [native, { ...native, name: 'personal' }]), /conflitante/);
  assert.throws(() => reuseNativeMcps(imported, [
    { ...native, config: { url: endpoint, headers: { Authorization: 'different-account' } } },
  ]), /autenticação/);
  assert.throws(() => reuseNativeMcps(imported, [
    { name: 'github', enabled: true, config: { url: 'https://other.invalid/mcp' } },
  ]), /conflitante/);
  assert.deepEqual(reuseNativeMcps(imported, []).servers, imported.servers);
  assert.deepEqual(reuseNativeMcps({ ...imported, servers: {}, blocked: ['bridge_github'] }, [
    { ...native, name: 'bridge_github' },
  ]).blocked, []);
  const local = { command: 'npx', args: ['test-mcp'], env: { PROFILE: 'a' }, autoApprove: [] };
  assert.deepEqual(reuseNativeMcps({ ...imported, servers: { bridge_stdio: local } }, [
    { name: 'stdio-native', enabled: true, config: { command: 'npx', args: ['test-mcp'], env: { PROFILE: 'a' } } },
  ]).servers, {});
  const workspace = join(root, 'workspace');
  const global = join(root, '.gemini', 'config', 'mcp_config.json');
  const project = join(workspace, '.agents', 'mcp_config.json');
  async function save(file, data) {
    await mkdir(dirname(file), { recursive: true });
    await writeFile(file, JSON.stringify(data));
  }
  await save(global, { mcpServers: { github: { serverUrl: endpoint } } });
  await save(project, { mcpServers: { github: { serverUrl: endpoint, disabled: true } } });
  const gemini = await geminiMcpCatalog(workspace, root);
  assert.deepEqual(gemini.map(x => [x.name, x.scope, x.enabled]), [['github', 'project', false]]);
  assert.deepEqual(reuseNativeMcps(imported, gemini).servers, {});
  await save(join(root, '.claude.json'), { mcpServers: { original: { url: endpoint } } });
  await save(join(workspace, '.mcp.json'), { mcpServers: { project: { url: 'https://project.invalid/mcp' } } });
  const claude = await claudeMcpCatalog(workspace, root, {});
  assert.deepEqual(claude.map(x => [x.name, x.scope]), [['original', 'user'], ['project', 'project']]);
  assert.deepEqual(reuseNativeMcps(imported, claude).reused, ['original']);
  await save(join(root, '.qwen', 'settings.json'), { mcpServers: { github: { httpUrl: endpoint } } });
  await save(join(workspace, '.qwen', 'settings.json'), { mcpServers: { github: { httpUrl: 'https://project.invalid/mcp' } } });
  const qwen = await qwenMcpCatalog(workspace, root);
  assert.deepEqual(qwen.map(x => [x.name, x.scope]), [['github', 'project'], ['project', 'project']]);
  assert.equal(nativeMcpRegistration(claude, 'another-name', endpoint).name, 'original');
  assert.throws(() => nativeMcpRegistration(claude, 'original', 'https://other.invalid/mcp'), /Já existe/);
  await toggleClaudeMcp(workspace, 'original', false, root, {});
  const disabledClaude = await claudeMcpCatalog(workspace, root, {});
  assert.equal(disabledClaude.find(x => x.name === 'original').enabled, false);
  const optedIn = await roomExtensions([{ name: 'shared', kind: 'mcp', url: endpoint, enabled: true }]);
  assert.deepEqual(reuseNativeMcps(optedIn, disabledClaude).servers, optedIn.servers);
  assert.deepEqual(reuseNativeMcps(optedIn, disabledClaude).reused, []);
  const settingsFile = join(workspace, '.claude', 'settings.local.json');
  await save(settingsFile, { permissions: { deny: ['mcp__original__*'] } });
  assert.deepEqual(reuseNativeMcps(optedIn, await claudeMcpCatalog(workspace, root, {})).servers, {});
  await save(settingsFile, {});
  assert.equal((await claudeMcpCatalog(root, root, {})).find(x => x.name === 'original').enabled, true);
  await toggleClaudeMcp(workspace, 'original', true, root, {});
  assert.equal((await claudeMcpCatalog(workspace, root, {})).find(x => x.name === 'original').enabled, true);
  await toggleQwenMcp(workspace, 'github', 'project', false, root, {});
  assert.equal((await qwenMcpCatalog(workspace, root, {})).find(x => x.name === 'github').enabled, false);
  await toggleQwenMcp(workspace, 'github', 'project', true, root, {});
  assert.equal((await qwenMcpCatalog(workspace, root, {})).find(x => x.name === 'github').enabled, true);
  const addedUrl = 'https://new.invalid/mcp';
  assert.equal(await addQwenMcp(workspace, 'new-mcp', addedUrl, root, {}), null);
  assert.equal((await addQwenMcp(workspace, 'second-name', addedUrl, root, {})).name, 'new-mcp');
  assert.equal((await qwenMcpCatalog(workspace, root, {})).filter(x => x.config.httpUrl === addedUrl).length, 1);
  await save(join(root, '.qwen', 'settings.json'), { mcp: { excluded: ['git*'] } });
  await assert.rejects(() => toggleQwenMcp(workspace, 'github', 'project', true, root, {}), /outro escopo/);
  const source = join(root, 'bridge.json');
  await save(source, { mcpServers: { a: { url: endpoint }, b: { url: endpoint } } });
  const inline = { name: 'shared', kind: 'mcp', url: endpoint, enabled: true };
  const shared = await roomExtensions([inline]);
  const authenticated = { ...native, config: { url: endpoint, bearer_token_env_var: 'NATIVE_TOKEN' } };
  assert.deepEqual(reuseNativeMcps(shared, [authenticated]).servers, {});
  assert.deepEqual(reuseNativeMcps(shared, [authenticated]).reused, ['github-native']);
  assert.deepEqual(reuseNativeMcps(shared, [{ ...authenticated, enabled: false }]).servers, {});
  const localOff = { ...authenticated, enabled: false, personallyDisabled: true };
  assert.deepEqual(reuseNativeMcps(shared, [localOff]).servers, shared.servers);
  assert.deepEqual(reuseNativeMcps(shared, [{ ...localOff, name: 'bridge_shared' }]).servers, {});
  assert.deepEqual(reuseNativeMcps(shared, []).servers, { bridge_shared: { url: endpoint, autoApprove: [] } });
  assert.deepEqual((await roomExtensions([{ ...inline, enabled: false }])).blocked, ['bridge_shared']);
  await assert.rejects(() => roomExtensions([{ ...inline, url: endpoint + '?token=invalid' }]), /sem credenciais/);
  await assert.rejects(() => roomExtensions([inline, { name: 'a', kind: 'mcp', path: source, enabled: true }]), /mesmo destino/);
  await assert.rejects(() => roomExtensions(['a', 'b'].map(name => (
    { name, kind: 'mcp', path: source, enabled: true }
  ))), /mesmo destino/);
  const routed = [];
  const path = '/mcp/private-fixture';
  const proxy = await startSharedMcpProxy(new Map([[path, {
    endpoint,
    token: async rejected => rejected ? 'renewed-test-token' : 'shared-test-token',
  }]]), async (url, options) => {
    routed.push({ url, token: options.headers.get('authorization'), session: options.headers.get('mcp-session-id') });
    return routed.length === 1 ? new Response(null, { status: 401 })
      : new Response('{"jsonrpc":"2.0","id":1,"result":{}}', { headers: {
        'content-type': 'application/json', 'mcp-session-id': 'upstream-session',
      } });
  });
  try {
    assert.equal((await fetch(proxy.origin + '/guess')).status, 404);
    assert.equal((await fetch(proxy.origin + path, { headers: { origin: 'https://other.invalid' } })).status, 404);
    const result = await fetch(proxy.origin + path, { method: 'POST', headers: {
      'content-type': 'application/json', 'mcp-session-id': 'client-session', authorization: 'Bearer ignore-this',
    }, body: '{}' });
    assert.equal(result.status, 200);
    assert.equal(result.headers.get('mcp-session-id'), 'upstream-session');
    assert.deepEqual(await result.json(), { jsonrpc: '2.0', id: 1, result: {} });
    assert.deepEqual(routed.map(call => call.token), ['Bearer shared-test-token', 'Bearer renewed-test-token']);
    assert.ok(routed.every(call => call.url === endpoint && call.session === 'client-session'));
  } finally { proxy.close(); }
  if (process.platform === 'win32') {
    const service = 'https://oauth-fixture.invalid';
    const url = service + '/mcp';
    let tokenExchanges = 0;
    const fetchImpl = async (target, options) => {
      const { pathname } = new URL(target);
      if (pathname.startsWith('/.well-known/oauth-protected-resource')) {
        return Response.json({ resource: url, authorization_servers: [service] });
      }
      if (pathname === '/.well-known/oauth-authorization-server') {
        return Response.json({ issuer: service, authorization_endpoint: service + '/authorize',
          token_endpoint: service + '/token', registration_endpoint: service + '/register',
          response_types_supported: ['code'], code_challenge_methods_supported: ['S256'],
          token_endpoint_auth_methods_supported: ['none'] });
      }
      if (pathname === '/register') return Response.json({ ...JSON.parse(options.body), client_id: 'fixture-client' }, { status: 201 });
      if (pathname === '/token') {
        tokenExchanges++;
        return Response.json({ access_token: 'fixture-token', token_type: 'Bearer', expires_in: 3600 });
      }
      return new Response(null, { status: 404 });
    };
    const browser = async page => {
      assert.equal(page.origin, service);
      assert.equal(page.searchParams.get('code_challenge_method'), 'S256');
      const callback = new URL(page.searchParams.get('redirect_uri'));
      callback.searchParams.set('code', 'fixture-code');
      callback.searchParams.set('state', 'wrong-state');
      assert.equal((await fetch(callback)).status, 404);
      callback.searchParams.set('state', page.searchParams.get('state'));
      assert.equal((await fetch(callback)).status, 200);
    };
    assert.deepEqual(await sharedMcpAuth({ action: 'shared-mcp-connect', directory: root, url }, { fetchImpl, browser }),
      { connected: true });
    const first = await prepareSharedMcpProxy(root, { bridge_fixture: { url } }, async (target, options) => {
      assert.equal(target.href, url);
      assert.equal(options.headers.get('authorization'), 'Bearer fixture-token');
      return Response.json({ connected: true });
    });
    try {
      assert.deepEqual(await (await fetch(first.servers.bridge_fixture.url)).json(), { connected: true });
    } finally { first.close(); }
    const second = await prepareSharedMcpProxy(root, { bridge_fixture: { url } }, async (target, options) => {
      assert.equal(options.headers.get('authorization'), 'Bearer fixture-token');
      return Response.json({ connected: true });
    });
    try {
      assert.deepEqual(await (await fetch(second.servers.bridge_fixture.url)).json(), { connected: true });
    } finally { second.close(); }
    assert.equal(tokenExchanges, 1);
    assert.deepEqual(await sharedMcpAuth({ action: 'shared-mcp-disconnect', directory: root, url }), { connected: false });
    assert.equal((await prepareSharedMcpProxy(root, { bridge_fixture: { url } })).servers.bridge_fixture.url, url);
  }
  console.log('PASS native MCP reuse, duplicate imports, OAuth sign-in, and shared gateway authentication forwarding');
} finally {
  await rm(root, { force: true, recursive: true });
}
