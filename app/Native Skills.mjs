import { randomUUID } from 'node:crypto';
import { mkdir, readFile, readdir, rename, rm, stat, writeFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { dirname, join, resolve } from 'node:path';

async function settings(path) {
  try {
    const text = await readFile(path, 'utf8');
    const data = JSON.parse(text.replace(/^\uFEFF/, ''));
    if (!data || typeof data !== 'object' || Array.isArray(data)) throw new Error('Invalid settings object');
    return { text, data };
  } catch (error) {
    if (error.code === 'ENOENT') return { text: null, data: {} };
    throw new Error('Claude Code settings could not be read: ' + path);
  }
}

async function skillsAt(root, scope) {
  const folders = await readdir(root).catch(error => {
    if (error.code === 'ENOENT') return [];
    throw error;
  });
  const result = [];
  for (const name of folders) {
    if (!/^[\w-]{1,128}$/.test(name)) continue;
    const path = join(root, name, 'SKILL.md');
    const file = await stat(path, { throwIfNoEntry: false });
    if (file?.isFile()) result.push({ name, path, scope });
  }
  return result;
}

async function claudeCatalog(workspace) {
  const home = resolve(process.env.CLAUDE_CONFIG_DIR || join(homedir(), '.claude'));
  const project = join(workspace, '.claude');
  const userPath = join(home, 'settings.json');
  const localPath = join(project, 'settings.local.json');
  const [user, shared, local, personalSkills, projectSkills] = await Promise.all([
    settings(userPath), settings(join(project, 'settings.json')), settings(localPath),
    skillsAt(join(home, 'skills'), 'personal'), skillsAt(join(project, 'skills'), 'project')
  ]);
  const overrides = { ...user.data.skillOverrides, ...shared.data.skillOverrides, ...local.data.skillOverrides };
  // Claude Code resolves a personal skill before a project skill with the same name.
  const entries = new Map([...projectSkills, ...personalSkills].map(item => [item.name, item]));
  const rows = [...entries.values()].map(item => ({
    ...item, provider: 'claude', enabled: overrides[item.name] !== 'off',
    locked: item.scope === 'personal' &&
      (Object.hasOwn(shared.data.skillOverrides ?? {}, item.name) || Object.hasOwn(local.data.skillOverrides ?? {}, item.name))
  }));
  return { rows, user, local, userPath, localPath };
}

async function writeClaudeSkill(catalog, item, enabled) {
  const { text, data } = item.scope === 'project' ? catalog.local : catalog.user;
  const path = item.scope === 'project' ? catalog.localPath : catalog.userPath;
  const overrides = data.skillOverrides ?? {};
  if (typeof overrides !== 'object' || Array.isArray(overrides)) throw new Error('Invalid Claude Code skill settings');
  const updated = { ...data, skillOverrides: { ...overrides, [item.name]: enabled ? 'on' : 'off' } };
  await mkdir(dirname(path), { recursive: true });
  const temp = path + '.' + randomUUID() + '.tmp';
  try {
    await writeFile(temp, JSON.stringify(updated, null, 2) + '\n', { flag: 'wx' });
    if ((await settings(path)).text !== text) throw new Error('Claude Code settings changed. Refresh and try again.');
    await rename(temp, path);
  } finally {
    await rm(temp, { force: true });
  }
}

async function codexCatalog(workspace, rpc) {
  const response = await rpc('skills/list', { cwds: [workspace], forceReload: true });
  const groups = response.data ?? [];
  if (groups.some(group => group.errors?.length) && !groups.some(group => group.skills?.length)) {
    throw new Error('Codex could not load its skill catalog.');
  }
  return groups.flatMap(group => group.skills ?? []).map(item => ({
    name: item.interface?.displayName || item.name,
    path: item.path, enabled: item.enabled, provider: 'codex'
  }));
}

export async function nativeSkills(request, rpc) {
  const catalogs = {
    codex: () => codexCatalog(request.workspace, rpc),
    claude: async () => (await claudeCatalog(request.workspace)).rows
  };
  if (request.action === 'native-skill-write') {
    const { provider, path, enabled, workspace } = request;
    if (!Object.hasOwn(catalogs, provider) || typeof enabled !== 'boolean') throw new Error('Invalid skill selection.');
    const claude = provider === 'claude' ? await claudeCatalog(workspace) : null;
    const item = (claude?.rows ?? await catalogs[provider]()).find(row => row.path === path);
    if (!item || item.locked) throw new Error('This skill is not editable here. Refresh the list.');
    if (item.enabled !== enabled) {
      if (claude) await writeClaudeSkill(claude, item, enabled);
      else await rpc('skills/config/write', { path, enabled });
    }
    const saved = (await catalogs[provider]()).find(row => row.path === path);
    if (saved?.enabled !== enabled) throw new Error('The harness did not confirm the requested skill setting.');
    return { saved };
  }
  const providers = Object.keys(catalogs);
  const results = await Promise.allSettled(providers.map(provider => catalogs[provider]()));
  return {
    items: results.flatMap(result => result.status === 'fulfilled' ? result.value : []),
    unavailable: providers.filter((_, index) => results[index].status === 'rejected')
  };
}
