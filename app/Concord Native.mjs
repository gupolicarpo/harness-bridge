import { spawn } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { createInterface } from 'node:readline';

async function connect(executable, args, options, timeout, work) {
  const child = spawn(executable, args, { ...options, stdio: ['pipe', 'pipe', 'ignore'] });
  const lines = createInterface({ input: child.stdout });
  let connection;
  const stopped = new Promise((_, reject) => {
    child.once('error', reject);
    child.once('close', () => reject(new Error('O harness encerrou a sessão antes de responder.')));
    connection = setTimeout(() => reject(new Error('O tempo de resposta do harness acabou.')), timeout);
  });
  child.stdin.on('error', () => {});
  const send = frame => child.stdin.write(JSON.stringify(frame) + '\n');
  const receive = handler => lines.on('line', line => {
    try { handler(JSON.parse(line)); }
    catch { /* The CLI may also print informational lines. */ }
  });
  try { return await Promise.race([stopped, work(send, receive)]); }
  finally {
    clearTimeout(connection);
    lines.close();
    child.stdin.end();
    child.kill();
  }
}

export function claudeTokenUsage(result, assistant) {
  const modelUsage = result.modelUsage ?? {};
  const models = Object.values(modelUsage);
  const limit = modelUsage[assistant?.model]?.contextWindow ?? (models.length === 1 ? models[0].contextWindow : undefined);
  const usage = assistant?.usage;
  if (!Number.isSafeInteger(usage?.input_tokens)) return undefined;
  const used = usage.input_tokens + (usage.cache_creation_input_tokens ?? 0)
    + (usage.cache_read_input_tokens ?? 0) + (usage.output_tokens ?? 0);
  return { used, limit };
}

export function codexTokenUsage(usage) {
  if (!Number.isSafeInteger(usage?.last?.totalTokens)) return undefined;
  return { used: usage.last.totalTokens, limit: usage.modelContextWindow };
}

export async function claudeNative(executable, args, options, timeout, prompt, images, approve) {
  const content = [{ type: 'text', text: prompt }];
  for (const path of images) {
    const data = (await readFile(path)).toString('base64');
    content.push({ type: 'image', source: { type: 'base64', media_type: 'image/jpeg', data } });
  }
  return connect(executable, args, options, timeout, (send, receive) => new Promise((resolve, reject) => {
    let inventory;
    let reply;
    let inventoryTimer;
    let assistant;
    receive(message => {
      if (message.type === 'control_response') {
        const { request_id: id, subtype, response } = message.response ?? {};
        if (id === 'initialize') {
          if (subtype !== 'success') { reject(new Error('O Claude Code recusou a inicialização.')); return; }
          send({ type: 'user', message: { role: 'user', content }, parent_tool_use_id: null });
        } else if (id === 'concord-inventory' && reply) {
          clearTimeout(inventoryTimer);
          if (inventory && Array.isArray(response?.memoryFiles)) {
            inventory.instructions = response.memoryFiles.map(file => file.path);
          }
          resolve(reply);
        }
      } else if (message.type === 'control_request') {
        const answer = response => send({
          type: 'control_response', response: { subtype: 'success', request_id: message.request_id, response },
        });
        const request = message.request;
        if (request?.subtype !== 'can_use_tool') {
          send({ type: 'control_response', response: {
            subtype: 'error', request_id: message.request_id, error: 'Interação não disponível na sala.',
          } });
          return;
        }
        const tool = request.tool_name ?? 'Ferramenta';
        const details = request.input ?? {};
        void approve(tool, details).then(allowed => answer(allowed
          ? { behavior: 'allow', updatedInput: details }
          : { behavior: 'deny', message: 'A autorização não foi concedida na sala.' }));
      } else if (message.type === 'system' && message.subtype === 'init') {
        inventory = {
          tools: message.tools, skills: message.skills, plugins: message.plugins?.map(plugin => plugin.name ?? plugin),
          mcp: message.mcp_servers?.filter(server => server.status === 'connected').map(server => server.name),
        };
      } else if (message.type === 'assistant' && message.message?.usage) {
        assistant = message.message;
      } else if (message.type === 'result') {
        if (message.is_error || !message.result?.trim()) {
          reject(new Error(message.result || 'O Claude Code não respondeu.'));
        } else {
          reply = { reply: message.result.trim(), session: message.session_id, inventory, tokenUsage: claudeTokenUsage(message, assistant) };
          inventoryTimer = setTimeout(() => resolve(reply), 1500);
          send({ type: 'control_request', request_id: 'concord-inventory',
            request: { subtype: 'get_context_usage', detail: 'summary' } });
        }
      }
    });
    send({ type: 'control_request', request_id: 'initialize', request: { subtype: 'initialize' } });
  }));
}

export async function codexNative(executable, args, options, timeout, request, approve) {
  return connect(executable, args, options, timeout, async (send, receive) => {
    let sequence = 0;
    const pending = new Map();
    const changes = new Map();
    let threadId;
    let reply;
    let compacted = false;
    let tokenUsage;
    let resolved;
    const completion = new Promise(resolve => { resolved = resolve; });
    function rpc(method, params) {
      const id = ++sequence;
      return new Promise((resolve, reject) => {
        pending.set(id, { resolve, reject });
        send({ id, method, params });
      });
    }
    async function answerServer(message) {
      const { id, method, params = {} } = message;
      const respond = result => send({ id, result });
      if (method === 'item/commandExecution/requestApproval' || method === 'item/fileChange/requestApproval') {
        const command = method === 'item/commandExecution/requestApproval';
        const details = command ? params : { ...params, changes: changes.get(params.itemId) };
        const canAccept = !params.availableDecisions || params.availableDecisions.includes('accept');
        const allowed = canAccept && await approve(command ? 'Executar comando' : 'Alterar arquivos', details);
        respond({ decision: allowed ? 'accept' : 'decline' });
      } else if (method === 'item/permissions/requestApproval') {
        const { network, fileSystem } = params.permissions ?? {};
        const allowed = (network || fileSystem) && await approve('Conceder permissões até o fim da rodada', params);
        const permissions = allowed ? { ...(network && { network }), ...(fileSystem && { fileSystem }) } : {};
        respond({ permissions, scope: 'turn' });
      } else if (method === 'mcpServer/elicitation/request') {
        const confirmation = params.mode === 'form' && params.requestedSchema
          && !Object.keys(params.requestedSchema.properties ?? {}).length;
        // The private room server asks for the user's approval with the exact child task and access.
        const roomDelegation = request.roomDelegationServer && params.serverName === request.roomDelegationServer;
        const allowed = confirmation && (roomDelegation || await approve('Confirmar solicitação do MCP', {
          servidor: params.serverName, mensagem: params.message,
        }));
        respond({ action: allowed ? 'accept' : 'decline', content: allowed ? {} : null, _meta: null });
      } else {
        send({ id, error: { code: -32601, message: 'Este tipo de interação não está disponível na sala.' } });
      }
    }
    receive(message => {
      if (message.method && message.id !== undefined) { void answerServer(message); return; }
      const call = pending.get(message.id);
      if (call) {
        pending.delete(message.id);
        if (message.error) call.reject(new Error(message.error.message));
        else call.resolve(message.result);
        return;
      }
      const { threadId: target, item, turn } = message.params ?? {};
      if (!threadId || target !== threadId) return;
      if (message.method === 'item/started' && item?.type === 'fileChange') changes.set(item.id, item.changes);
      if (message.method === 'item/completed' && item?.type === 'agentMessage') reply = item.text;
      if (message.method === 'item/completed' && item?.type === 'contextCompaction') compacted = true;
      if (message.method === 'thread/tokenUsage/updated') tokenUsage = codexTokenUsage(message.params.tokenUsage);
      if (message.method === 'turn/completed') resolved(turn);
    });
    await rpc('initialize', { clientInfo: { name: 'harness_bridge', title: 'Harness Bridge', version: '1.0.0' } });
    send({ method: 'initialized' });
    const auth = await rpc('account/read', { refreshToken: false });
    if (auth.account?.type !== 'chatgpt') throw new Error('O servidor local do Codex não confirmou o login com ChatGPT.');
    const inheritPermissions = request.permissionProfile === 'harness' && !request.compact;
    const base = {
      cwd: options.cwd, model: request.model, ...(!request.existingOnly && { modelProvider: 'openai' }),
      ...(!inheritPermissions && {
        approvalsReviewer: 'user',
        sandbox: request.compact || request.permissionProfile === 'review' ? 'read-only' : 'workspace-write',
      }),
      ...(request.compact && { approvalPolicy: 'never' }),
      ...(request.permissionProfile === 'review' && { approvalPolicy: 'on-request' }),
      config: request.config,
    };
    const start = () => rpc('thread/start', { ...base, ephemeral: !request.remember });
    let thread;
    if (request.session) {
      try { thread = await rpc('thread/resume', { ...base, threadId: request.session, excludeTurns: true }); }
      catch (error) {
        if (request.existingOnly || request.compact || !/not found|no rollout/i.test(error.message)) throw error;
      }
    }
    const resumed = Boolean(thread);
    if (request.existingOnly && thread?.thread.id !== request.session) {
      throw new Error('O Codex não confirmou a sessão original.');
    }
    thread ??= await start();
    if (thread.modelProvider !== 'openai' || (!inheritPermissions && thread.approvalsReviewer !== 'user')) {
      throw new Error('O Codex não confirmou o provedor ou o encaminhamento de aprovação da sala.');
    }
    if (request.permissionProfile === 'review' && (thread.sandbox?.type !== 'readOnly' || thread.approvalPolicy !== 'on-request')) {
      throw new Error('O Codex não confirmou o modo de aprovação selecionado na sala.');
    }
    if (request.permissionProfile === 'workspace' && thread.sandbox?.type !== 'workspaceWrite') {
      throw new Error('O Codex não confirmou a edição dentro da pasta.');
    }
    threadId = thread.thread.id;
    if (request.compact) {
      await rpc('thread/compact/start', { threadId });
      const turn = await completion;
      if (turn.status !== 'completed' || !compacted) {
        throw new Error(turn.error?.message || 'O Codex não confirmou a compactação.');
      }
      return;
    }
    const { prompt, images } = await request.input(resumed);
    const input = [{ type: 'text', text: prompt, text_elements: [] },
      ...images.map(path => ({ type: 'localImage', path }))];
    request.onTurn();
    await rpc('turn/start', { threadId, input, effort: request.effort });
    const turn = await completion;
    if (turn.status !== 'completed' || !reply?.trim()) {
      throw new Error(turn.error?.message || 'O Codex encerrou a rodada sem responder.');
    }
    const inventory = { instructions: thread.instructionSources };
    let inventoryTimer;
    const queries = Promise.allSettled([
      rpc('skills/list', { cwds: [options.cwd] }).then(result => {
        inventory.skills = result.data.flatMap(entry => entry.skills.filter(skill => skill.enabled).map(skill => skill.name));
      }),
      rpc('plugin/list', { cwds: [options.cwd], marketplaceKinds: ['local'] }).then(result => {
        inventory.plugins = result.marketplaces.flatMap(market => market.plugins.filter(plugin => plugin.enabled).map(plugin => plugin.name));
      }),
      rpc('mcpServerStatus/list', { threadId, detail: 'toolsAndAuthOnly' }).then(result => {
        inventory.mcp = result.data.filter(server => Object.keys(server.tools ?? {}).length).map(server => server.name);
      }),
    ]);
    try { await Promise.race([queries, new Promise(resolve => { inventoryTimer = setTimeout(resolve, 4000); })]); }
    finally { clearTimeout(inventoryTimer); }
    return { reply: reply.trim(), session: threadId, inventory, tokenUsage };
  });
}
