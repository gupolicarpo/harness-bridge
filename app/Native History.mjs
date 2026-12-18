import { readdir, readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { createRequire } from 'node:module';
import { pathToFileURL } from 'node:url';

const uuid = /^[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12}$/i;
const pageSize = 100;
const historySize = 160;
const sessionActions = { 'native-archive': 'archive', 'native-unarchive': 'unarchive', 'native-delete': 'delete' };

async function bridgeSessions(directory) {
  const known = new Set();
  const files = await readdir(directory);
  for (const file of files) {
    if (!/^sala(?:-[\da-f]{64})?(?:\.[\da-f]{32})?\.sessions\.json$/i.test(file)) continue;
    try {
      const entries = JSON.parse(await readFile(join(directory, file), 'utf8'));
      for (const { id } of Object.values(entries)) {
        if (typeof id === 'string') known.add(id.toLowerCase());
      }
    } catch (error) {
      if (error.code !== 'ENOENT') throw new Error('Não foi possível separar o histórico das salas do Bridge.');
    }
  }
  return known;
}

function text(value) {
  if (typeof value === 'string') return value.trim();
  return (Array.isArray(value) ? value : []).filter(block => block?.type === 'text' && typeof block.text === 'string')
    .map(block => block.text.trim()).filter(Boolean).join('\n\n');
}

function sessionTitle(value, fallback) {
  return typeof value === 'string' && value.trim() ? value.replace(/\s+/g, ' ').trim().slice(0, 130) : fallback;
}

export async function nativeHistory({ agent, action, id, directory, name, archived = false }, codex) {
  if (agent !== 'claude' && agent !== 'codex') throw new Error('Harness desconhecido.');
  const listing = action === 'native-list';
  const operation = Object.hasOwn(sessionActions, action) ? sessionActions[action] : undefined;
  if (!listing && (typeof id !== 'string' || !uuid.test(id))) throw new Error('Sessão inválida.');
  const known = await bridgeSessions(directory);
  if (!listing && known.has(id.toLowerCase())) throw new Error('Abra esta sessão pela sala do Bridge.');
  const renaming = action === 'native-rename';
  if (renaming && (typeof name !== 'string' || !name.trim() || name.length > 130 || /[\r\n]/.test(name))) {
    throw new Error('Nome de sessão inválido.');
  }
  const label = agent === 'claude' ? 'Claude Code' : 'Codex';
  let entries;
  if (agent === 'claude') {
    const require = createRequire(import.meta.url);
    const sdkPackage = '@anthropic-ai/claude-agent-sdk';
    const optionalFolder = process.env.LOCALAPPDATA && join(process.env.LOCALAPPDATA, 'HarnessBridge', 'optional', 'claude-history');
    let sdkPath;
    try {
      sdkPath = require.resolve(sdkPackage, optionalFolder ? { paths: [optionalFolder, import.meta.dirname] } : undefined);
    } catch (error) {
      if (error.code !== 'MODULE_NOT_FOUND') throw error;
      throw new Error('O histórico do Claude Code exige a instalação separada do SDK. Consulte “Optional Claude Code history” no README do Harness Bridge.');
    }
    const sdk = pathToFileURL(sdkPath);
    const { listSessions, getSessionMessages, getSessionInfo, renameSession,
      archiveSession, unarchiveSession, deleteSession } = await import(sdk);
    if (operation) {
      const mutate = { archive: archiveSession, unarchive: unarchiveSession, delete: deleteSession }[operation];
      if (typeof mutate !== 'function') throw new Error('Atualize o harness para gerenciar esta sessão.');
      await mutate(id);
      return { session: id, operation };
    }
    if (action === 'native-target' || renaming) {
      const session = await getSessionInfo(id);
      if (!session?.cwd) throw new Error('O Claude Code não encontrou a pasta da sessão.');
      if (renaming) {
        await renameSession(id, name.trim(), { dir: session.cwd });
        return { session: id, name: name.trim() };
      }
      return { cwd: session.cwd };
    }
    entries = listing
      ? (await listSessions()).filter(session => Boolean(session.archived) === archived).slice(0, pageSize).map(session => ({
          id: session.sessionId, title: session.customTitle || session.summary, cwd: session.cwd,
          updated: session.lastModified,
        }))
      : (await getSessionMessages(id)).filter(entry => !entry.parent_tool_use_id).map(entry => ({
          role: entry.type === 'user' ? 'user' : 'agent', content: text(entry.message?.content),
        }));
  } else if (operation) {
    try { await codex(`thread/${operation}`, { threadId: id }); }
    catch (error) {
      if (error.code === -32601) throw new Error('Atualize o harness para gerenciar esta sessão.');
      throw error;
    }
    return { session: id, operation };
  } else if (action === 'native-target' || renaming) {
    const { thread } = await codex('thread/read', { threadId: id });
    if (thread.status?.type === 'active') throw new Error('Já existe uma resposta em andamento nessa sessão.');
    if (!thread.cwd) throw new Error('O Codex não encontrou a pasta da sessão.');
    if (renaming) {
      await codex('thread/name/set', { threadId: id, name: name.trim() });
      return { session: id, name: name.trim() };
    }
    return { cwd: thread.cwd };
  } else if (listing) {
    const result = await codex('thread/list', {
      limit: pageSize, sortKey: 'updated_at', archived, excludedThreadIds: [...known].slice(-100), useStateDbOnly: true,
      sourceKinds: ['cli', 'vscode', 'appServer', 'exec'],
    });
    entries = result.data.map(thread => ({
      id: thread.id, title: thread.name || thread.preview, cwd: thread.cwd, updated: thread.updatedAt * 1000,
    }));
  } else {
    let turns;
    try {
      const result = await codex('thread/turns/list', {
        threadId: id, limit: 80, sortDirection: 'desc', itemsView: 'full',
      });
      turns = result.data.toReversed();
    } catch (error) {
      if (error.code !== -32601) throw error;
      const result = await codex('thread/read', { threadId: id, includeTurns: true });
      turns = result.thread.turns;
    }
    entries = turns.flatMap(turn => (turn.items ?? []).flatMap(item => {
      if (item.type === 'userMessage') return [{ role: 'user', content: text(item.content) }];
      if (item.type === 'agentMessage') return [{ role: 'agent', content: text(item.text) }];
      return [];
    }));
  }
  if (listing) {
    return { sessions: entries.filter(entry => typeof entry.id === 'string' && uuid.test(entry.id)
      && !known.has(entry.id.toLowerCase())).map(entry => ({
      ...entry, title: sessionTitle(entry.title, `Conversa do ${label}`),
    })) };
  }
  return { messages: entries.filter(entry => entry.content).slice(-historySize).map(entry => ({
    label: entry.role === 'user' ? 'Você' : label, ...entry,
  })) };
}
