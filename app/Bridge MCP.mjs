import { execFile, spawn } from 'node:child_process';
import { createConnection } from 'node:net';
import { access } from 'node:fs/promises';
import { setTimeout as delay } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { StdioServerTransport } from '@modelcontextprotocol/sdk/server/stdio.js';
import { z } from 'zod';

if (process.platform !== 'win32') throw new Error('Harness Bridge MCP requires Windows.');
const { stdout } = await promisify(execFile)('whoami.exe', ['/user', '/fo', 'csv', '/nh'], { windowsHide: true });
const userSid = stdout.match(/\bS-\d+(?:-\d+)+\b/)?.[0];
if (!userSid) throw new Error('Could not identify the Windows user.');
const pipePath = '\\\\.\\pipe\\HarnessBridge.Control.' + userSid;

function requestOnce(action, args) {
  return new Promise((resolve, reject) => {
    const socket = createConnection(pipePath);
    let sent = false;
    let buffer = '';
    function fail(error) {
      reject(Object.assign(error, { sent }));
      socket.destroy();
    }
    socket.setEncoding('utf8');
    socket.setTimeout(8000, () => fail(new Error('The Bridge did not confirm the action. Check its state before repeating an action.')));
    socket.on('error', fail);
    socket.on('end', () => fail(new Error('The Bridge closed the connection. Check its state before repeating an action.')));
    socket.once('connect', () => {
      sent = true;
      socket.write(JSON.stringify({ action, arguments: args }) + '\n');
    });
    socket.on('data', chunk => {
      buffer += chunk;
      if (buffer.length > 1024 * 1024) return fail(new Error('The Bridge response exceeds the local limit.'));
      const end = buffer.indexOf('\n');
      if (end < 0) return;
      try {
        const reply = JSON.parse(buffer.slice(0, end));
        if (reply.error) return fail(new Error(reply.error));
        resolve(reply.value);
        socket.destroy();
      } catch {
        fail(new Error('The Bridge returned an invalid response.'));
      }
    });
  });
}

async function request(action, args, wait = 2200) {
  const until = Date.now() + wait;
  for (;;) {
    try { return await requestOnce(action, args); }
    catch (error) {
      if (error.sent || !['ENOENT', 'EBUSY', 'ECONNREFUSED'].includes(error.code)) throw error;
      if (Date.now() >= until) throw new Error('Harness Bridge is unavailable. Try bridge_open. If its window is already open, use Recarregar app once to load MCP support.');
      await delay(150);
    }
  }
}

async function openBridge() {
  try { return await request('window', { mode: 'show' }, 250); }
  catch (error) {
    if (!error.message.startsWith('Harness Bridge is unavailable')) throw error;
  }
  const launcher = fileURLToPath(new URL('./Harness Bridge.exe', import.meta.url));
  try { await access(launcher); }
  catch { throw new Error('Run Abrir Harness Bridge.cmd once to build the Windows launcher.'); }
  await new Promise((resolve, reject) => {
    const child = spawn(launcher, [], { detached: true, stdio: 'ignore', windowsHide: true });
    child.once('error', reject);
    child.once('spawn', () => { child.unref(); resolve(); });
  });
  try { return await request('status', {}, 15000); }
  catch (error) {
    if (!error.message.startsWith('Harness Bridge is unavailable')) throw error;
    throw new Error('The launcher opened, but the window has not enabled MCP. If Harness Bridge is already open, reload it once.');
  }
}

const server = new McpServer({ name: 'harness-bridge', version: '0.1.0' }, {
  instructions: 'Controls the local Harness Bridge window. Read current state before targeting a room. Send only messages requested by the user. Never retry a send whose outcome is unknown.',
});
const workspace = z.string().min(1).max(2048);
const room = z.union([z.literal('original'), z.string().regex(/^[a-f0-9]{32}$/)]);
const roomTarget = { workspace, room };
const nativeTarget = { agent: z.enum(['claude', 'codex']), session: z.string().min(1).max(128) };
const message = z.string().max(12000);
const participant = z.object({
  id: z.enum(['claude', 'codex', 'gemini', 'qwen', 'deepseek']),
  active: z.boolean().optional(),
  model: z.string().regex(/^[a-z0-9][a-z0-9._-]{0,100}(?:\[1m\])?$/i).optional(),
  effort: z.string().regex(/^[a-z][a-z0-9_-]{0,31}$/i).optional(),
});

function tool(name, description, inputSchema, action, readOnly = false) {
  const sendsMessage = name === 'send' || name === 'send_native' || name === 'send_moderation';
  server.registerTool('bridge_' + name, {
    description, inputSchema, annotations: {
      readOnlyHint: readOnly, openWorldHint: sendsMessage || name === 'compact', destructiveHint: sendsMessage,
    },
  }, async args => {
    try {
      const value = typeof action === 'function' ? await action() : await request(action, args);
      return { content: [{ type: 'text', text: JSON.stringify(value) }] };
    } catch (error) {
      return { isError: true, content: [{ type: 'text', text: error.message }] };
    }
  });
}

tool('open', 'Open or focus the Harness Bridge window, without sending a message.', {}, openBridge);
tool('status', 'Read the active project, session, participants, models, effort, permissions and activity.', {}, 'status', true);
tool('list_sessions', 'List Bridge rooms in the current folder and loaded Codex and Claude Code sessions.', {}, 'list', true);
tool('read', 'Read recent visible messages in the current room or native session and its status.', { limit: z.number().int().min(1).max(40).optional() }, 'read', true);
tool('open_workspace', 'Open an existing local project folder.', { path: workspace }, 'workspace');
tool('new_room', 'Create and select a named Bridge room in the current folder.', { name: z.string().trim().min(1).max(70), sub: z.boolean().optional() }, 'new-room');
tool('open_room', 'Open a listed Bridge room in the specified current workspace.', roomTarget, 'open-room');
tool('pin_room', 'Pin or unpin a listed Bridge room in the specified current workspace.', { ...roomTarget, pinned: z.boolean() }, 'pin-room');
tool('refresh_native', 'Refresh the local session list for Codex or Claude Code.', { agent: nativeTarget.agent }, 'refresh-native');
tool('open_native', 'Open a listed original Codex or Claude Code session.', nativeTarget, 'open-native');
tool('configure_room', 'Change participants, model/effort, project mode or replies using the current permission profile.', {
  ...roomTarget, participants: z.array(participant).max(5).optional(),
  projectMode: z.boolean().optional(), followUp: z.boolean().optional(),
  replyRounds: z.number().int().min(0).max(5).optional(), delegationEnabled: z.boolean().optional(),
}, 'configure');
tool('attach', 'Prepare existing local files as room draft attachments. A later send explicitly includes them.', {
  ...roomTarget, paths: z.array(z.string().min(1).max(2048)).min(1).max(4),
}, 'attach');
tool('send', 'Send the requested message to the named room. /email commands use its connected mailboxes. Sending email or deleting messages or folders requires approval in the Bridge window. Use bridge_status or bridge_read to check the result. Model messages may consume subscription quota or API credits.', {
  ...roomTarget, message, includeAttachments: z.boolean().optional(),
}, 'send');
tool('send_native', 'Continue the currently open original session with the requested message. Uses the native harness and its permissions.', {
  ...nativeTarget, message: message.trim().min(1),
}, 'send-native');
tool('send_moderation', 'Send the requested message to the open Discord and Patreon moderation session. Use the workspace and agentSession from bridge_status. This can use the selected model quota.', {
  workspace, session: z.string().regex(/^(?:[a-f0-9]{32})?$/), message: z.string().trim().min(1).max(2000),
}, 'send-moderation');
tool('email_connect', 'Start browser sign-in to connect a Gmail or Outlook mailbox through Composio without an API key. Start it only at the user’s request.', {
  provider: z.enum(['gmail', 'outlook']),
}, 'email-connect');
tool('compact', 'Start the existing session compaction command for supported selected agents.', roomTarget, 'compact');
tool('diagnostics', 'Start the Bridge connection diagnostic without sending a model prompt.', {}, 'diagnostics');
tool('diagnostics_result', 'Read the completed connection report, or see if it is still running.', {}, 'diagnostics-result', true);
tool('refresh_project', 'Refresh the existing Concord project resources for the current folder.', { workspace }, 'project-refresh');
tool('project_status', 'Read the project resources panel status, agents, and task summaries.', {}, 'project-status', true);
tool('show_view', 'Show the room, project resources, context panel, Agents menu, credentials settings, or a specialist conversation.', { view: z.enum(['room', 'project', 'context', 'agents', 'credentials', 'web-research', 'email']) }, 'view');
tool('window', 'Show, minimize or reload the current window when idle.', { mode: z.enum(['show', 'minimize', 'reload']) }, 'window');

await server.connect(new StdioServerTransport());
