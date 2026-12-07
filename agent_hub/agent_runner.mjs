export function providerOrder(preferred = 'auto', policy = null) {
  if (!['auto', 'claude', 'codex'].includes(preferred)) throw new Error('Unknown agent');
  if (preferred === 'auto' && policy) return [policy.codingPrimary, policy.codingFallback];
  return preferred === 'codex' ? ['codex', 'claude'] : ['claude', 'codex'];
}

export function agentCommand(provider, prompt, write, extraDirs = [], imagePaths = []) {
  if (provider === 'codex') return ['codex', ['exec',
    ...(write ? ['--full-auto'] : ['--sandbox', 'read-only', '--ephemeral']),
    ...extraDirs.flatMap(dir => ['--add-dir', dir]),
    ...imagePaths.flatMap(imagePath => ['--image', imagePath]), '--', prompt]];
  if (provider === 'claude') return ['claude', ['-p',
    '--permission-mode', write ? 'acceptEdits' : 'plan',
    ...extraDirs.flatMap(dir => ['--add-dir', dir]), '--',
    `${prompt}\n\nAttached local images to inspect: ${imagePaths.join(', ') || '(none)'}`]];
  throw new Error('Unknown agent');
}

export function providerUnavailable(error) {
  const message = String(error?.message || error).toLowerCase();
  return /\b(quota|usage limit|rate.?limit|too many requests|429|402|credit|billing|overloaded|capacity|model not found|invalid model|unsupported model|invalid api.?key|invalid token|invalid credential|unauthorized|not logged in|authentication failed|auth token expired|enoent|command not found)\b/i.test(message);
}

export async function withProviderFallback(preferred, invoke, {
  onAttempt = () => {}, canRetry = async () => true, unavailableUntil = new Map(),
  policy = null,
  now = () => Date.now(),
} = {}) {
  const order = providerOrder(preferred, policy);
  const available = order.filter(provider => (unavailableUntil.get(provider) || 0) <= now());
  const choices = available.length ? available : order;
  let lastError;
  for (const [index, provider] of choices.entries()) {
    onAttempt(provider);
    try { return { result: await invoke(provider), provider }; }
    catch (error) {
      lastError = error;
      if (!providerUnavailable(error) || index === choices.length - 1 ||
          !(await canRetry())) throw error;
      unavailableUntil.set(provider, now() + 15 * 60_000);
    }
  }
  throw lastError;
}
