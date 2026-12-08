export async function hostRequirements({ run, cli = [], connections = [],
  repos = [], gitlabIssuesConfigured = false, analysisSources = [],
  failedSources = [],
  nodeVersion = process.version, platform = process.platform }) {
  async function executable(id, name, command, args, hint, url, required = false) {
    try {
      const output = await run(command, args, { timeout: 5_000, maxOutput: 300 });
      return { id, name, status: 'ready', required,
        detail: String(output).split('\n')[0].slice(0, 120), hint, url };
    } catch (error) {
      return { id, name, status: 'missing', required,
        detail: String(error.message || error).slice(0, 140), hint, url };
    }
  }
  const [git, larkCli, githubCli] = await Promise.all([
    executable('git', 'Git', 'git', ['--version'], 'Cài Git trên máy host',
      'https://git-scm.com/downloads', true),
    executable('lark_cli', 'Lark CLI', 'lark-cli', ['--version'],
      'Cài Lark CLI và đăng nhập profile đúng tổ chức',
      'https://github.com/larksuite/cli'),
    executable('github_cli', 'GitHub CLI', 'gh', ['--version'],
      'Chỉ cần khi đọc GitHub issue', 'https://cli.github.com/'),
  ]);
  const aiReady = cli.some(item => ['claude', 'codex'].includes(item.id) && item.status === 'ready');
  const healthy = connections.filter(item => item.connected === true &&
    !failedSources.includes(item.id));
  const workReady = healthy.length > 0;
  const rows = [
    { id: 'node', name: 'Node.js', status: 'ready', required: true,
      detail: `${nodeVersion} · ${platform}`, hint: 'Node.js 20 trở lên',
      url: 'https://nodejs.org/en/download' },
    git,
    { id: 'ai', name: 'AI CLI', status: aiReady ? 'ready' : 'missing', required: true,
      detail: aiReady ? cli.filter(item => ['claude', 'codex'].includes(item.id) && item.status === 'ready')
        .map(item => item.name).join(', ') : 'Cần Claude Code hoặc Codex CLI đã đăng nhập',
      hint: 'Xem mục CLI AI để cài đặt và đăng nhập', url: null },
    { id: 'work', name: 'Nguồn tin công việc', status: workReady ? 'ready' : 'missing',
      required: true, detail: workReady ? healthy
        .map(item => item.name).join(', ') : 'Cần kết nối Lark hoặc Slack',
      hint: 'Cấu hình connector và quyền đọc tin trên host', url: null },
    { id: 'repos', name: 'Source code', status: repos.length ? 'ready' : 'missing',
      required: true, detail: `${repos.length} repo đã chọn`,
      hint: 'Chọn thư mục repo trong phần Source code', url: null },
    { id: 'logs', name: 'Logs / tài liệu',
      status: analysisSources.some(item => item.enabled) ? 'ready' : 'optional',
      required: false, detail: `${analysisSources.filter(item => item.enabled).length} nguồn đang bật`,
      hint: 'Thêm CLI Grafana, Sentry hoặc tài liệu khi cần', url: null },
    larkCli, githubCli,
    { id: 'gitlab_issues', name: 'GitLab issue',
      status: gitlabIssuesConfigured ? 'ready' : 'optional', required: false,
      detail: gitlabIssuesConfigured ? 'Đã có API token và host' : 'Chưa cấu hình API token',
      hint: 'Đặt gitlabIssues.host và tokenCommand/biến môi trường trên host',
      url: 'https://docs.gitlab.com/api/issues/' },
  ];
  return rows;
}
