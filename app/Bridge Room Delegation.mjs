import { randomUUID } from 'node:crypto';
import { z } from 'zod';

export function roomDelegation({ models, parent, depth, budget, cwd, projectMode, canEdit, native, permissionProfile, directory, signal }, { approve, ask, emit, modelId }) {
  const jobs = new Map();
  const providers = Object.keys(models).filter(agent => ['claude', 'codex', 'gemini', 'qwen', 'deepseek'].includes(agent)
    && modelId.test(models[agent]?.model ?? ''));
  const toolResult = value => ({ content: [{ type: 'text', text: JSON.stringify(value) }] });
  const register = mcp => {
    mcp.registerTool('delegate_task', {
      description: 'Start a task in a separate child conversation. Pass the minimum task context needed. Wait for the result with delegation_status.',
      inputSchema: {
        agent: z.enum(providers),
        task: z.string().trim().min(1).max(8000),
        access: z.enum(['read-only', 'edit']).default('read-only'),
      },
    }, ({ agent, task, access }) => {
      if (budget.remaining <= 0) return toolResult({ status: 'limit_reached' });
      const edit = access === 'edit' && canEdit && ['claude', 'codex'].includes(agent);
      if (access === 'edit' && !edit) return toolResult({ status: 'edit_unavailable', detail: 'Retry with read-only access.' });
      if (edit && budget.editing) return toolResult({ status: 'edit_busy', detail: 'Wait for the current editing child.' });
      budget.remaining--;
      if (edit) budget.editing = true;
      const id = randomUUID().replaceAll('-', '');
      const controller = new AbortController();
      const childSignal = signal ? AbortSignal.any([signal, controller.signal]) : controller.signal;
      const job = { status: 'awaiting_approval', controller };
      jobs.set(id, job);
      const selection = models[agent];
      job.done = (async () => {
        const accepted = await approve('Delegar tarefa', { agent: selection.label, task, access: edit ? 'edit' : 'read-only' }, childSignal);
        if (!accepted || childSignal.aborted) return { status: childSignal.aborted ? 'cancelled' : 'declined' };
        const frame = { id, parent, agent, model: selection.model, effort: selection.effort, label: selection.label };
        job.status = 'running';
        emit({ kind: 'delegation-start', ...frame, task });
        const childCleanup = [];
        try {
          const result = await ask({
            agent, model: selection.model, effort: selection.effort, transcript: [{ role: 'user', content: task }],
            directory, workspace: cwd, projectMode, nativeTools: edit && native,
            permissionProfile: projectMode ? (edit ? permissionProfile : 'read-only') : 'default',
            signal: childSignal,
            round: id.slice(0, 12), phase: 1, solo: true, remember: true,
            delegation: depth < 1 ? { models, parent: id, depth: depth + 1, budget } : undefined,
          }, { attempts: 0 }, (tool, details, approvalSignal) => approve(tool, { child: selection.label, details }, approvalSignal ?? childSignal), childCleanup);
          emit({ kind: 'delegation-result', ...frame, reply: result.reply, session: result.session, tokenUsage: result.tokenUsage,
            projectMode, workspace: cwd, nativeTools: edit && native, permissionProfile: projectMode ? (edit ? permissionProfile : 'read-only') : 'default' });
          return { status: 'completed', result: result.reply };
        } catch (error) {
          const message = error?.message ?? '';
          const reason = agent === 'qwen' && [
            'Confira a chave em Settings → Models no Qwen Code Desktop. Para créditos do Token Plan, selecione Token Plan como provedor.',
            'O modo isolado do Qwen precisa da autenticação selecionada no Qwen Code.',
            'O modo isolado do Qwen precisa do modelo e da credencial associados ao provedor no Qwen Code.',
            'O QwenCloud informou que a cota está esgotada para a credencial usada.',
            'O QwenCloud aplicou um limite temporário de chamadas.',
            'O Qwen Code recebeu um erro de limite sem informar se é de frequência ou de cota.',
            'O Qwen Code não concluiu o envio. Confira o modelo e a autenticação no Qwen Code.',
            'O Qwen Code retornou uma resposta em formato inesperado.',
            'O Qwen Code encerrou a rodada sem resposta.',
          ].includes(message) ? message : undefined;
          emit({ kind: 'delegation-result', ...frame, failed: true, cancelled: childSignal.aborted, reason });
          return { status: childSignal.aborted ? 'cancelled' : 'failed', ...(reason && { result: reason }) };
        } finally {
          for (const finish of childCleanup.reverse()) await finish();
        }
      })().then(outcome => {
        Object.assign(job, outcome);
        return outcome;
      }).finally(() => { if (edit) budget.editing = false; });
      return toolResult({ id, status: job.status });
    });
    mcp.registerTool('cancel_delegation', {
      description: 'Cancel an unfinished task delegated from this conversation.',
      inputSchema: { id: z.string() },
    }, ({ id }) => {
      const job = jobs.get(id);
      if (!job) return toolResult({ status: 'unknown_task' });
      if (!['running', 'awaiting_approval'].includes(job.status)) return toolResult({ status: job.status });
      job.controller.abort();
      return toolResult({ status: 'cancelling' });
    });
    mcp.registerTool('delegation_status', {
      description: 'Retrieve a task status and its result. With wait=true, wait up to ten seconds before checking again.',
      inputSchema: { id: z.string(), wait: z.boolean().default(false) },
      annotations: { readOnlyHint: true },
    }, async ({ id, wait }) => {
      const job = jobs.get(id);
      if (!job) return toolResult({ status: 'unknown_task' });
      if (wait && ['running', 'awaiting_approval'].includes(job.status)) {
        let timer;
        await Promise.race([job.done, new Promise(resolve => { timer = setTimeout(resolve, 10_000); })]);
        clearTimeout(timer);
      }
      return toolResult({ id, status: job.status, result: job.result });
    });
  };
  return { register, providers, async finish() { await Promise.allSettled([...jobs.values()].map(job => job.done)); } };
}
