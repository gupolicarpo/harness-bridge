import { spawn } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { createServer } from 'node:http';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { auth } from '@modelcontextprotocol/sdk/client/auth.js';
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js';

const serverUrl = new URL('https://connect.composio.dev/mcp');
const scope = 'openid profile email offline_access';
const mailboxUrls = {
  gmail: 'https://gmail.googleapis.com/gmail/v1/users/me',
  outlook: 'https://graph.microsoft.com/v1.0/me',
  discordbot: 'https://discord.com/api/v10',
};

function openBrowser(url) {
  return new Promise((resolve, reject) => {
    const process = spawn('rundll32.exe', ['url.dll,FileProtocolHandler', url.href], {
      windowsHide: true, stdio: 'ignore',
    });
    process.once('error', () => reject(new Error('Could not open the sign-in page.')));
    process.once('spawn', resolve);
  });
}

async function fetchComposio(target, options) {
  const { origin } = new URL(target);
  if (![serverUrl.origin, 'https://login.composio.dev'].includes(origin)) {
    throw new Error('Unrecognized Composio OAuth endpoint.');
  }
  return fetch(target, { ...options, redirect: 'error' });
}

async function login(saved) {
  const credentials = saved ? { ...saved } : {};
  const listener = saved ? null : createServer();
  let redirect = credentials.redirect;
  if (listener) {
    await new Promise((resolve, reject) => {
      listener.once('error', reject);
      listener.listen(0, '127.0.0.1', resolve);
    });
    redirect = 'http://127.0.0.1:' + listener.address().port + '/oauth/callback';
  }
  const state = randomBytes(24).toString('base64url');
  let verifier, authorizationUrl, timeout;
  const oauth = {
    redirectUrl: redirect,
    clientMetadata: {
      client_name: 'Harness Bridge',
      redirect_uris: [redirect],
      token_endpoint_auth_method: 'none',
      grant_types: ['authorization_code', 'refresh_token'],
      response_types: ['code'],
    },
    state: () => state,
    clientInformation: () => credentials.client,
    saveClientInformation: value => { credentials.client = value; },
    tokens: () => credentials.tokens,
    saveTokens: value => {
      credentials.tokens = { ...value, refresh_token: value.refresh_token ?? credentials.tokens?.refresh_token };
    },
    saveCodeVerifier: value => { verifier = value; },
    codeVerifier: () => verifier,
    redirectToAuthorization: url => {
      if (url.origin !== serverUrl.origin || url.pathname !== '/oauth/authorize') {
        throw new Error('Unrecognized Composio sign-in page.');
      }
      if (saved) throw new Error('Reconnect the Composio email account.');
      authorizationUrl = url;
    },
  };
  try {
    if (listener) {
      const options = { serverUrl, scope, fetchFn: fetchComposio };
      if (await auth(oauth, options) !== 'REDIRECT') throw new Error('Could not start Composio sign-in.');
      const code = await new Promise((resolve, reject) => {
        timeout = setTimeout(() => reject(new Error('Sign-in timed out.')), 180000);
        listener.on('request', (req, res) => {
          const url = new URL(req.url, redirect);
          if (url.pathname !== '/oauth/callback' || url.searchParams.get('state') !== state) {
            res.writeHead(404).end();
            return;
          }
          const value = url.searchParams.get('code');
          res.writeHead(200, {
            'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer',
          }).end(value ? 'Return to Harness Bridge.' : 'Sign-in cancelled.');
          if (value) resolve(value);
          else reject(new Error('Sign-in was cancelled or denied.'));
        });
        void openBrowser(authorizationUrl).catch(reject);
      });
      await auth(oauth, { ...options, authorizationCode: code });
    }
    credentials.redirect = redirect;
    return { oauth, credentials };
  } finally {
    clearTimeout(timeout);
    listener?.close();
    listener?.closeAllConnections();
  }
}

function discordReadFailure(data) {
  const details = JSON.stringify(data ?? '').toLowerCase();
  if (/\b403\b|missing access|missing permissions/.test(details)) return new Error('discord-channel-forbidden');
  if (/\b404\b|unknown channel/.test(details)) return new Error('discord-channel-not-found');
  return new Error('discord-read-failed');
}

async function call(client, name, args, timeout = 25000, failure = () => new Error('Composio could not complete this email request.')) {
  const response = await client.callTool({ name, arguments: args }, undefined, { timeout });
  if (response.isError) throw failure(response.content);
  const payload = response.structuredContent ?? JSON.parse(response.content.find(item => item.type === 'text').text);
  if (payload.successful === false) throw failure(payload);
  return payload.data ?? payload;
}

function activeAccount(result, provider) {
  const accounts = (result.results?.[provider]?.accounts ?? []).filter(account => account.status?.toLowerCase() === 'active');
  return (accounts.find(account => account.is_default) ?? (accounts.length === 1 ? accounts[0] : null))?.id;
}

async function executeGmailRead(client, account, tool, args) {
  const result = await call(client, 'COMPOSIO_MULTI_EXECUTE_TOOL', {
    tools: [{ tool_slug: tool, account, arguments: { user_id: 'me', ...args } }],
    sync_response_to_workbench: false,
  });
  const reply = result.results?.[0]?.response;
  if (reply?.successful !== true || !reply.data) throw new Error('Gmail did not confirm the read.');
  return reply.data;
}

export async function searchConnectedGmail(client, connections, savedId, term, watchSince) {
  const accounts = (connections.results?.gmail?.accounts ?? []).filter(account =>
    account.status?.toLowerCase() === 'active' && account.account_type === 'PRIVATE' && account.id);
  if (!accounts.some(account => account.id === savedId)) {
    throw new Error('The saved Gmail connection is inactive. Reconnect it in Email.');
  }
  // Prefer the saved account if the same Google mailbox was connected more than once.
  const ordered = accounts.sort((a, b) => Number(b.id === savedId) - Number(a.id === savedId));
  const profiles = await Promise.allSettled(ordered.map(account =>
    executeGmailRead(client, account.id, 'GMAIL_GET_PROFILE', {})));
  const seen = new Set();
  const searches = [];
  for (const [index, result] of profiles.entries()) {
    const mailbox = result.value?.emailAddress?.trim();
    if (!mailbox) {
      searches.push({ number: index + 1, unavailable: true });
      continue;
    }
    const identity = mailbox.toLowerCase();
    if (seen.has(identity)) continue;
    seen.add(identity);
    searches.push(executeGmailRead(client, ordered[index].id, 'GMAIL_FETCH_EMAILS', {
      query: watchSince
        ? 'is:unread after:' + Math.floor(Date.parse(watchSince) / 1000)
        : 'subject:"' + term + '"',
      max_results: 8, verbose: false, include_payload: false,
    }).then(data => {
      if (!Array.isArray(data.messages)) throw new Error('Unexpected Gmail search response.');
      const messages = data.messages.slice(0, 8).map(message => {
        const date = new Date(message.messageTimestamp);
        return {
          ...(ordered[index].id === savedId && { id: message.messageId }),
          subject: message.subject,
          from: message.sender,
          date: Number.isNaN(date.valueOf()) ? null : date.toISOString(),
        };
      });
      return { mailbox, messages };
    }).catch(() => ({ mailbox, unavailable: true })));
  }
  return { mailboxes: await Promise.all(searches) };
}

export async function withComposioConnect(provider, saved, operation, gmailSubject, watchSince) {
  const { oauth, credentials } = await login(saved);
  const client = new Client({ name: 'harness-bridge', version: '0.1.0' });
  try {
    await client.connect(new StreamableHTTPClientTransport(serverUrl, { authProvider: oauth, fetch: fetchComposio }));
    const args = { toolkits: [provider] };
    let result = await call(client, 'COMPOSIO_MANAGE_CONNECTIONS', args);
    if (gmailSubject !== undefined) {
      const search = await searchConnectedGmail(client, result, saved.accountId, gmailSubject, watchSince);
      return { ...search, savedConnection: credentials };
    }
    let accountId = activeAccount(result, provider);
    if (!saved && !accountId) {
      const url = new URL(result.results?.[provider]?.redirect_url);
      if (!['https://connect.composio.dev', 'https://dashboard.composio.dev'].includes(url.origin) ||
          !url.pathname.startsWith('/link/') || url.username || url.password) {
        throw new Error('Unrecognized Composio account link.');
      }
      await openBrowser(url);
      await call(client, 'COMPOSIO_WAIT_FOR_CONNECTIONS', { ...args, mode: 'all' }, 180000);
      result = await call(client, 'COMPOSIO_MANAGE_CONNECTIONS', args);
      accountId = activeAccount(result, provider);
    }
    if (!accountId || (saved && accountId !== saved.accountId)) {
      throw new Error('The active Composio mailbox changed. Reconnect it in Email.');
    }
    credentials.accountId = accountId;
    credentials.backend = 'composio-connect';
    const request = async (target, method = 'GET', body) => {
      const url = new URL(target);
      const base = new URL(mailboxUrls[provider]);
      if (url.origin !== base.origin || !url.pathname.startsWith(base.pathname + '/') || url.username || url.password) {
        throw new Error('Invalid mailbox endpoint.');
      }
      if (provider === 'discordbot') throw new Error('Use a supported Discord read action.');
      const reply = await call(client, 'COMPOSIO_PROXY_EXECUTE', {
        toolkit_slug: provider, method, endpoint: url.origin + url.pathname,
        ...(body === undefined ? {} : { body }),
        parameters: [...url.searchParams].map(([name, value]) => ({ name, value, type: 'query' })),
      });
      if (!Number.isInteger(reply.status) || reply.status < 200 || reply.status >= 300) {
        throw new Error('The mail provider did not confirm the action' + (Number.isInteger(reply.status) ? ' (HTTP ' + reply.status + ').' : '.'));
      }
      return reply.data;
    };
    if (!operation) return credentials;
    const discordRead = async (operation, args = {}) => {
      const tools = {
        verify: 'DISCORDBOT_GET_BOT_GATEWAY',
        channel: 'DISCORDBOT_GET_CHANNEL',
        channels: 'DISCORDBOT_LIST_GUILD_CHANNELS',
        members: 'DISCORDBOT_SEARCH_GUILD_MEMBERS',
        messages: 'DISCORDBOT_LIST_MESSAGES',
        search: 'DISCORDBOT_SEARCH_GUILD_MESSAGES',
      };
      if (!Object.hasOwn(tools, operation)) throw new Error('Unsupported Discord read.');
      const execute = async parameters => {
        const result = await call(client, 'COMPOSIO_MULTI_EXECUTE_TOOL', {
          tools: [{ tool_slug: tools[operation], account: accountId, arguments: parameters }],
          sync_response_to_workbench: false,
        }, 25000, discordReadFailure);
        return result.results?.[0]?.response;
      };
      let reply = await execute(args);
      if (operation === 'messages' && args.limit > 5 && reply?.successful === true && !reply.data && reply.data_preview) {
        reply = await execute({ ...args, limit: 5 });
      }
      if (reply?.successful !== true || !reply.data) throw discordReadFailure(reply);
      return reply.data;
    };
    return { ...await operation(provider === 'discordbot' ? discordRead : request), savedConnection: credentials };
  } catch (error) {
    if (!saved) throw error;
    return {
      error: error.message,
      ...(credentials.tokens !== saved.tokens && { savedConnection: credentials }),
    };
  } finally {
    await client.close();
  }
}
