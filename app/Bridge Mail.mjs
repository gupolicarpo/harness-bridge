import { spawn } from 'node:child_process';
import { createHash, randomBytes } from 'node:crypto';
import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';
import { composioMailReader, connectComposio } from './Bridge Composio.mjs';
import { withComposioConnect } from './Bridge Composio Connect.mjs';

const gmail = 'https://gmail.googleapis.com/gmail/v1/users/me';
const outlook = 'https://graph.microsoft.com/v1.0/me';
const providers = {
  gmail: {
    name: 'Gmail',
    authorize: 'https://accounts.google.com/o/oauth2/v2/auth',
    token: 'https://oauth2.googleapis.com/token',
    scope: 'https://www.googleapis.com/auth/gmail.readonly',
    mailbox: gmail + '/profile',
  },
  outlook: {
    name: 'Outlook',
    authorize: 'https://login.microsoftonline.com/common/oauth2/v2.0/authorize',
    token: 'https://login.microsoftonline.com/common/oauth2/v2.0/token',
    scope: 'https://graph.microsoft.com/Mail.Read offline_access',
    mailbox: outlook + '/mailFolders/inbox?$select=id',
  },
};

async function request(url, provider, options = {}) {
  let response;
  try {
    response = await fetch(url, { ...options, signal: AbortSignal.timeout(20000), redirect: 'error' });
  } catch {
    throw new Error(provider.name + ': connection failed or timed out.');
  }
  if (!response.ok) throw new Error(provider.name + ' HTTP ' + response.status);
  return response.json();
}

function get(url, provider, accessToken) {
  return request(url, provider, { headers: { authorization: 'Bearer ' + accessToken } });
}

async function token(provider, client, fields) {
  const grant = await request(provider.token, provider, {
    method: 'POST',
    body: new URLSearchParams({
      client_id: client.id,
      ...(client.secret ? { client_secret: client.secret } : {}),
      ...fields,
    }),
  });
  const granted = grant.scope?.toLowerCase().split(/\s+/) ?? [];
  const required = provider.scope.toLowerCase().split(' ')[0];
  const allowed = provider === providers.outlook ? [required, 'mail.read'] : [required];
  if (!grant.access_token || (granted.length && !granted.some(scope => allowed.includes(scope))) ||
      granted.some(scope => (/gmail\.|mail\.google\.com|(?:^|\/)mail\./.test(scope) &&
        !allowed.includes(scope)))) {
    throw new Error('The provider did not grant the requested read-only access.');
  }
  return grant;
}

export async function authorize(key, client) {
  const provider = providers[key];
  if (key === 'gmail' && !/^[\w.-]+\.apps\.googleusercontent\.com$/.test(client.id ?? '')) {
    throw new Error('Choose a Google OAuth Desktop app JSON file.');
  }
  if (key === 'outlook' && !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(client.id ?? '')) {
    throw new Error('Enter the Microsoft Application (client) ID.');
  }
  const verifier = randomBytes(32).toString('base64url');
  const state = randomBytes(24).toString('base64url');
  const server = createServer();
  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  const host = key === 'outlook' ? 'localhost' : '127.0.0.1';
  const redirect = 'http://' + host + ':' + server.address().port;
  const auth = new URL(provider.authorize);
  auth.search = new URLSearchParams({
    client_id: client.id, response_type: 'code', redirect_uri: redirect, state,
    scope: provider.scope, code_challenge_method: 'S256',
    code_challenge: createHash('sha256').update(verifier).digest('base64url'),
    ...(key === 'gmail' ? { access_type: 'offline', prompt: 'consent select_account' } : { prompt: 'select_account' }),
  });
  let timeout;
  try {
    const code = await new Promise((resolve, reject) => {
      timeout = setTimeout(() => reject(new Error('Sign-in timed out.')), 180000);
      server.on('request', (req, res) => {
        const callback = new URLSearchParams(req.url.slice(2));
        if (req.method !== 'GET' || !req.url.startsWith('/?') || callback.get('state') !== state) {
          res.writeHead(404).end();
          return;
        }
        const authCode = callback.get('code');
        res.writeHead(200, {
          'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer', Connection: 'close',
        });
        res.end(authCode ? 'Return to Harness Bridge to see the connection status.' : 'Sign-in was cancelled or denied.');
        if (authCode) resolve(authCode);
        else reject(new Error('Sign-in was cancelled or denied.'));
      });
      const browser = spawn('rundll32.exe', ['url.dll,FileProtocolHandler', auth.href], { windowsHide: true });
      browser.once('error', () => reject(new Error('Could not open the sign-in page.')));
    });
    const grant = await token(provider, client, {
      grant_type: 'authorization_code', code, code_verifier: verifier, redirect_uri: redirect,
    });
    const profile = await get(provider.mailbox, provider, grant.access_token);
    if (!grant.refresh_token) throw new Error('The provider did not return a refresh token.');
    return { client, refreshToken: grant.refresh_token, account: profile.emailAddress || provider.name };
  } finally {
    clearTimeout(timeout);
    server.close();
    server.closeAllConnections();
  }
}

function normalizeSubject(query) {
  const term = query.trim().replace(/["\\{}]/g, ' ').replace(/\s+/g, ' ').trim();
  if (!term || term.length > 150) throw new Error('Enter a subject phrase of up to 150 characters.');
  return term;
}

export async function searchMail(key, connection, query, composio, connectReader, watchSince) {
  const provider = providers[key];
  const term = watchSince ? '' : normalizeSubject(query);
  const result = {};
  let read;
  if (connectReader) {
    read = connectReader;
  } else if (connection.backend === 'composio') {
    read = await composioMailReader(key, composio, connection);
  } else {
    const grant = await token(provider, connection.client, {
      grant_type: 'refresh_token', refresh_token: connection.refreshToken,
      ...(key === 'outlook' ? { scope: provider.scope } : {}),
    });
    result.refreshToken = grant.refresh_token || connection.refreshToken;
    read = url => get(url, provider, grant.access_token);
  }
  try {
    if (key === 'gmail') {
      const list = await read(gmail + '/messages?' + new URLSearchParams({
        q: watchSince ? 'is:unread after:' + Math.floor(Date.parse(watchSince) / 1000) : 'subject:"' + term + '"',
        maxResults: '8',
      }));
      result.messages = await Promise.all((list.messages ?? []).slice(0, 8).map(async ({ id }) => {
        const params = new URLSearchParams([
          ['format', 'metadata'], ['metadataHeaders', 'Subject'], ['metadataHeaders', 'From'],
          ['fields', 'internalDate,payload(headers)'],
        ]);
        const message = await read(gmail + '/messages/' + encodeURIComponent(id) + '?' + params);
        const headers = message.payload?.headers ?? [];
        return {
          ...(connectReader ? { id } : {}),
          subject: headers.find(header => header.name.toLowerCase() === 'subject')?.value,
          from: headers.find(header => header.name.toLowerCase() === 'from')?.value,
          date: new Date(Number(message.internalDate)).toISOString(),
        };
      }));
    } else {
      const filter = watchSince
        ? { $filter: 'receivedDateTime ge ' + watchSince + ' and isRead eq false', $orderby: 'receivedDateTime desc' }
        : { $search: '"subject:' + term + '"' };
      const list = await read(outlook + '/messages?' + new URLSearchParams({
        ...filter, $select: 'id,subject,from,receivedDateTime', $top: '8',
      }));
      result.messages = (list.value ?? []).slice(0, 8).map(message => ({
        ...(connectReader ? { id: message.id } : {}),
        subject: message.subject,
        from: message.from?.emailAddress?.address,
        date: message.receivedDateTime,
      }));
    }
  } catch (error) {
    result.error = error.message;
  }
  return result;
}

export async function changeMail(provider, action, fields, request) {
  const isGmail = provider === 'gmail';
  const base = isGmail ? gmail : outlook;
  const folders = base + (isGmail ? '/labels' : '/mailFolders');
  if (action === 'folders') {
    const data = await request(folders + (isGmail ? '' : '?$select=id,displayName&$top=100'));
    return { folders: (isGmail ? data.labels : data.value).map(folder => ({
      id: folder.id, name: folder.name ?? folder.displayName,
    })) };
  }
  if (action === 'send' || action === 'draft') {
    const { to, subject, body } = fields;
    if (!/^[\w.!#$%&'*+/=?^\x60{|}~-]+@[\w.-]+\.[a-z]{2,}$/i.test(to ?? '') ||
        typeof subject !== 'string' || subject.length > 150 || /[\r\n]/.test(subject) ||
        typeof body !== 'string' || body.length > 12000 || !subject.trim() || !body.trim()) {
      throw new Error('Enter one recipient, a subject and an email body.');
    }
    if (isGmail) {
      // Fold the encoded subject in UTF-8 character groups before building MIME.
      const words = [...subject.matchAll(/.{1,10}/gu)].map(match =>
        '=?UTF-8?B?' + Buffer.from(match[0]).toString('base64') + '?=');
      const content = Buffer.from(body).toString('base64').match(/.{1,76}/g).join('\r\n');
      const raw = Buffer.from([
        'To: ' + to, 'Subject: ' + words.join('\r\n '), 'MIME-Version: 1.0',
        'Content-Type: text/plain; charset=UTF-8', 'Content-Transfer-Encoding: base64', '', content,
      ].join('\r\n')).toString('base64url');
      if (action === 'send') await request(base + '/messages/send', 'POST', { raw });
      else await request(base + '/drafts', 'POST', { message: { raw } });
    } else {
      const message = {
        subject, body: { contentType: 'Text', content: body },
        toRecipients: [{ emailAddress: { address: to } }],
      };
      if (action === 'send') await request(base + '/sendMail', 'POST', { message, saveToSentItems: true });
      else await request(base + '/messages', 'POST', message);
    }
    return { completed: action };
  }
  if (!/^[A-Za-z0-9+=_-]{1,512}$/.test(fields.id ?? '')) throw new Error('Use an ID returned by the room email search.');
  const id = encodeURIComponent(fields.id);
  if (action === 'trash') {
    if (isGmail) await request(base + '/messages/' + id + '/trash', 'POST');
    else await request(base + '/messages/' + id + '/move', 'POST', { destinationId: 'deleteditems' });
  } else if (action === 'delete-folder') {
    if (isGmail) {
      const label = await request(folders + '/' + id);
      if (label.type !== 'user') throw new Error('Only user-created Gmail labels can be removed.');
      await request(folders + '/' + id, 'DELETE');
    } else {
      await request(folders + '/' + id + '/move', 'POST', { destinationId: 'deleteditems' });
    }
  } else {
    throw new Error('Unknown email action.');
  }
  return { completed: action };
}

async function main() {
  let input = '';
  process.stdin.setEncoding('utf8');
  for await (const chunk of process.stdin) input += chunk;
  const { action, provider, client, connection, query, composio, fields, since } = JSON.parse(input);
  if (!Object.hasOwn(providers, provider)) throw new Error('Unknown email provider.');
  if (action === 'connect') return authorize(provider, client);
  if (action === 'composio-connect') return connectComposio(provider, composio);
  if (action === 'connect-keyless') return withComposioConnect(provider);
  if (action === 'watch') {
    if (typeof since !== 'string' || !Number.isFinite(Date.parse(since))) throw new Error('Invalid mail watch interval.');
    const start = new Date(since).toISOString();
    if (connection?.backend === 'composio-connect') {
      return provider === 'gmail'
        ? withComposioConnect(provider, connection, null, '', start)
        : withComposioConnect(provider, connection, read => searchMail(provider, connection, '', composio, read, start));
    }
    return searchMail(provider, connection, '', composio, null, start);
  }
  if (connection?.backend === 'composio-connect') {
    if (provider === 'gmail' && action === 'search') {
      return withComposioConnect(provider, connection, null, normalizeSubject(query));
    }
    return withComposioConnect(provider, connection, request => action === 'search'
      ? searchMail(provider, connection, query, composio, request)
      : changeMail(provider, action, fields ?? {}, request));
  }
  if (action === 'search') return searchMail(provider, connection, query, composio);
  throw new Error('Unknown email action.');
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { process.stdout.write(JSON.stringify(await main())); }
  catch (error) { process.stdout.write(JSON.stringify({ error: error.message })); }
}
