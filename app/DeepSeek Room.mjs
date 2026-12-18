import { spawn } from 'node:child_process';
import { access } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';

const patch = fileURLToPath(new URL('./DeepSeek Room.patch.yml', import.meta.url));

export function deepSeekHistoryServers(capabilities, url) {
  return capabilities?.mcpCapabilities?.http === true && url
    ? [{ type: 'http', name: 'bridge_room_history', url, headers: [] }]
    : [];
}

export async function deepSeekReply({ model, effort, session, prepareInput, options, timeout, research = false, historyUrl }) {
  const roaming = process.env.APPDATA || join(homedir(), 'AppData', 'Roaming');
  const cli = join(roaming, 'npm', 'node_modules', '@deepseek-ai', 'dsh', 'lib', 'bin.js');
  try { await access(cli); }
  catch { throw new Error('Instale o DeepSeek Harness (DSH) para usar o DeepSeek na sala.'); }

  const env = Object.fromEntries(Object.entries(options.env).filter(([key]) => !/^DEEPSEEK_API_KEY$/i.test(key)));
  const child = spawn(process.execPath, [cli, '--profile', 'acp', '--patch', patch], {
    ...options, env: { ...env, DSH_PERMISSION_MODE: 'read-only' }, stdio: ['pipe', 'pipe', 'pipe'],
  });
  const lines = createInterface({ input: child.stdout });
  const pending = new Map();
  let nextId = 0;
  let activeSession, failure;
  const answer = [];
  const webCalls = new Set();
  let usedWeb = false;
  child.stderr.resume(); // Diagnostics can include local configuration. Never echo them into the room.

  function fail(error) {
    failure ??= error;
    for (const { reject } of pending.values()) reject(failure);
    pending.clear();
  }
  child.stdin.on('error', () => fail(new Error('A conexão local com o DeepSeek foi encerrada.')));
  child.on('error', () => fail(new Error('Não foi possível iniciar o DeepSeek Harness.')));
  child.on('close', () => fail(new Error('O DeepSeek Harness encerrou a conexão.')));
  const timer = setTimeout(() => {
    fail(new Error('O tempo de resposta do DeepSeek acabou.'));
    child.kill();
  }, timeout);

  function write(message) {
    child.stdin.write(JSON.stringify({ jsonrpc: '2.0', ...message }) + '\n');
  }
  function request(method, params) {
    if (failure) return Promise.reject(failure);
    const id = ++nextId;
    return new Promise((resolve, reject) => {
      pending.set(id, { resolve, reject });
      write({ id, method, params });
    });
  }
  lines.on('line', line => {
    let message;
    try { message = JSON.parse(line); }
    catch { return; }
    if (message.method && message.id != null) {
      if (message.method === 'session/request_permission') {
        write({ id: message.id, result: { outcome: { outcome: 'cancelled' } } });
      } else {
        write({ id: message.id, error: { code: -32601, message: 'Unsupported client request' } });
      }
    } else if (message.method === 'session/update' && message.params?.sessionId === activeSession) {
      const { update } = message.params;
      if (update?.sessionUpdate === 'agent_message_chunk' && update.content?.type === 'text') {
        answer.push(update.content.text);
      } else if (research && update?.sessionUpdate === 'tool_call' && ['web_search', 'web_fetch'].includes(update.title)) {
        webCalls.add(update.toolCallId);
      } else if (research && update?.sessionUpdate === 'tool_call_update' && webCalls.has(update.toolCallId)
          && update.status === 'completed' && /https?:\/\//i.test(JSON.stringify(update.content ?? []))) {
        usedWeb = true;
      }
    } else if (pending.has(message.id)) {
      const { resolve, reject } = pending.get(message.id);
      pending.delete(message.id);
      if (message.error) reject(new Error(String(message.error.message ?? 'ACP request failed')));
      else resolve(message.result);
    }
  });

  try {
    const { agentCapabilities } = await request('initialize', { protocolVersion: 1, clientCapabilities: {} });
    const mcpServers = deepSeekHistoryServers(agentCapabilities, historyUrl);
    const workspace = { cwd: options.cwd, mcpServers };
    let room;
    let resumed = Boolean(session);
    if (resumed) {
      try { room = await request('session/resume', { ...workspace, sessionId: session }); }
      catch (error) {
        if (!/session is not resumable|session cwd does not match/i.test(error.message)) throw error;
        resumed = false;
      }
    }
    if (!resumed) room = await request('session/new', workspace);
    activeSession = resumed ? session : room.sessionId;
    let configs = room.configOptions ?? [];
    const selector = configs.find(config => config.category === 'model');
    const target = JSON.stringify(['deepseek-account', model]);
    if (!selector?.options?.find(group => group.group === 'deepseek-account')?.options?.some(option => option.value === target)) {
      throw new Error('Modelo indisponível na conta DeepSeek. Confira a conta e os modelos na interface do DeepSeek Harness.');
    }
    if (selector.currentValue !== target) {
      ({ configOptions: configs } = await request('session/set_config_option', {
        sessionId: activeSession, configId: selector.id, value: target,
      }));
    }
    if (effort && effort !== 'default') {
      const reasoning = configs?.find(config => config.category === 'thought_level');
      if (!reasoning?.options?.some(option => option.value === effort)) {
        throw new Error('Este nível de esforço não está disponível para o modelo DeepSeek.');
      }
      if (reasoning.currentValue !== effort) await request('session/set_config_option', {
        sessionId: activeSession, configId: reasoning.id, value: effort,
      });
    }
    const { prompt, images } = await prepareInput(resumed, mcpServers.length > 0);
    const text = images.length ? prompt + '\nNesta integração você recebe apenas a parte textual dos anexos.' : prompt;
    const result = await request('session/prompt', { sessionId: activeSession, prompt: [{ type: 'text', text }] });
    const reply = answer.join('').trim();
    if (!reply || !['end_turn', 'max_tokens'].includes(result?.stopReason)) {
      throw new Error('O DeepSeek encerrou a rodada sem resposta. Confira o login e a cota da sua conta no DeepSeek Harness.');
    }
    await request('session/close', { sessionId: activeSession }).catch(() => {});
    return { reply, session: activeSession, ...(research ? { usedWeb } : {}) };
  } catch (error) {
    if (/401|unauthorized|authentication|credential|not logged in/i.test(error.message)) {
      throw new Error('Entre com sua conta na interface do DeepSeek Harness antes de usar a sala.');
    }
    if (/429|rate.limit|quota/i.test(error.message)) {
      throw new Error('A conta DeepSeek atingiu um limite. Confira a cota no DeepSeek Harness.');
    }
    if (/^(O |A conexão|Modelo |Este |Não foi)/.test(error.message)) throw error;
    throw new Error('O DeepSeek Harness não concluiu a rodada. Confira a conta e a configuração do DeepSeek.');
  } finally {
    clearTimeout(timer);
    lines.close();
    child.stdin.end();
    child.kill();
  }
}
