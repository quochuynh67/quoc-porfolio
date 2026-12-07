import test from 'node:test';
import assert from 'node:assert/strict';
import { normalizeModelPolicy, reviewerCatalog, reviewerCommand,
  verifyWithRounds } from './model_policy.mjs';

test('model policy validates writer, reviewer adapters and bounded rounds', () => {
  const policy = normalizeModelPolicy({ codingPrimary: 'codex',
    reviewers: ['claude', 'grok'], maxRounds: 3 });
  assert.equal(policy.codingFallback, 'claude');
  assert.deepEqual(policy.reviewers, ['claude', 'grok']);
  assert.throws(() => normalizeModelPolicy({ reviewers: ['unknown'] }), /adapter/);
  assert.throws(() => normalizeModelPolicy({ maxRounds: 5 }), /1 đến 3/);
  assert.ok(reviewerCatalog().some(item => item.id === 'antigravity'));
  const [, grokArgs] = reviewerCommand('grok', 'Review patch');
  assert.deepEqual(grokArgs.slice(0, 4), ['-p', 'Review patch', '--tools',
    'read_file,grep,list_dir']);
  const [, codexArgs] = reviewerCommand('codex', 'Review patch', [], '/tmp/last-message');
  assert.deepEqual(codexArgs.slice(-4), [
    '--output-last-message', '/tmp/last-message', '--', 'Review patch']);
  const [, customArgs] = reviewerCommand('custom', 'Review patch', [
    { id: 'custom', command: 'custom-cli', reviewArgs: ['check', '{prompt}'] },
  ]);
  assert.deepEqual(customArgs, ['check', 'Review patch']);
});

test('reviewers force a revision and approve only after every reviewer agrees', async () => {
  const calls = [];
  const result = await verifyWithRounds({ kind: 'reply', candidate: 'Claim A',
    context: 'Question', policy: normalizeModelPolicy({
      reviewers: ['codex', 'grok'], maxRounds: 2 }),
    review: async (id, prompt) => {
      calls.push([id, prompt.includes('Claim B')]);
      if (id === 'grok' && !prompt.includes('Claim B')) {
        return JSON.stringify({ verdict: 'block', reason: 'Claim A unverified' });
      }
      return JSON.stringify({ verdict: 'approve', reason: 'Supported' });
    },
    revise: async (_, problems) => {
      assert.match(problems.join(' '), /unverified/);
      return 'Claim B';
    },
  });
  assert.equal(result.approved, true);
  assert.equal(result.candidate, 'Claim B');
  assert.equal(result.checks.length, 4);
  assert.deepEqual(calls.map(([id]) => id), ['codex', 'grok', 'codex', 'grok']);
});

test('unavailable reviewer blocks automatic output', async () => {
  const result = await verifyWithRounds({ kind: 'patch', candidate: 'diff',
    context: 'bug', policy: normalizeModelPolicy({ reviewers: ['grok'], maxRounds: 1 }),
    review: async () => { throw new Error('authentication required'); },
    revise: async () => { throw new Error('must not revise'); },
  });
  assert.equal(result.approved, false);
  assert.match(result.checks[0].reason, /authentication required/);
});
