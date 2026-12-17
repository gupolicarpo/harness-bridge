import { mkdtemp, mkdir, readFile, rm, rmdir, stat, writeFile } from 'node:fs/promises';
import { basename, isAbsolute, join } from 'node:path';

const serverName = /^[a-zA-Z0-9_-]{1,48}$/;
const toolName = /^[a-zA-Z0-9_.-]{1,100}$/;

async function readLimited(path, limit) {
  if (!isAbsolute(path) || (await stat(path)).size > limit) {
    throw new Error('Arquivo de extensão inválido ou grande demais.');
  }
  return (await readFile(path, 'utf8')).replace(/^\uFEFF/, '');
}

export async function roomExtensions(entries = []) {
  const servers = {};
  const blocked = [];
  const skills = [];
  for (const entry of entries) {
    if (entry.kind === 'skill') {
      if (!entry.enabled) continue;
      if (basename(entry.path).toLowerCase() !== 'skill.md') throw new Error('Selecione um arquivo SKILL.md.');
      const content = await readLimited(entry.path, 64_000);
      skills.push({ name: entry.name, content });
      continue;
    }
    if (entry.kind !== 'mcp' || !serverName.test(entry.name)) throw new Error('Nome de servidor MCP inválido.');
    const alias = 'bridge_' + entry.name;
    if (!entry.enabled) { blocked.push(alias); continue; }
    const config = JSON.parse(await readLimited(entry.path, 160_000)).mcpServers?.[entry.name];
    if (!config) throw new Error(`Servidor ${entry.name} não encontrado no arquivo MCP.`);
    const { command, args, env, headers, autoApprove = [] } = config;
    const url = config.url ?? config.serverUrl;
    if (!Array.isArray(autoApprove) || autoApprove.some(tool => !toolName.test(tool))) {
      throw new Error(`Lista autoApprove inválida para ${entry.name}.`);
    }
    if (command && !url) servers[alias] = { command, args: args ?? [], ...(env && { env }), autoApprove };
    else if (typeof url === 'string' && ['http:', 'https:'].includes(new URL(url).protocol)) {
      servers[alias] = { url, ...(headers && { headers }), autoApprove };
    } else throw new Error(`Transporte MCP inválido para ${entry.name}.`);
  }
  return { servers, blocked, skills };
}

export function claudeMcp(servers) {
  return Object.fromEntries(Object.entries(servers).map(([name, { autoApprove, url, ...config }]) => [
    name, url ? { type: 'http', url, ...config } : { type: 'stdio', ...config },
  ]));
}

export function codexMcpArgs(servers, blocked) {
  const overrides = blocked.map(name => ['-c', `mcp_servers.${name}={command="node",enabled=false}`]);
  function toml(value) {
    if (Array.isArray(value)) return `[${value.map(toml).join(',')}]`;
    if (typeof value === 'object' && value !== null) {
      return `{${Object.entries(value).map(([key, item]) => `${JSON.stringify(key)}=${toml(item)}`).join(',')}}`;
    }
    return JSON.stringify(value);
  }
  for (const [name, { headers, autoApprove, ...config }] of Object.entries(servers)) {
    const values = { ...config, ...(headers && { http_headers: headers }), enabled: true };
    for (const [key, value] of Object.entries(values)) {
      overrides.push(['-c', `mcp_servers.${name}.${key}=${toml(value)}`]);
    }
    if (autoApprove.length) {
      for (const tool of autoApprove) {
        overrides.push(['-c', `mcp_servers.${name}.tools.${JSON.stringify(tool)}.approval_mode="approve"`]);
      }
    }
  }
  return overrides.flat();
}

export async function withGeminiMcp(directory, servers, run) {
  if (!Object.keys(servers).length) return run(null);
  const root = await mkdtemp(join(directory, 'gemini-mcp-'));
  const configDir = join(root, '.agents');
  const configFile = join(configDir, 'mcp_config.json');
  try {
    const config = Object.fromEntries(Object.entries(servers).map(([name, { autoApprove, url, ...server }]) => [
      name, url ? { serverUrl: url, ...server } : server,
    ]));
    await mkdir(configDir);
    await writeFile(configFile, JSON.stringify({ mcpServers: config }));
    return await run(root);
  } finally {
    await rm(configFile, { force: true });
    await rmdir(configDir).catch(error => { if (error.code !== 'ENOENT') throw error; });
    await rmdir(root);
  }
}
