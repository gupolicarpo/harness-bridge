import { spawn } from 'node:child_process';
import { createHash, randomBytes } from 'node:crypto';
import { mkdir, open, readFile, stat, unlink } from 'node:fs/promises';
import { createServer } from 'node:http';
import { join } from 'node:path';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { fileURLToPath } from 'node:url';
import { auth } from '@modelcontextprotocol/sdk/client/auth.js';

function httpsUrl(value) {
  const url = new URL(value);
  if (url.protocol !== 'https:' || url.username || url.password) throw new Error('Use HTTPS para autenticar o MCP.');
  return url;
}

function vault(action, path, value) {
  const shell = join(process.env.SystemRoot || 'C:/Windows', 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
  return new Promise((resolve, reject) => {
    const child = spawn(shell, ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File',
      fileURLToPath(new URL('./Bridge MCP Vault.ps1', import.meta.url)), action, path],
      { stdio: ['pipe', 'pipe', 'ignore'], windowsHide: true });
    let text = '';
    child.stdout.setEncoding('utf8');
    child.stdout.on('data', chunk => { text += chunk; });
    child.on('error', reject);
    child.stdin.on('error', reject);
    child.on('close', code => {
      if (code) reject(new Error('Não foi possível acessar a credencial do MCP neste perfil do Windows.'));
      else {
        try { resolve(text ? JSON.parse(text) : null); }
        catch { reject(new Error('A credencial do MCP precisa ser reconectada.')); }
      }
    });
    child.stdin.end(value ? JSON.stringify(value) : undefined);
  });
}

function credentialPath(directory, url) {
  return join(directory, 'shared-mcp-auth', createHash('sha256').update(url.href).digest('hex') + '.record');
}

function provider(record, state, redirectToAuthorization) {
  let verifier;
  return {
    redirectUrl: record.redirect,
    clientMetadata: {
      client_name: 'Harness Bridge',
      redirect_uris: [record.redirect],
      token_endpoint_auth_method: record.client?.client_secret ? 'client_secret_post' : 'none',
      grant_types: ['authorization_code', 'refresh_token'],
      response_types: ['code'],
    },
    state: () => state,
    clientInformation: () => record.client,
    saveClientInformation: client => { record.client = client; },
    tokens: () => record.tokens,
    saveTokens: tokens => {
      const refreshToken = tokens.refresh_token ?? record.tokens?.refresh_token;
      record.tokens = { ...tokens, ...(refreshToken && { refresh_token: refreshToken }) };
      record.expiresAt = tokens.expires_in ? Date.now() + tokens.expires_in * 1000 : null;
    },
    saveCodeVerifier: value => { verifier = value; },
    codeVerifier: () => verifier,
    redirectToAuthorization,
  };
}

function oauthOptions(serverUrl, origin, fetchImpl = fetch) {
  const origins = new Set([serverUrl.origin, origin]);
  return {
    serverUrl,
    fetchFn: (target, options) => {
      if (!origins.has(httpsUrl(target).origin)) throw new Error('Confira a origem HTTPS do servidor de login nas configurações do MCP.');
      return fetchImpl(target, { ...options, redirect: 'error', signal: options?.signal ?? AbortSignal.timeout(20000) });
    },
  };
}

async function listen(server) {
  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  return 'http://127.0.0.1:' + server.address().port;
}

function openBrowser(url) {
  return new Promise((resolve, reject) => {
    const child = spawn('rundll32.exe', ['url.dll,FileProtocolHandler', url.href], { stdio: 'ignore', windowsHide: true });
    child.once('error', reject);
    child.once('spawn', resolve);
  });
}

export async function sharedMcpAuth({ action, directory, url, issuer, clientId, clientSecret },
    { browser = openBrowser, fetchImpl = fetch } = {}) {
  const endpoint = httpsUrl(url);
  const path = credentialPath(directory, endpoint);
  if (action === 'shared-mcp-disconnect') { await vault('delete', path); return { connected: false }; }
  const origin = issuer ? httpsUrl(issuer).origin : endpoint.origin;
  const callback = createServer();
  const state = randomBytes(32).toString('base64url');
  const record = { origin };
  try {
    record.redirect = await listen(callback) + '/callback';
    if (clientId) {
      if (!issuer) throw new Error('Informe o servidor de login para usar um cliente OAuth próprio.');
      record.client = { client_id: clientId, issuer: httpsUrl(issuer).href, ...(clientSecret && { client_secret: clientSecret }) };
    }
    let authPage;
    const oauth = provider(record, state, destination => { authPage = httpsUrl(destination); });
    const options = oauthOptions(endpoint, origin, fetchImpl);
    if (await auth(oauth, options) !== 'REDIRECT' || !authPage || ![origin, endpoint.origin].includes(authPage.origin)) {
      throw new Error('Não foi possível iniciar o login. Confira a origem do servidor de login.');
    }
    const code = await new Promise((resolve, reject) => {
      const timeout = setTimeout(() => reject(new Error('O login do MCP expirou.')), 180000);
      callback.on('request', (req, res) => {
        const redirect = new URL(record.redirect);
        const request = new URL(req.url, record.redirect);
        if (req.method !== 'GET' || req.headers.host !== redirect.host || request.pathname !== redirect.pathname ||
            request.searchParams.get('state') !== state) {
          res.writeHead(404).end();
          return;
        }
        const value = request.searchParams.get('code');
        clearTimeout(timeout);
        res.writeHead(200, { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' }).end(
          value ? 'Return to Harness Bridge.' : 'Sign-in cancelled.');
        if (value) resolve(value);
        else reject(new Error('O login do MCP foi cancelado.'));
      });
      void browser(authPage).catch(error => { clearTimeout(timeout); reject(error); });
    });
    if (await auth(oauth, { ...options, authorizationCode: code }) !== 'AUTHORIZED' || !record.tokens?.access_token) {
      throw new Error('O servidor não confirmou o login do MCP.');
    }
    await mkdir(join(directory, 'shared-mcp-auth'), { recursive: true });
    await vault('write', path, record);
    return { connected: true };
  } finally {
    callback.close();
    callback.closeAllConnections();
  }
}

async function accessToken(endpoint, path, rejected) {
  let lock;
  const lockPath = path + '.lock';
  // OAuth refresh tokens may rotate. Only one agent may refresh the shared record at a time.
  for (let attempt = 0; !lock && attempt < 120; attempt++) {
    try { lock = await open(lockPath, 'wx'); }
    catch (error) {
      if (error.code !== 'EEXIST') throw error;
      const owner = Number(await readFile(lockPath, 'utf8').catch(() => ''));
      if (Number.isSafeInteger(owner) && owner > 0) {
        try { process.kill(owner, 0); }
        catch (check) {
          if (check.code === 'ESRCH') await unlink(lockPath).catch(() => {});
        }
      }
      await new Promise(resolve => setTimeout(resolve, 250));
    }
  }
  if (!lock) throw new Error('A conexão compartilhada está atualizando. Tente novamente.');
  try {
    await lock.writeFile(String(process.pid));
    const record = await vault('read', path);
    if (!record?.tokens?.access_token) throw new Error('Reconecte o MCP compartilhado.');
    if ((!rejected || record.tokens.access_token !== rejected) && (!record.expiresAt || record.expiresAt > Date.now() + 15000)) {
      return record.tokens.access_token;
    }
    if (!record.tokens.refresh_token) throw new Error('Reconecte o MCP compartilhado.');
    const oauth = provider(record, '', () => { throw new Error('Reconecte o MCP compartilhado.'); });
    if (await auth(oauth, oauthOptions(endpoint, record.origin)) !== 'AUTHORIZED') {
      throw new Error('Reconecte o MCP compartilhado.');
    }
    await vault('write', path, record);
    return record.tokens.access_token;
  } finally {
    await lock.close();
    await unlink(lockPath);
  }
}

export async function startSharedMcpProxy(routes, fetchUpstream = fetch) {
  let origin;
  const server = createServer(async (req, res) => {
    if (req.headers.host !== new URL(origin).host || req.headers.origin || !routes.has(req.url)) {
      res.writeHead(404).end();
      return;
    }
    if (!['POST', 'GET', 'DELETE'].includes(req.method)) { res.writeHead(405).end(); return; }
    const route = routes.get(req.url);
    const cancel = new AbortController();
    res.once('close', () => cancel.abort());
    try {
      const chunks = [];
      let size = 0;
      for await (const chunk of req) {
        size += chunk.length;
        if (size > 8_000_000) { res.writeHead(413).end(); return; }
        chunks.push(chunk);
      }
      const headers = new Headers();
      for (const name of ['accept', 'content-type', 'mcp-session-id', 'mcp-protocol-version', 'last-event-id']) {
        if (typeof req.headers[name] === 'string') headers.set(name, req.headers[name]);
      }
      const options = { method: req.method, headers, body: req.method === 'POST' ? Buffer.concat(chunks) : undefined,
        redirect: 'error', signal: cancel.signal };
      const token = await route.token();
      headers.set('authorization', 'Bearer ' + token);
      let response = await fetchUpstream(route.endpoint, options);
      if (response.status === 401) {
        await response.body?.cancel();
        headers.set('authorization', 'Bearer ' + await route.token(token));
        response = await fetchUpstream(route.endpoint, options);
      }
      for (const name of ['content-type', 'mcp-session-id', 'mcp-protocol-version']) {
        const value = response.headers.get(name);
        if (value) res.setHeader(name, value);
      }
      res.setHeader('Cache-Control', 'no-store');
      res.writeHead(response.status);
      if (response.body) await pipeline(Readable.fromWeb(response.body), res);
      else res.end();
    } catch {
      if (!res.headersSent) res.writeHead(502, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Shared MCP unavailable. Check the connection in Harness Bridge settings.');
    }
  });
  origin = await listen(server);
  return { origin, close: () => { server.close(); server.closeAllConnections(); } };
}

export async function prepareSharedMcpProxy(directory, servers, fetchUpstream = fetch) {
  const updated = { ...servers };
  const routes = new Map();
  for (const [name, config] of Object.entries(servers)) {
    if (!config.url?.startsWith('https:') || config.headers) continue;
    const endpoint = httpsUrl(config.url);
    const path = credentialPath(directory, endpoint);
    const record = await stat(path).catch(error => {
      if (error.code === 'ENOENT') return null;
      throw error;
    });
    if (!record?.isFile()) continue;
    const route = '/mcp/' + randomBytes(24).toString('base64url');
    routes.set(route, { endpoint, name, token: rejected => accessToken(endpoint, path, rejected) });
  }
  if (!routes.size) return { servers };
  const gateway = await startSharedMcpProxy(routes, fetchUpstream);
  for (const [route, { name }] of routes) updated[name] = { ...updated[name], url: gateway.origin + route };
  return { ...gateway, servers: updated };
}
