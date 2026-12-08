import http from 'node:http';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const webRoot = path.resolve(here, '../build/web');
const localConfig = await fs.readFile(path.join(here, 'config.local.json'), 'utf8')
  .then(JSON.parse).catch(() => ({}));
await fs.access(path.join(webRoot, 'index.html')).catch(() => {
  throw new Error('Chưa có build/web. Chạy flutter build web trước.');
});

const temporary = await fs.mkdtemp(path.join(os.tmpdir(), 'agent-hub-local-'));
const configPath = path.join(temporary, 'config.json');
await fs.writeFile(configPath, JSON.stringify({
  port: 8787,
  host: '127.0.0.1',
  localPreview: true,
  allowedOrigins: ['http://127.0.0.1:8788',
    'https://quoc67k1-profile.web.app', ...(localConfig.allowedOrigins || [])],
  dataDir: path.join(here, 'data/local'),
  pollMinutes: localConfig.pollMinutes || 5,
  defaultAgent: localConfig.defaultAgent || 'auto',
  modelPolicy: localConfig.modelPolicy || {},
  autoAnalyze: localConfig.autoAnalyze ?? true,
  autoReply: localConfig.autoReply ?? true,
  autoImplement: localConfig.autoImplement ?? true,
  defaultWorkspace: localConfig.defaultWorkspace || path.resolve(here, '..'),
  repos: localConfig.repos || [],
  gitlabRepos: localConfig.gitlabRepos || [],
  gitlabIssues: localConfig.gitlabIssues,
  customSources: localConfig.customSources || [],
  analysisSources: localConfig.analysisSources || [],
  quotaProbes: localConfig.quotaProbes || [],
  agentClis: localConfig.agentClis || [],
  slack: localConfig.slack,
  lark: localConfig.lark,
  larkPersonal: { enabled: true, eventsEnabled: true, ...localConfig.larkPersonal },
}), { mode: 0o600 });

const hostToken = randomBytes(32).toString('hex');
const backend = spawn(process.execPath, [path.join(here, 'server.mjs')], {
  env: {
    ...process.env,
    AGENT_HUB_CONFIG: configPath,
    AGENT_HUB_TOKEN: hostToken,
  },
  stdio: 'inherit',
});
let stopping = false;
backend.on('error', error => {
  console.error('Agent Hub backend failed to start:', error);
  if (!stopping) process.exitCode = 1;
  website.close();
});
backend.on('exit', (code, signal) => {
  if (stopping) return;
  console.error(`Agent Hub backend stopped (${signal || code}); restarting host.`);
  process.exitCode = 1;
  website.close();
});

const types = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.svg': 'image/svg+xml',
  '.woff2': 'font/woff2',
  '.wasm': 'application/wasm',
  '.ico': 'image/x-icon',
};

const website = http.createServer(async (req, res) => {
  try {
    const pathname = decodeURIComponent(new URL(req.url, 'http://127.0.0.1').pathname);
    if (pathname === '/api/local-pair') {
      const address = req.socket.remoteAddress;
      const local = address === '127.0.0.1' || address === '::1' || address === '::ffff:127.0.0.1';
      if (req.method !== 'GET' || !local || req.headers.host !== '127.0.0.1:8788' ||
          (req.headers.origin && req.headers.origin !== 'http://127.0.0.1:8788') ||
          (req.headers['sec-fetch-site'] && req.headers['sec-fetch-site'] !== 'same-origin') ||
          req.headers.forwarded || req.headers['x-forwarded-for'] ||
          req.headers['cf-connecting-ip']) {
        res.writeHead(403).end();
        return;
      }
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8',
        'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' });
      res.end(JSON.stringify({ token: hostToken }));
      return;
    }
    const relative = pathname.replace(/^\/+/, '');
    let file = path.resolve(webRoot, relative);
    if (file !== webRoot && !file.startsWith(`${webRoot}${path.sep}`)) {
      res.writeHead(403).end();
      return;
    }
    const stat = await fs.stat(file).catch(() => null);
    if (!stat?.isFile()) file = path.join(webRoot, 'index.html');
    const content = await fs.readFile(file);
    res.writeHead(200, {
      'Content-Type': types[path.extname(file)] || 'application/octet-stream',
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
    });
    res.end(content);
  } catch (error) {
    res.writeHead(500).end(String(error.message || error));
  }
});

website.listen(8788, '127.0.0.1', () => {
  console.log('Mở Chrome tại http://127.0.0.1:8788/agentHub');
  console.log('Bấm “Kết nối host trên máy này” hoặc “Xem demo”.');
});

function stop() {
  stopping = true;
  backend.kill('SIGTERM');
  website.close();
  fs.rm(temporary, { recursive: true, force: true }).catch(() => {});
}
process.on('SIGINT', stop);
process.on('SIGTERM', stop);
backend.on('exit', code => {
  if (code && code !== 0) console.error(`Agent Hub backend exited: ${code}`);
});
