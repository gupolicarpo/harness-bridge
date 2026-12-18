import { randomBytes } from 'node:crypto';
import { createServer } from 'node:http';
import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { StreamableHTTPServerTransport } from '@modelcontextprotocol/sdk/server/streamableHttp.js';
import { z } from 'zod';

const roles = new Set(['user', 'assistant', 'claude', 'codex', 'gemini', 'qwen', 'deepseek']);
const normalized = text => text.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();

export async function startRoomHistory(messages, registerTools) {
  const entries = messages.filter(message => roles.has(message?.role) && typeof message.content === 'string')
    .map(({ role, label, content }, index) => ({ number: index + 1, role, label, content, searchable: normalized(content) }));
  const path = '/' + randomBytes(24).toString('hex');
  const http = createServer(async (req, res) => {
    if (req.url !== path || req.headers.origin || req.headers.host !== `127.0.0.1:${http.address().port}`) {
      res.writeHead(404).end();
      return;
    }
    if (req.method !== 'POST') {
      res.writeHead(405, { Allow: 'POST' }).end();
      return;
    }
    const mcp = new McpServer({ name: 'bridge_room_history', version: '1.0.0' });
    if (entries.length) mcp.registerTool('search_history', {
      description: 'Read only the history supplied for the current conversation. Search a word or phrase, or page backward through messages using before. Ask for older messages only when needed.',
      inputSchema: { query: z.string().trim().min(1).max(240).optional(), before: z.number().int().positive().optional() },
      annotations: { readOnlyHint: true, openWorldHint: false },
    }, ({ query, before }) => {
      const phrase = query ? normalized(query) : '';
      const matches = [];
      for (let i = Math.min(before ? before - 2 : entries.length - 1, entries.length - 1); i >= 0; i--) {
        const { number, role, label, content, searchable } = entries[i];
        const match = searchable.indexOf(phrase);
        if (match < 0) continue;
        const start = Math.max(0, match - 400);
        matches.push({ number, role, label, excerpt: content.slice(start, start + 1400), truncated: start > 0 || content.length > start + 1400 });
        if (matches.length === 5) break;
      }
      return { content: [{ type: 'text', text: JSON.stringify({ matches, nextBefore: matches.length === 5 ? matches.at(-1).number : null }) }] };
    });
    registerTools?.(mcp);
    const transport = new StreamableHTTPServerTransport({ enableJsonResponse: true });
    res.once('close', () => { void mcp.close(); });
    try {
      await mcp.connect(transport);
      await transport.handleRequest(req, res);
    } catch {
      if (!res.headersSent) res.writeHead(500).end();
      else res.end();
    }
  });
  await new Promise((resolve, reject) => {
    http.once('error', reject);
    http.listen(0, '127.0.0.1', resolve);
  });
  return {
    url: `http://127.0.0.1:${http.address().port}${path}`,
    close() { http.close(); http.closeAllConnections(); },
  };
}
