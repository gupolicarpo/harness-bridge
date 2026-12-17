import { spawn } from 'node:child_process';
import { setTimeout as delay } from 'node:timers/promises';

const api = 'https://backend.composio.dev/api/';
const accountPath = 'v3.1/connected_accounts/';
const gmailRead = 'https://www.googleapis.com/auth/gmail.readonly';
const mailRead = 'mail.read';
const protocolScopes = ['openid', 'email', 'profile', 'offline_access'];
const googleIdentity = ['https://www.googleapis.com/auth/userinfo.email', 'https://www.googleapis.com/auth/userinfo.profile'];

function assertReadOnly(provider, scopes, { optional = false } = {}) {
  const required = provider === 'gmail' ? gmailRead : mailRead;
  const allowed = [required, ...protocolScopes, ...(provider === 'gmail' ? googleIdentity : [])];
  const granted = (Array.isArray(scopes) ? scopes.join(' ') : typeof scopes === 'string' ? scopes : '')
    .toLowerCase().split(/[\s,]+/).filter(Boolean).map(scope => scope.replace(/^https:\/\/graph\.microsoft\.com\//, ''));
  if (!granted.length) {
    if (optional) return;
    throw new Error('Composio did not report the OAuth scopes. The connection cannot be verified.');
  }
  if (!granted.includes(required) || granted.some(scope => !allowed.includes(scope))) {
    throw new Error('Composio reported permissions outside the read-only profile. Search is blocked.');
  }
}

async function request(config, path, body, method = body === undefined ? 'GET' : 'POST') {
  if (!config?.apiKey || !config.userId) throw new Error('Set the Composio project key in Email.');
  let response;
  try {
    response = await fetch(api + path, {
      method,
      headers: { 'x-api-key': config.apiKey, ...(body === undefined ? {} : { 'Content-Type': 'application/json' }) },
      ...(body === undefined ? {} : { body: JSON.stringify(body) }),
      redirect: 'error',
      signal: AbortSignal.timeout(15000),
    });
  } catch {
    throw new Error('Could not reach Composio.');
  }
  if (!response.ok) throw new Error('Composio HTTP ' + response.status);
  if (method !== 'DELETE') return response.json();
}

function verifyAccount(provider, config, saved, remote, requireActive) {
  if (remote.id !== saved.accountId || remote.user_id !== config.userId || remote.toolkit?.slug !== provider ||
      remote.auth_config?.id !== saved.authId || remote.auth_config.is_composio_managed !== true ||
      remote.auth_config.auth_scheme !== 'OAUTH2' || remote.is_disabled || remote.auth_config.is_disabled ||
      (remote.experimental?.account_type && remote.experimental.account_type !== 'PRIVATE')) {
    throw new Error('Composio returned a different or disabled connection.');
  }
  assertReadOnly(provider, remote.requested_scopes, { optional: requireActive });
  if (remote.requested_user_scopes?.length) {
    // The Bridge requests no additional user-scoped credentials.
    throw new Error('Composio reported permissions outside the read-only profile. Search is blocked.');
  }
  if (requireActive) {
    if (remote.status !== 'ACTIVE') throw new Error('Reconnect the Composio email account.');
    assertReadOnly(provider, remote.state?.val?.scope);
  }
}

export async function connectComposio(provider, config) {
  const scopes = provider === 'gmail' ? gmailRead : 'Mail.Read,offline_access';
  const created = await request(config, 'v3/auth_configs', {
    toolkit: { slug: provider },
    auth_config: {
      type: 'use_composio_managed_auth',
      name: 'Harness Bridge email (read-only)',
      credentials: { scopes },
    },
  });
  const authId = created.auth_config?.id;
  if (!/^ac_[\w-]+$/.test(authId ?? '') || created.auth_config.is_composio_managed !== true ||
      created.toolkit?.slug !== provider) {
    throw new Error('Composio did not create an OAuth configuration for this provider.');
  }
  let accountId;
  try {
    const link = await request(config, 'v3.1/connected_accounts/link', { auth_config_id: authId, user_id: config.userId });
    if (!/^ca_[\w-]+$/.test(link.connected_account_id ?? '')) {
      throw new Error('Composio did not return a connection ID.');
    }
    accountId = link.connected_account_id;
    const saved = { backend: 'composio', accountId, authId };
    const path = accountPath + accountId;
    const pending = await request(config, path);
    verifyAccount(provider, config, saved, pending, false);
    const url = new URL(link.redirect_url);
    if (url.origin !== 'https://connect.composio.dev' || !url.pathname.startsWith('/link/') || url.username || url.password) {
      throw new Error('Composio did not return a recognized sign-in link.');
    }
    const browser = spawn('rundll32.exe', ['url.dll,FileProtocolHandler', url.href], { windowsHide: true });
    let browserError;
    browser.once('error', () => { browserError = true; });
    const deadline = Date.now() + 180000;
    while (Date.now() < deadline) {
      await delay(2500);
      if (browserError) throw new Error('Could not open the sign-in page.');
      const current = await request(config, path);
      if (current.status === 'ACTIVE') {
        verifyAccount(provider, config, saved, current, true);
        return saved;
      }
      if (!['INITIALIZING', 'INITIATED'].includes(current.status)) throw new Error('Composio sign-in was not completed.');
    }
    throw new Error('Sign-in timed out.');
  } catch (error) {
    // Clean up this attempt's resources. Existing connections are left alone.
    if (accountId) await request(config, accountPath + accountId, undefined, 'DELETE').catch(() => {});
    await request(config, 'v3/auth_configs/' + authId, undefined, 'DELETE').catch(() => {});
    throw error;
  }
}

export async function composioMailReader(provider, config, connection) {
  if (!/^ca_[\w-]+$/.test(connection.accountId ?? '') || !/^ac_[\w-]+$/.test(connection.authId ?? '')) {
    throw new Error('Reconnect the Composio email account.');
  }
  const remote = await request(config, accountPath + connection.accountId);
  verifyAccount(provider, config, connection, remote, true);
  return async endpoint => {
    const url = new URL(endpoint);
    // Read only the mailbox endpoints required by the existing subject search.
    const allowed = provider === 'gmail'
      ? url.origin === 'https://gmail.googleapis.com' && /^\/gmail\/v1\/users\/me\/messages(?:\/[\w%-]+)?$/.test(url.pathname)
      : url.origin === 'https://graph.microsoft.com' && url.pathname === '/v1.0/me/messages';
    if (!allowed) throw new Error('Email request was outside the read-only search.');
    const { status, data } = await request(config, 'v3.1/tools/execute/proxy', {
      method: 'GET', endpoint: url.origin + url.pathname,
      connected_account_id: connection.accountId, user_id: config.userId,
      parameters: [...url.searchParams].map(([name, value]) => ({ in: 'query', name, value })),
    });
    if (!Number.isInteger(status) || status < 200 || status >= 300 || !data) {
      throw new Error('Composio could not read this mailbox.');
    }
    return data;
  };
}
