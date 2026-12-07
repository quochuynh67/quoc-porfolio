import test from 'node:test';
import assert from 'node:assert/strict';
import { looksLikeBug, messageScanKey, wasMessageSeen,
  parseWorkTriage } from './work_intent.mjs';

test('new work sources have separate scan IDs and old Lark scans remain recognized', () => {
  const lark = { source: 'lark_personal', id: 'm1' };
  const slack = { source: 'slack', id: 'm1' };
  assert.notEqual(messageScanKey(lark), messageScanKey(slack));
  assert.equal(wasMessageSeen(lark, new Set(['m1'])), true);
  assert.equal(wasMessageSeen(slack, new Set(['m1'])), false);
  assert.equal(looksLikeBug('Ứng dụng bị lỗi đăng nhập'), true);
  assert.equal(looksLikeBug('API này hoạt động như thế nào?'), false);
});

test('triage only allows a concrete fix or implementation in an approved repo', () => {
  const repos = [{ name: 'backend' }];
  assert.equal(parseWorkTriage(JSON.stringify({ kind: 'bug', action: 'fix',
    repo: 'backend', reason: 'failing test in login handler' }), repos).action, 'fix');
  assert.equal(parseWorkTriage(JSON.stringify({ kind: 'question', action: 'fix',
    repo: 'backend', reason: 'asked about API' }), repos).action, 'reply');
  assert.equal(parseWorkTriage(JSON.stringify({ kind: 'bug', action: 'fix',
    repo: 'unknown', reason: 'error log' }), repos).action, 'reply');
  assert.equal(parseWorkTriage('unstructured result', repos).action, 'reply');
});
