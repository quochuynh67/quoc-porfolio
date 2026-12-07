import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';

export function parseGitRemote(value) {
  const remote = String(value || '').trim();
  if (/^git@[^:/\s]+:[^\s]+\.git$/.test(remote)) {
    const [, host, project] = remote.match(/^git@([^:]+):(.+)\.git$/);
    if (project.split('/').length < 2 || project.includes('..')) return null;
    return { remote, key: `${host.toLowerCase()}/${project.toLowerCase()}`,
      host, project };
  }
  try {
    const url = new URL(remote);
    if (url.protocol !== 'https:' || url.username || url.password ||
        url.search || url.hash || !url.hostname || !url.pathname.endsWith('.git')) return null;
    const project = decodeURIComponent(url.pathname.slice(1, -4));
    if (project.split('/').length < 2 || project.split('/').some(part =>
      !part || part === '.' || part === '..')) return null;
    return { remote: url.toString(),
      key: `${url.hostname.toLowerCase()}/${project.toLowerCase()}`,
      host: url.hostname, project };
  } catch { return null; }
}

export function normalizeGitlabRepo(raw) {
  const name = String(raw?.name || '').trim();
  const parsed = parseGitRemote(raw?.remote);
  if (!name || name.length > 80 || /[\r\n\0]/.test(name)) {
    throw new Error('Tên repo GitLab phải có 1–80 ký tự');
  }
  if (!parsed) {
    throw new Error('Nhập GitLab clone URL HTTPS hoặc SSH kết thúc bằng .git, không chứa token');
  }
  return { name, remote: parsed.remote, remoteKey: parsed.key,
    host: parsed.host, project: parsed.project };
}

export async function cloneGitlabRepo(repo, run, { baseDir = os.tmpdir() } = {}) {
  const root = await fs.mkdtemp(path.join(baseDir, 'agent-hub-gitlab-'));
  const checkout = path.join(root, 'source');
  try {
    await run('git', ['clone', '--depth', '1', '--single-branch', '--',
      repo.remote, checkout], { timeout: 10 * 60_000,
      maxOutput: 3000, env: { ...process.env, GIT_TERMINAL_PROMPT: '0' } });
    return { ...repo, path: checkout, fetched: true,
      cleanup: async () => fs.rm(root, { recursive: true, force: true }) };
  } catch (error) {
    await fs.rm(root, { recursive: true, force: true });
    throw new Error(`Không tải được repo GitLab ${repo.name}: ${String(error.message || error).slice(0, 300)}`);
  }
}

export async function prepareCodeRepositories(localRepos, gitlabRepos, run, options = {}) {
  const result = [...localRepos];
  const temporary = [];
  const localKeys = new Set(localRepos.map(repo => repo.remoteKey).filter(Boolean));
  try {
    for (const repo of gitlabRepos) {
      if (localKeys.has(repo.remoteKey)) continue;
      let fetched;
      try {
        fetched = await cloneGitlabRepo(repo, run, options);
        await options.onCloneSuccess?.(repo);
      } catch (error) {
        await options.onCloneError?.(repo, error);
        throw error;
      }
      temporary.push(fetched);
      result.push(fetched);
    }
    return { repos: result, cleanup: async (keepPaths = []) => {
      await Promise.all(temporary.filter(repo => !keepPaths.includes(repo.path))
        .map(repo => repo.cleanup()));
    } };
  } catch (error) {
    await Promise.all(temporary.map(repo => repo.cleanup()));
    throw error;
  }
}
