import { mkdtemp, mkdir, open, readFile, rename, rm, rmdir, stat, writeFile } from 'node:fs/promises';
import { basename, dirname, isAbsolute, join } from 'node:path';
import { homedir } from 'node:os';
import { randomUUID } from 'node:crypto';
import { isDeepStrictEqual } from 'node:util';

const serverName = /^[a-zA-Z0-9_-]{1,48}$/;
const toolName = /^[a-zA-Z0-9_.-]{1,100}$/;

async function readLimited(path, limit) {
  if (!isAbsolute(path) || (await stat(path)).size > limit) {
    throw new Error('Arquivo de extensão inválido ou grande demais.');
  }
  return (await readFile(path, 'utf8')).replace(/^\uFEFF/, '');
}

export async function readMcpJson(path) {
  try {
    const source = await readLimited(path, 2_000_000);
    return source.trim() ? JSON.parse(source) : {};
  } catch (error) {
    if (error.code === 'ENOENT') return {};
    throw error;
  }
}

function target(config) {
  if (config.url || config.serverUrl || config.httpUrl) {
    try {
      const url = new URL(config.url ?? config.serverUrl ?? config.httpUrl);
      url.hash = '';
      return ['url', url.href];
    } catch { return null; }
  }
  if (!config.command) return null;
  let command = config.command;
  if (process.platform === 'win32') command = command.replaceAll('\\', '/').toLowerCase();
  return ['stdio', command, config.args ?? []];
}

function credentials(config) {
  const headers = config.headers ?? config.http_headers;
  return {
    headers: Object.fromEntries(Object.entries(headers ?? {}).map(([key, value]) => [key.toLowerCase(), value])),
    env: config.env ?? {},
    extra: Boolean(config.cwd || config.bearer_token_env_var || config.headersHelper || config.http_headers_helper ||
      Object.keys(config.env_http_headers ?? {}).length || config.env_vars?.length),
  };
}

export function nativeMcpEntries(config, scope) {
  return Object.entries(config ?? {}).filter(([, value]) => value && typeof value === 'object').map(([name, value]) => ({
    name, scope, config: value,
    enabled: value.enabled !== false && value.disabled !== true,
  }));
}

export async function geminiMcpCatalog(cwd, home = homedir()) {
  const global = (await readMcpJson(join(home, '.gemini', 'config', 'mcp_config.json'))).mcpServers;
  const local = (await readMcpJson(join(cwd, '.agents', 'mcp_config.json'))).mcpServers;
  const project = nativeMcpEntries(local, 'project');
  return [...project, ...nativeMcpEntries(global, 'user').filter(item => !Object.hasOwn(local ?? {}, item.name))];
}

function qwenSettings(folder) {
  return join(folder, '.qwen', 'settings.json');
}

function matchesMcpPattern(name, pattern) {
  if (typeof pattern !== 'string') return false;
  const escaped = pattern.replace(/[.+^$|()[\]{}\\]/g, '\\$&').replaceAll('*', '.*').replaceAll('?', '.');
  return new RegExp('^' + escaped + '$').test(name);
}

export async function qwenMcpCatalog(cwd, home = homedir(), env = process.env, includeShadowed = false) {
  const system = env.QWEN_CODE_SYSTEM_SETTINGS_PATH ||
    (process.platform === 'win32' ? join(env.ProgramData || 'C:/ProgramData', 'qwen-code', 'settings.json')
      : process.platform === 'darwin' ? '/Library/Application Support/QwenCode/settings.json' : '/etc/qwen-code/settings.json');
  const [personal, project, projectFile, managed] = await Promise.all([
    readMcpJson(qwenSettings(home)), readMcpJson(qwenSettings(cwd)),
    readMcpJson(join(cwd, '.mcp.json')), readMcpJson(system),
  ]);
  const layers = [
    ...nativeMcpEntries(managed.mcpServers, 'managed'),
    ...nativeMcpEntries(project.mcpServers, 'project'),
    ...nativeMcpEntries(projectFile.mcpServers, 'project'),
    ...nativeMcpEntries(personal.mcpServers, 'user'),
  ];
  return layers.flatMap((item, index) => {
    const shadowed = layers.slice(0, index).some(other => other.name === item.name);
    if (shadowed && !includeShadowed) return [];
    const scope = item.scope;
    const owner = scope === 'project' ? project : personal;
    const exclusions = [personal, project, managed].flatMap(settings => settings.mcp?.excluded ?? []);
    const guarded = [personal, project, managed].some(settings => Array.isArray(settings.mcp?.allowed)
      && !settings.mcp.allowed.some(pattern => matchesMcpPattern(item.name, pattern)));
    const suppressed = item.enabled === false || guarded || exclusions.some(pattern => matchesMcpPattern(item.name, pattern));
    const externalExclusion = [personal, project, managed].some(settings => (settings.mcp?.excluded ?? [])
      .some(pattern => matchesMcpPattern(item.name, pattern) && (settings !== owner || pattern !== item.name)));
    return [{ ...item, enabled: !suppressed, writable: !shadowed && scope !== 'managed' && item.enabled !== false
      && !guarded && !externalExclusion, controlScope: scope }];
  });
}

function claudeProfile(home, env) {
  return env.CLAUDE_CONFIG_DIR ? join(env.CLAUDE_CONFIG_DIR, '.claude.json') : join(home, '.claude.json');
}

function claudeProjectKey(cwd, projects) {
  const normalize = value => process.platform === 'win32' ? value.replaceAll('\\', '/').toLowerCase() : value;
  return Object.keys(projects).find(key => normalize(key) === normalize(cwd)) ?? cwd.replaceAll('\\', '/');
}

export async function claudeMcpCatalog(cwd, home = homedir(), env = process.env) {
  const profile = await readMcpJson(claudeProfile(home, env));
  const managedDir = process.platform === 'win32' ? join(env.ProgramFiles || 'C:/Program Files', 'ClaudeCode')
    : process.platform === 'darwin' ? '/Library/Application Support/ClaudeCode' : '/etc/claude-code';
  const [managed, policy] = await Promise.all([
    readMcpJson(join(managedDir, 'managed-mcp.json')), readMcpJson(join(managedDir, 'managed-settings.json')),
  ]);
  const all = [...nativeMcpEntries(profile.mcpServers, 'user'),
    ...nativeMcpEntries(managed.mcpServers, 'managed'), ...nativeMcpEntries(policy.managedMcpServers, 'managed')];
  const paths = [];
  for (let folder = cwd;; folder = dirname(folder)) {
    paths.unshift(folder);
    if (folder === dirname(folder)) break;
  }
  for (const folder of paths) {
    const project = await readMcpJson(join(folder, '.mcp.json'));
    all.push(...nativeMcpEntries(project.mcpServers, 'project').map(item => ({ ...item, enabled: null })));
  }
  const projects = profile.projects ?? {};
  const current = projects[claudeProjectKey(cwd, projects)];
  all.push(...nativeMcpEntries(current?.mcpServers, 'local'));
  const disabled = current?.disabledMcpServers ?? [];
  const settings = disabled.length ? await Promise.all([
    readMcpJson(join(env.CLAUDE_CONFIG_DIR || join(home, '.claude'), 'settings.json')),
    ...paths.flatMap(folder => ['settings.json', 'settings.local.json']
      .map(file => readMcpJson(join(folder, '.claude', file)))),
  ]) : [];
  const restricted = Boolean(Object.keys(managed).length) || [policy, ...settings].some(config =>
    config.allowManagedMcpServersOnly || config.allowedMcpServers || config.deniedMcpServers ||
    [...(config.permissions?.deny ?? []), ...(config.permissions?.ask ?? [])].some(rule => /^mcp(?:__|\b)/i.test(rule)));
  return all.map(item => {
    const writable = item.scope !== 'managed' && item.enabled !== false
      && all.filter(other => other.name.toLowerCase() === item.name.toLowerCase()).length === 1;
    const personallyDisabled = disabled.includes(item.name);
    return { ...item, enabled: item.enabled !== false && !personallyDisabled, controlScope: 'project',
      writable, personallyDisabled: writable && personallyDisabled && !restricted };
  });
}

async function editNativeMcpJson(path, update) {
  await mkdir(dirname(path), { recursive: true });
  const lockPath = path + '.bridge-mcp.lock';
  const lock = await open(lockPath, 'wx');
  const temp = path + '.' + randomUUID() + '.tmp';
  try {
    const snapshot = await readFile(path, 'utf8').catch(error => {
      if (error.code !== 'ENOENT') throw error;
      return null;
    });
    const data = (snapshot ?? '').replace(/^\uFEFF/, '').trim();
    const settings = data ? JSON.parse(data) : {};
    const updated = await update(settings);
    if (!updated) return;
    await writeFile(temp, JSON.stringify(updated, null, 2) + '\n', { flag: 'wx', mode: 0o600 });
    const current = await readFile(path, 'utf8').catch(error => {
      if (error.code !== 'ENOENT') throw error;
      return null;
    });
    if (current !== snapshot) throw new Error('O harness alterou a configuração durante a operação. Atualize a lista.');
    await rename(temp, path);
  } finally {
    await lock.close();
    await Promise.all([rm(temp, { force: true }), rm(lockPath, { force: true })]);
  }
}

export function nativeMcpRegistration(catalog, name, url) {
  const endpoint = target({ url });
  const relevant = catalog.filter(item => item.name.toLowerCase() === name.toLowerCase()
    || isDeepStrictEqual(target(item.config), endpoint));
  if (!relevant.length) return null;
  if (relevant.length === 1 && isDeepStrictEqual(target(relevant[0].config), endpoint)) return relevant[0];
  throw new Error('Já existe um MCP com este nome ou endereço no harness. Revise as conexões existentes.');
}

export async function addClaudeMcp(cwd, name, url, register, home = homedir(), env = process.env) {
  let existing;
  await editNativeMcpJson(claudeProfile(home, env), async () => {
    existing = nativeMcpRegistration(await claudeMcpCatalog(cwd, home, env), name, url);
    if (!existing) await register();
  });
  return existing;
}

export async function addQwenMcp(cwd, name, url, home = homedir(), env = process.env) {
  let existing;
  await editNativeMcpJson(qwenSettings(home), async settings => {
    existing = nativeMcpRegistration(await qwenMcpCatalog(cwd, home, env, true), name, url);
    if (existing) return;
    return { ...settings, mcpServers: { ...settings.mcpServers, [name]: { httpUrl: url } } };
  });
  return existing;
}

export async function toggleQwenMcp(cwd, name, scope, enabled, home = homedir(), env = process.env) {
  const path = qwenSettings(scope === 'project' ? cwd : home);
  await editNativeMcpJson(path, async settings => {
    const item = (await qwenMcpCatalog(cwd, home, env)).find(entry => entry.name === name);
    if (!item?.writable || item.scope !== scope) throw new Error('O Qwen Code gerencia este bloqueio em outro escopo.');
    const excluded = (settings.mcp?.excluded ?? []).filter(entry => entry !== name);
    return { ...settings, mcp: { ...settings.mcp, excluded: enabled ? excluded : [...excluded, name] } };
  });
}

export async function toggleClaudeMcp(cwd, name, enabled, home = homedir(), env = process.env) {
  await editNativeMcpJson(claudeProfile(home, env), async settings => {
    const item = (await claudeMcpCatalog(cwd, home, env)).find(entry => entry.name === name);
    if (!item?.writable) throw new Error('A configuração do MCP mudou no Claude Code. Atualize a lista.');
    const projects = settings.projects ?? {};
    const key = claudeProjectKey(cwd, projects);
    const project = projects[key] ?? {};
    const disabled = (project.disabledMcpServers ?? []).filter(entry => entry !== name);
    return { ...settings, projects: { ...projects,
      [key]: { ...project, disabledMcpServers: enabled ? disabled : [...disabled, name] } } };
  });
}

export function reuseNativeMcps(shared, catalog) {
  const servers = {};
  const reused = [];
  for (const [alias, config] of Object.entries(shared.servers)) {
    const name = alias.slice('bridge_'.length);
    const matches = catalog.filter(item => {
      const right = target(item.config);
      return right && isDeepStrictEqual(target(config), right);
    });
    const names = [name.toLowerCase(), alias.toLowerCase()];
    const named = catalog.filter(item => names.includes(item.name.toLowerCase()));
    if (!matches.length && !named.length) { servers[alias] = config; continue; }
    if (matches.length !== 1 || named.some(item => item !== matches[0])) {
      throw new Error('Há uma configuração MCP conflitante. Confira o servidor no harness de origem antes de continuar.');
    }
    const match = matches[0];
    if (match.enabled === false && match.personallyDisabled && shared.preferNative?.includes(alias) &&
        match.name.toLowerCase() !== alias.toLowerCase()) {
      servers[alias] = config;
      continue;
    }
    const nativeAuth = credentials(match.config);
    const importedAuth = credentials(config);
    if (!shared.preferNative?.includes(alias) && (nativeAuth.extra || !isDeepStrictEqual(importedAuth, nativeAuth))) {
      throw new Error('O MCP já existe no harness com outra configuração de autenticação. Use o registro nativo ou retire a importação da sala.');
    }
    if (match.enabled !== false) reused.push(match.name);
  }
  const blocked = shared.blocked.filter(alias => !catalog.some(item => item.name.toLowerCase() === alias.toLowerCase()));
  return { ...shared, servers, reused, blocked };
}

export async function roomExtensions(entries = []) {
  const servers = {};
  const blocked = [];
  const skills = [];
  const preferNative = [];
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
    if (entry.url !== undefined) {
      const url = new URL(entry.url);
      const local = ['localhost', '127.0.0.1', '[::1]'].includes(url.hostname);
      if ((url.protocol !== 'https:' && !(local && url.protocol === 'http:')) ||
          url.username || url.password || url.search || url.hash) {
        throw new Error('Use HTTPS ou HTTP local, sem credenciais, parâmetros ou fragmento no endereço.');
      }
      servers[alias] = { url: url.href, autoApprove: [] };
      preferNative.push(alias);
      continue;
    }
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
  const targets = Object.values(servers).map(target);
  if (targets.some((value, index) => targets.slice(0, index).some(previous => isDeepStrictEqual(previous, value)))) {
    throw new Error('Dois MCPs importados apontam para o mesmo destino. Mantenha uma única entrada na sala.');
  }
  return { servers, blocked, skills, preferNative };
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
