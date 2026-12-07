import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { normalizeGitlabRepo, parseGitRemote,
  prepareCodeRepositories } from './gitlab_repos.mjs';

const exec = promisify(execFile);

test('accepts credential-free GitLab URLs and rejects embedded secrets', () => {
  const repo = normalizeGitlabRepo({ name: 'frontend',
    remote: 'git@git.stacktech.org:team/frontend.git' });
  assert.equal(repo.remoteKey, 'git.stacktech.org/team/frontend');
  assert.equal(parseGitRemote('https://git.stacktech.org/team/frontend.git')?.key,
    repo.remoteKey);
  assert.throws(() => normalizeGitlabRepo({ name: 'x',
    remote: 'https://secret@git.stacktech.org/team/frontend.git' }), /không chứa token/);
  assert.equal(parseGitRemote('file:///private/repo.git'), null);
});

test('uses local repo first and clones only a missing approved remote', async () => {
  const root = await fs.mkdtemp(path.join(os.tmpdir(), 'agent-hub-repo-test-'));
  try {
    const source = path.join(root, 'source');
    const bare = path.join(root, 'bare.git');
    await fs.mkdir(source);
    await exec('git', ['-C', source, 'init', '-q']);
    await exec('git', ['-C', source, 'config', 'user.email', 'test@example.com']);
    await exec('git', ['-C', source, 'config', 'user.name', 'Test']);
    await fs.writeFile(path.join(source, 'README.md'), 'repo source');
    await exec('git', ['-C', source, 'add', 'README.md']);
    await exec('git', ['-C', source, 'commit', '-qm', 'initial']);
    await exec('git', ['clone', '--bare', '-q', source, bare]);
    const run = async (command, args, options) => (await exec(command, args, {
      timeout: options.timeout, env: options.env,
    })).stdout;
    const remote = { name: 'remote', remote: bare, remoteKey: 'test/remote' };
    const prepared = await prepareCodeRepositories([], [remote], run, { baseDir: root });
    try {
      assert.equal((await fs.readFile(path.join(prepared.repos[0].path, 'README.md'), 'utf8')),
        'repo source');
      assert.equal(prepared.repos[0].fetched, true);
    } finally { await prepared.cleanup(); }
    const local = { name: 'local', path: source, remoteKey: 'test/remote' };
    const preferred = await prepareCodeRepositories([local], [remote], run, { baseDir: root });
    assert.deepEqual(preferred.repos, [local]);
    await preferred.cleanup();
  } finally { await fs.rm(root, { recursive: true, force: true }); }
});
