import 'dart:async';
import 'dart:convert';
// This portfolio is deployed only on Flutter Web.
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

class AgentHubPage extends StatefulWidget {
  const AgentHubPage({super.key});

  @override
  State<AgentHubPage> createState() => _AgentHubPageState();
}

class _AgentHubPageState extends State<AgentHubPage> {
  final _endpoint = TextEditingController();
  final _token = TextEditingController();
  final _message = TextEditingController();
  final _repoRoot = TextEditingController();
  final _gitlabRepoName = TextEditingController();
  final _gitlabRepoUrl = TextEditingController();
  final _sourceName = TextEditingController();
  final _sourceCommand = TextEditingController();
  final _sourceArgs = TextEditingController(text: '["{query}"]');
  final _sourceQuery = TextEditingController(text: 'recent errors');
  final _directCommand = TextEditingController();
  final _directMarkdown = TextEditingController();
  final _directPath = TextEditingController();
  final _directIntro = TextEditingController();
  final _client = http.Client();
  Timer? _poller;
  Timer? _clockTimer;
  final ValueNotifier<DateTime> _clock = ValueNotifier(DateTime.now());
  Map<String, dynamic>? _snapshot;
  List<dynamic> _jobs = [];
  List<dynamic> _thread = [];
  Map<String, dynamic>? _selected;
  String? _target;
  String _codingPrimary = 'claude';
  final Set<String> _reviewers = {'codex'};
  int _maxReviewRounds = 2;
  bool _reviewReplies = true;
  bool _reviewFixes = true;
  bool _modelPolicyDirty = false;
  String _sourceKind = 'logs';
  String? _error;
  bool _busy = false;
  bool _demo = false;
  bool _repoRootInitialized = false;
  bool _repoScanned = false;
  bool _repoDirty = false;
  bool _newMessageOpen = false;
  String _section = 'overview';
  List<dynamic> _directPeople = [];
  bool _directSearched = false;
  String? _directRecipientId;
  String? _directDraftJobId;
  String? _directDraftLoadedId;
  Map<String, dynamic>? _directPreview;
  List<dynamic> _discoveredRepos = [];
  final Set<String> _repoSelectedPaths = {};
  final Map<String, bool> _jobExpanded = {};

  static const _background = Color(0xff0b1020);
  static const _surface = Color(0xff151d31);
  static const _border = Color(0xff2c3850);
  static const _muted = Color(0xff9facbf);
  static const _accent = Color(0xff64e5c2);

  @override
  void initState() {
    super.initState();
    _message.addListener(() {
      if (mounted) setState(() {});
    });
    for (final controller in [
      _directCommand,
      _directMarkdown,
      _directPath,
      _directIntro
    ]) {
      controller.addListener(() {
        if (mounted) setState(() {});
      });
    }
    _endpoint.text = html.window.sessionStorage['agentHubEndpoint'] ?? '';
    _token.text = html.window.sessionStorage['agentHubToken'] ?? '';
    if (Uri.base.queryParameters['connectLocal'] == '1') {
      WidgetsBinding.instance.addPostFrameCallback((_) => _connectLocal());
    } else if (_endpoint.text.isNotEmpty && _token.text.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    }
    _poller = Timer.periodic(const Duration(seconds: 20), (_) {
      if (_snapshot != null && !_demo && mounted) _refresh(silent: true);
    });
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _clock.value = DateTime.now();
    });
  }

  @override
  void dispose() {
    _poller?.cancel();
    _clockTimer?.cancel();
    _clock.dispose();
    _client.close();
    _endpoint.dispose();
    _token.dispose();
    _message.dispose();
    _repoRoot.dispose();
    _gitlabRepoName.dispose();
    _gitlabRepoUrl.dispose();
    _sourceName.dispose();
    _sourceCommand.dispose();
    _sourceArgs.dispose();
    _sourceQuery.dispose();
    _directCommand.dispose();
    _directMarkdown.dispose();
    _directPath.dispose();
    _directIntro.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _api(String path,
      {Map<String, dynamic>? data,
      Duration timeout = const Duration(seconds: 25)}) async {
    final base = Uri.tryParse(_endpoint.text.trim());
    final localHttp = base?.scheme == 'http' &&
        (base?.host == '127.0.0.1' || base?.host == 'localhost');
    if (base == null ||
        (base.scheme != 'https' && !localHttp) ||
        base.host.isEmpty) {
      throw const FormatException(
          'Nhập URL HTTPS của Agent Hub trên máy host.');
    }
    final uri = base.resolve(path);
    final headers = {
      'Authorization': 'Bearer ${_token.text.trim()}',
      'Content-Type': 'application/json',
    };
    final response = data == null
        ? await _client.get(uri, headers: headers).timeout(timeout)
        : await _client
            .post(uri, headers: headers, body: jsonEncode(data))
            .timeout(timeout);
    final result = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 400) {
      throw Exception(result['error'] ?? 'HTTP ${response.statusCode}');
    }
    return result;
  }

  Future<void> _refresh(
      {bool silent = false, bool duringAction = false}) async {
    if (_busy && !duringAction) return;
    if (!silent) setState(() => _busy = true);
    try {
      final results = await Future.wait([
        _api(silent ? '/api/snapshot' : '/api/snapshot?refresh=1'),
        _api('/api/jobs'),
      ]);
      html.window.sessionStorage['agentHubEndpoint'] = _endpoint.text.trim();
      html.window.sessionStorage['agentHubToken'] = _token.text.trim();
      if (!mounted) return;
      final snapshot = results[0];
      if (!_modelPolicyDirty && snapshot['modelPolicy'] is Map) {
        final policy = snapshot['modelPolicy'] as Map;
        _codingPrimary = '${policy['codingPrimary'] ?? 'claude'}';
        _reviewers
          ..clear()
          ..addAll((policy['reviewers'] as List? ?? []).map((id) => '$id'));
        _maxReviewRounds = policy['maxRounds'] as int? ?? 2;
        _reviewReplies = policy['reviewReplies'] == true;
        _reviewFixes = policy['reviewFixes'] == true;
      }
      final workspace = snapshot['workspace'] as Map<String, dynamic>? ?? {};
      if (!_repoRootInitialized || (!_repoScanned && !_repoDirty)) {
        _repoRoot.text = '${workspace['root'] ?? ''}';
        _repoSelectedPaths.clear();
        _repoSelectedPaths.addAll((workspace['repos'] as List? ?? [])
            .map((repo) => '${repo['path']}'));
        _discoveredRepos = workspace['repos'] as List? ?? [];
        _repoRootInitialized = true;
      }
      final newJobs = results[1]['jobs'] as List<dynamic>? ?? [];
      final directJob =
          newJobs.where((item) => item['id'] == _directDraftJobId).firstOrNull;
      if (directJob != null &&
          directJob['status'] == 'completed' &&
          _directDraftLoadedId != _directDraftJobId) {
        _directIntro.text = '${directJob['draft'] ?? ''}';
        _directDraftLoadedId = _directDraftJobId;
      }
      setState(() {
        _demo = false;
        _snapshot = snapshot;
        _jobs = newJobs;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connectLocal() async {
    if (Uri.base.scheme == 'https') {
      html.window.location.assign('http://127.0.0.1:8788/agentHub?connectLocal=1');
      return;
    }
    setState(() => _busy = true);
    try {
      final response = await _client
          .get(Uri.parse('http://127.0.0.1:8788/api/local-pair'))
          .timeout(const Duration(seconds: 5));
      final result = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 200 || result['token'] is! String) {
        throw Exception(result['error'] ?? 'Host local chưa sẵn sàng.');
      }
      _endpoint.text = 'http://127.0.0.1:8787';
      _token.text = result['token'] as String;
      if (mounted) await _refresh(silent: true, duringAction: true);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Chưa kết nối được Agent Hub trên máy đang mở Chrome. Trên máy đó, mở Terminal trong thư mục dự án, chạy flutter build web rồi node agent_hub/start_local.mjs. Nếu host ở máy khác, dùng URL HTTPS.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _select(Map<String, dynamic> item) async {
    setState(() {
      _selected = item;
      _newMessageOpen = false;
      _target = '${item['source']}:${item['targetId']}';
      _thread = [];
      _message.clear();
    });
    if (_demo) {
      setState(() => _thread = [
            {'author': item['author'], 'text': item['text']},
            {'author': 'Bạn', 'text': 'Mình sẽ kiểm tra và phản hồi sớm.'},
          ]);
      return;
    }
    try {
      final query = Uri(queryParameters: {
        'source': '${item['source']}',
        'targetId': '${item['targetId']}',
        'threadId': '${item['threadId']}',
      }).query;
      final result = await _api('/api/thread?$query');
      if (mounted && identical(_selected, item)) {
        setState(() => _thread = result['messages'] as List<dynamic>? ?? []);
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Uri? _larkItemUri(dynamic item) {
    if (item is! Map ||
        (item['source'] != 'lark_personal' && item['source'] != 'lark')) {
      return null;
    }
    final raw = item['messageUrl'] ?? item['chatUrl'];
    if (raw is! String) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.scheme != 'https' ||
        !['applink.larksuite.com', 'applink.feishu.cn'].contains(uri.host) ||
        uri.path != '/client/chat/open' ||
        uri.queryParameters['openChatId'] != item['targetId']) {
      return null;
    }
    return uri;
  }

  Future<void> _openLarkItem(dynamic item) async {
    final uri = _larkItemUri(item);
    if (uri == null) return;
    try {
      if (!await launchUrl(uri, webOnlyWindowName: '_blank')) {
        throw Exception('Không mở được liên kết Lark.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _action(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) await _refresh(silent: true, duringAction: true);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _draft() => _action(() async {
        final item = _selected!;
        await _api('/api/draft', data: {
          'source': item['source'],
          'targetId': item['targetId'],
          'threadId': item['threadId'],
          'messageId': item['id'],
          'provider': 'auto',
          'repoPaths': _repoSelectedPaths.toList(),
        });
      });

  Future<void> _analyze({bool autoWork = false}) => _action(() async {
        final item = _selected!;
        await _api('/api/analyze', data: {
          'source': item['source'],
          'targetId': item['targetId'],
          'messageId': item['id'],
          'provider': 'auto',
          'repoPaths': _repoSelectedPaths.toList(),
          'autoWork': autoWork,
        });
      });

  Future<void> _send() async {
    final selectedTarget = (_snapshot?['targets'] as List? ?? [])
        .where((item) => '${item['source']}:${item['id']}' == _target)
        .firstOrNull;
    final larkConnection = (_snapshot?['connections'] as List? ?? [])
        .where((item) => item['id'] == 'lark_personal')
        .firstOrNull;
    final sendAsBot = _selected?['source'] == 'lark_personal' &&
        (_snapshot?['automation'] as Map?)?['replyAs'] == 'bot';
    final identity = sendAsBot
        ? 'Lark bot'
        : _selected?['source'] == 'lark_personal'
            ? (larkConnection == null
                ? 'Lark cá nhân'
                : '${larkConnection['detail']}')
            : _target?.split(':').first ?? 'Agent Hub';
    final text = _message.text.trim();
    final replyTo = _selected == null
        ? null
        : (_selected!['source'] == 'lark_personal'
            ? _selected!['id']
            : _selected!['threadId']);
    final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Xác nhận gửi tin nhắn'),
              content: SingleChildScrollView(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                    Text('Người gửi: $identity'),
                    Text('Chat: ${selectedTarget?['name'] ?? _target}'),
                    if (_selected != null)
                      Text('Trả lời tin của ${_selected!['author']}'),
                    const SizedBox(height: 12),
                    SelectableText(text),
                  ])),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Hủy')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Gửi vào Lark / Slack')),
              ],
            ));
    if (approved != true || !mounted) return;
    await _action(() async {
      final parts = _target!.split(':');
      await _api('/api/send', data: {
        'source': parts.first,
        'targetId': parts.last,
        'replyTo': replyTo,
        'text': text,
        'sendAs': sendAsBot ? 'bot' : 'user',
      });
      _message.clear();
      if (_selected != null) await _select(_selected!);
    });
  }

  Future<void> _solve(Map<String, dynamic> issue) => _action(() async {
        await _api('/api/solve', data: {
          'repoName': issue['repo'],
          'number': issue['number'],
          'issueSource': issue['source'] ?? 'github',
          'provider': 'auto',
        });
      });

  Future<void> _scanNow() => _action(() async {
        await _api('/api/scan', data: {});
      });

  Future<void> _setScanPaused(bool paused) => _action(() async {
        await _api('/api/scan/pause', data: {'paused': paused});
      });

  Future<void> _addAnalysisSource() => _action(() async {
        final args = jsonDecode(_sourceArgs.text.trim());
        if (args is! List || args.any((item) => item is! String)) {
          throw const FormatException('Tham số CLI phải là mảng JSON chuỗi.');
        }
        await _api('/api/analysis-sources', data: {
          'action': 'add',
          'source': {
            'name': _sourceName.text.trim(),
            'kind': _sourceKind,
            'command': _sourceCommand.text.trim(),
            'args': args,
            'enabled': true,
          },
        });
        _sourceName.clear();
        _sourceCommand.clear();
        _sourceArgs.text = '["{query}"]';
      });

  Future<void> _changeAnalysisSource(String action, String id,
          {bool? enabled}) =>
      _action(() async {
        await _api('/api/analysis-sources', data: {
          'action': action,
          'id': id,
          if (enabled != null) 'enabled': enabled,
        });
      });

  Future<void> _checkAnalysisSource(String id) => _action(() async {
        await _api('/api/analysis-sources/check', data: {
          'id': id,
          'query': _sourceQuery.text.trim(),
        });
      });

  Future<void> _refreshCliStatus() => _action(() async {
        await _api('/api/cli-status?refresh=1');
      });

  Future<void> _refreshQuotas() => _action(() async {
        await _api('/api/quotas/refresh', data: {});
      });

  Map<String, dynamic> _directDocumentInput() => {
        if (_directPath.text.trim().isNotEmpty)
          'markdownPath': _directPath.text.trim(),
        if (_directMarkdown.text.trim().isNotEmpty)
          'markdownText': _directMarkdown.text,
      };

  Future<void> _findDirectPeople() => _action(() async {
        final query =
            Uri(queryParameters: {'query': _directCommand.text.trim()}).query;
        final result = await _api('/api/direct/people?$query');
        if (mounted) {
          setState(() {
            _directPeople = result['people'] as List? ?? [];
            _directSearched = true;
            _directRecipientId = null;
            _directDraftJobId = null;
            _directPreview = null;
          });
        }
      });

  Future<void> _draftDirect() => _action(() async {
        final document = _directDocumentInput();
        final preview = await _api('/api/direct/preview', data: document);
        final result = await _api('/api/direct/draft', data: {
          'recipientId': _directRecipientId,
          'instruction': _directCommand.text.trim(),
          ...document,
        });
        if (mounted) {
          setState(() {
            _directPreview = preview;
            _directDraftJobId = '${(result['job'] as Map)['id']}';
            _directDraftLoadedId = null;
            _directIntro.clear();
          });
        }
      });

  Future<void> _sendDirect() async {
    final person = _directPeople
        .where((item) => item['id'] == _directRecipientId)
        .firstOrNull;
    final job =
        _jobs.where((item) => item['id'] == _directDraftJobId).firstOrNull;
    final preview = _directPreview;
    if (person == null || job == null || preview == null) return;
    final intro = _directIntro.text.trim();
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xác nhận gửi tin riêng'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                      'Người gửi: ${(_snapshot?['connections'] as List? ?? []).where((item) => item['id'] == 'lark_personal').firstOrNull?['detail'] ?? 'Lark cá nhân'}'),
                  Text(
                      'Người nhận: ${person['name']} · ${person['email'] ?? person['id']}'),
                  Text('Tài liệu: ${preview['source']}'),
                  const SizedBox(height: 12),
                  const Text('Nội dung sẽ gửi:',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  SelectableText('$intro\n\n---\n\n${preview['text']}'),
                ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Hủy')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Gửi tin riêng trong Lark')),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    await _action(() async {
      await _api('/api/direct/send', data: {
        'recipientId': _directRecipientId,
        'draftJobId': _directDraftJobId,
        'expectedHash': job['documentHash'],
        'intro': intro,
        ..._directDocumentInput(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Đã gửi tin riêng cho ${person['name']}')));
      }
    });
  }

  Future<void> _saveModelPolicy() => _action(() async {
        await _api('/api/model-policy', data: {
          'codingPrimary': _codingPrimary,
          'reviewers': _reviewers.toList(),
          'maxRounds': _maxReviewRounds,
          'reviewReplies': _reviewReplies,
          'reviewFixes': _reviewFixes,
        });
        if (mounted) setState(() => _modelPolicyDirty = false);
      });

  Future<void> _probeReviewer(String id) => _action(() async {
        final result = await _api('/api/model-policy/probe',
            data: {'id': id}, timeout: const Duration(seconds: 60));
        if (!mounted) return;
        final probe = result['probe'] as Map? ?? {};
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(probe['status'] == 'ready'
                ? 'CLI kiểm chứng đã trả lời thành công.'
                : 'CLI kiểm chứng chưa sẵn sàng: ${probe['detail'] ?? ''}')));
      });

  Future<void> _copyCliHint(String command) async {
    await Clipboard.setData(ClipboardData(text: command));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Đã sao chép lệnh.')));
    }
  }

  Future<void> _setAutomation(
          {bool? autoAnalyze, bool? autoReply, String? replyAs}) =>
      _action(() async {
        final current = _snapshot?['automation'] as Map<String, dynamic>? ?? {};
        await _api('/api/automation', data: {
          'autoAnalyze': autoAnalyze ?? current['autoAnalyze'] == true,
          'autoReply': autoReply ?? current['autoReply'] == true,
          'replyAs': replyAs ?? current['replyAs'] ?? 'user',
        });
      });

  void _useDraft(Map<String, dynamic> job) {
    _message.text = '${job['draft'] ?? job['output'] ?? ''}'.trim();
    _message.selection = TextSelection.collapsed(offset: _message.text.length);
  }

  Future<void> _scanRepos() => _action(() async {
        final found = await _api('/api/workspace/scan',
            data: {'root': _repoRoot.text.trim()});
        if (!mounted) return;
        setState(() {
          _discoveredRepos = found['repos'] as List<dynamic>? ?? [];
          _repoScanned = true;
          final foundPaths =
              _discoveredRepos.map((repo) => '${repo['path']}').toSet();
          _repoSelectedPaths
              .removeWhere((repoPath) => !foundPaths.contains(repoPath));
        });
      });

  Future<void> _saveRepos() => _action(() async {
        final workspace = await _api('/api/workspace', data: {
          'root': _repoRoot.text.trim(),
          'selectedPaths': _repoSelectedPaths.toList(),
        });
        if (!mounted) return;
        setState(() {
          _repoRoot.text = '${workspace['root']}';
          _repoScanned = false;
          _repoDirty = false;
        });
      });

  Future<void> _addGitlabRepo() => _action(() async {
        await _api('/api/gitlab-repos', data: {
          'action': 'add',
          'repo': {
            'name': _gitlabRepoName.text.trim(),
            'remote': _gitlabRepoUrl.text.trim(),
          },
        });
        _gitlabRepoName.clear();
        _gitlabRepoUrl.clear();
      });

  Future<void> _removeGitlabRepo(String key) => _action(() async {
        await _api('/api/gitlab-repos', data: {
          'action': 'remove',
          'remoteKey': key,
        });
      });

  void _showDemo() {
    final now = DateTime.now().toIso8601String();
    setState(() {
      _demo = true;
      _error = null;
      _selected = null;
      _target = null;
      _thread = [];
      _message.clear();
      _snapshot = {
        'messages': [
          {
            'source': 'slack',
            'targetId': 'demo-slack',
            'targetName': 'team-dev',
            'id': 'demo-message-1',
            'threadId': 'demo-message-1',
            'author': 'Minh',
            'text':
                'Bug đăng nhập trên mobile vẫn xảy ra sau bản deploy sáng nay. Bạn kiểm tra giúp nhé?',
            'time': now,
            'mentionsMe': true,
            'isBug': true,
            'relatedIssues': [
              {
                'repo': 'mobile-app',
                'number': 42,
                'title': 'Login timeout on slow networks',
                'reason': 'Trùng từ khóa: đăng nhập, mobile'
              },
            ],
          },
          {
            'source': 'lark',
            'targetId': 'demo-lark',
            'targetName': 'product-team',
            'id': 'demo-message-2',
            'threadId': 'demo-message-2',
            'author': 'Lan',
            'text':
                'Có thể gửi cập nhật tiến độ cho ticket #42 trước buổi họp chiều không?',
            'time': now,
          },
        ],
        'issues': [
          {
            'repo': 'mobile-app',
            'number': 42,
            'title': 'Login timeout on slow networks'
          },
          {
            'repo': 'web-dashboard',
            'number': 87,
            'title': 'Filter state resets after refresh'
          },
        ],
        'tasks': [
          {
            'source': 'Project tracker',
            'title': 'Review bản sửa đăng nhập',
            'due': now,
            'detail': 'Kiểm tra diff và test trước khi merge.'
          },
        ],
        'targets': [
          {
            'source': 'slack',
            'id': 'demo-slack',
            'name': 'team-dev',
            'canSend': false
          },
          {
            'source': 'lark',
            'id': 'demo-lark',
            'name': 'product-team',
            'canSend': false
          },
        ],
        'connections': [
          {
            'id': 'lark_personal',
            'name': 'Lark cá nhân',
            'connected': true,
            'detail': 'Dữ liệu minh họa'
          },
          {
            'id': 'slack',
            'name': 'Slack',
            'connected': true,
            'detail': 'Dữ liệu minh họa'
          },
        ],
        'errors': [],
        'autoSolveBugs': false,
        'automation': {
          'autoAnalyze': true,
          'autoReply': true,
          'replyAs': 'user'
        },
        'scan': {
          'status': 'idle',
          'lastScanAt': DateTime.now().toIso8601String(),
          'nextScanAt':
              DateTime.now().add(const Duration(minutes: 5)).toIso8601String()
        },
      };
      _jobs = [
        {
          'id': 'demo-job-1',
          'type': 'solve',
          'provider': 'codex',
          'label': '#42 · Login timeout on slow networks',
          'status': 'running',
          'output': 'Đang đọc source và tái hiện lỗi...',
        },
        {
          'id': 'demo-job-2',
          'type': 'draft',
          'provider': 'claude',
          'label': 'Reply · lark / product-team',
          'status': 'completed',
          'output':
              'Mình đang kiểm tra ticket #42 và sẽ cập nhật trước buổi họp chiều.',
        },
      ];
    });
  }

  Widget _panel({required Widget child, EdgeInsets? padding}) => Container(
        padding: padding ?? const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _border),
        ),
        child: child,
      );

  Widget _heading(String eyebrow, String title, {Widget? trailing}) => Row(
        children: [
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(eyebrow.toUpperCase(),
                  style: const TextStyle(
                      color: _accent,
                      fontSize: 11,
                      letterSpacing: 1.5,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text(title,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w700)),
            ]),
          ),
          if (trailing != null) trailing,
        ],
      );

  Widget _scanPanel() {
    final scan = _snapshot?['scan'] as Map<String, dynamic>? ?? {};
    final automation = _snapshot?['automation'] as Map<String, dynamic>? ?? {};
    final last = DateTime.tryParse('${scan['lastScanAt'] ?? ''}')?.toLocal();
    final next = DateTime.tryParse('${scan['nextScanAt'] ?? ''}')?.toLocal();
    final running = scan['status'] == 'running';
    final disabled = scan['status'] == 'disabled';
    final paused = scan['paused'] == true;
    return _panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _heading(
          'Nguồn công việc · quét định kỳ', 'Theo dõi tin được tag và báo bug',
          trailing: Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
                onPressed: _busy || _demo || disabled ? null : () => _setScanPaused(!paused),
                icon: Icon(paused ? Icons.play_arrow : Icons.pause, size: 17),
                label: Text(paused ? 'Tiếp tục quét' : 'Tạm dừng quét')),
            OutlinedButton.icon(
                onPressed: _busy || _demo || running || disabled ? null : _scanNow,
                icon: const Icon(Icons.sync, size: 17),
                label: const Text('Quét ngay')),
          ])),
      const SizedBox(height: 12),
      ValueListenableBuilder<DateTime>(
          valueListenable: _clock,
          builder: (context, now, _) {
            final seconds = next == null
                ? 0
                : next.difference(now).inSeconds.clamp(0, 3600);
            final remaining =
                '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
            final total = last == null || next == null
                ? 0
                : next.difference(last).inSeconds;
            final progress =
                total <= 0 ? 0.0 : (1 - seconds / total).clamp(0.0, 1.0);
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(running ? Icons.radar : paused ? Icons.pause_circle_outline : Icons.schedule,
                        color: _accent, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(
                            disabled
                                ? 'Chưa có nguồn công việc'
                                : running
                                    ? 'Đang quét nguồn công việc…'
                                    : paused
                                        ? 'Đã tạm dừng quét định kỳ'
                                    : 'Lượt quét tiếp theo sau $remaining',
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600))),
                    Text(
                        last == null
                            ? 'Chưa quét'
                            : 'Lần trước ${TimeOfDay.fromDateTime(last).format(context)}',
                        style: const TextStyle(color: _muted, fontSize: 11)),
                  ]),
                  const SizedBox(height: 9),
                  LinearProgressIndicator(
                      value: running ? null : paused ? 0 : progress,
                      minHeight: 4,
                      color: _accent,
                      backgroundColor: _border),
                ]);
          }),
      if ('${scan['error'] ?? ''}'.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('Lượt quét gần nhất lỗi: ${scan['error']}',
            style: const TextStyle(color: Color(0xffffc889), fontSize: 11)),
      ],
      const SizedBox(height: 10),
      if ((_snapshot?['larkRealtime'] as Map?)?['enabled'] == true) ...[
        Text(
            (_snapshot?['larkRealtime'] as Map?)?['connected'] == true
                ? 'Lark realtime đang nghe tin gửi tới bot · ${paused ? 'quét dự phòng đã dừng' : 'quét dự phòng vẫn hoạt động'}'
                : 'Lark realtime chưa kết nối · ${paused ? 'quét dự phòng đã dừng' : 'đang dùng quét dự phòng'}${(_snapshot?['larkRealtime'] as Map?)?['error'] == null ? '' : ': ${(_snapshot?['larkRealtime'] as Map?)?['error']}'}',
            style: const TextStyle(color: _muted, fontSize: 11)),
        const SizedBox(height: 8),
      ],
      if ((_snapshot?['slackRealtime'] as Map?)?['enabled'] == true) ...[
        Text(
            (_snapshot?['slackRealtime'] as Map?)?['connected'] == true
                ? 'Slack Socket Mode đang nghe tin mới · ${paused ? 'quét dự phòng đã dừng' : 'quét dự phòng vẫn hoạt động'}'
                : 'Slack Socket Mode chưa kết nối · ${paused ? 'quét dự phòng đã dừng' : 'đang dùng quét dự phòng'}${(_snapshot?['slackRealtime'] as Map?)?['error'] == null ? '' : ': ${(_snapshot?['slackRealtime'] as Map?)?['error']}'}',
            style: const TextStyle(color: _muted, fontSize: 11)),
        const SizedBox(height: 8),
      ],
      Wrap(
          spacing: 14,
          runSpacing: 0,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Text('Tự phân tích tin mới',
                  style: TextStyle(color: _muted, fontSize: 12)),
              Switch(
                  value: automation['autoAnalyze'] == true,
                  onChanged: _busy || _demo
                      ? null
                      : (value) => _setAutomation(autoAnalyze: value)),
            ]),
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Text('Tự trả lời sau phân tích',
                  style: TextStyle(color: _muted, fontSize: 12)),
              Switch(
                  value: automation['autoReply'] == true,
                  onChanged: _busy || _demo
                      ? null
                      : (value) => _setAutomation(autoReply: value)),
            ]),
          ]),
      const SizedBox(height: 6),
      Row(children: [
        const Text('Người trả lời Lark:',
            style: TextStyle(color: _muted, fontSize: 12)),
        const SizedBox(width: 8),
        DropdownButton<String>(
          value: automation['replyAs'] == 'bot' ? 'bot' : 'user',
          items: const [
            DropdownMenuItem(value: 'user', child: Text('Tài khoản cá nhân')),
            DropdownMenuItem(value: 'bot', child: Text('Bot ứng dụng')),
          ],
          onChanged: _busy || _demo
              ? null
              : (value) {
                  if (value != null) _setAutomation(replyAs: value);
                },
        ),
      ]),
      if (automation['replyAs'] == 'bot')
        Text(
            ((_snapshot?['connections'] as List? ?? []).where((item) =>
                        item['id'] == 'lark_personal').firstOrNull?['canSendBot'] == true)
                ? 'Bot đã sẵn sàng. Hãy thêm bot vào nhóm Lark cần theo dõi; bot sẽ trả lời trong thread.'
                : 'Bot chưa sẵn sàng trong Lark CLI. Kiểm tra app bot và thêm bot vào nhóm. Nếu gửi lỗi, hệ thống sẽ không chuyển sang tài khoản cá nhân.',
            style: const TextStyle(color: _muted, fontSize: 11)),
      const Text(
          'Chỉ xử lý tin mới sau lần quét đầu. Tin thử do bạn tự gửi không được trả lời tự động.',
          style: TextStyle(color: _muted, fontSize: 11)),
    ]));
  }

  Widget _hostRequirementsPanel() {
    final rows = _snapshot?['hostRequirements'] as List? ?? [];
    if (rows.isEmpty) return const SizedBox.shrink();
    final required = rows.where((raw) => raw['required'] == true).toList();
    final ready = required.where((raw) => raw['status'] == 'ready').length;
    final missing = required.where((raw) => raw['status'] != 'ready').toList();
    final optionalMissing = rows.where((raw) => raw['required'] != true &&
      raw['status'] != 'ready').length;
    return _panel(child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading('TRẠNG THÁI HOST', 'Sẵn sàng vận hành',
          trailing: _badge('$ready/${required.length} bắt buộc',
            missing.isEmpty ? _accent : const Color(0xffffc889))),
        const SizedBox(height: 6),
        Text(missing.isEmpty
          ? 'Máy host đã có đủ công cụ bắt buộc.${optionalMissing > 0 ? ' $optionalMissing kết nối tùy chọn chưa thiết lập.' : ''}'
          : 'Cần hoàn tất: ${missing.map((raw) => raw['name']).join(', ')}.',
          style: const TextStyle(color: _muted, fontSize: 12)),
        Theme(data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: const Text('Xem chi tiết công cụ và kết nối',
              style: TextStyle(color: Colors.white, fontSize: 13)),
            children: [for (final raw in rows) ...[
          const Divider(color: _border, height: 16),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(raw['status'] == 'ready' ? Icons.check_circle_outline :
              raw['status'] == 'optional' ? Icons.remove_circle_outline :
              Icons.error_outline, size: 18,
              color: raw['status'] == 'ready' ? _accent :
                raw['status'] == 'optional' ? _muted : const Color(0xffffc889)),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${raw['name']}${raw['required'] == true ? ' · bắt buộc' : ' · tùy chọn'}',
                  style: const TextStyle(color: Colors.white,
                    fontWeight: FontWeight.w700, fontSize: 13)),
                Text('${raw['detail'] ?? ''}',
                  style: const TextStyle(color: _muted, fontSize: 12)),
                if (raw['status'] != 'ready')
                  Text('${raw['hint'] ?? ''}',
                    style: const TextStyle(color: Color(0xffffc889), fontSize: 11)),
              ])),
            if ('${raw['url'] ?? ''}'.startsWith('https://'))
              TextButton.icon(onPressed: () => launchUrl(Uri.parse('${raw['url']}'),
                webOnlyWindowName: '_blank'),
                icon: const Icon(Icons.open_in_new, size: 14),
                label: const Text('Cài đặt')),
          ]),
        ]]),
        ),
      ],
    ));
  }

  Widget _quotaPanel() {
    final rows = _snapshot?['quotas'] as List? ?? [];
    if (rows.isEmpty) return const SizedBox.shrink();
    String category(String kind) => switch (kind) {
          'work' => 'TIN NHẮN',
          'model' => 'AI CLI',
          'repository' => 'GITLAB',
          'logs' || 'errors' || 'metrics' => 'LOG / METRIC',
          _ => 'NGUỒN KHÁC',
        };
    String state(String status) => switch (status) {
          'limited' => 'Đã chạm hạn mức',
          'measured' => 'Có số liệu',
          'disabled' => 'Đã tắt',
          'unavailable' => 'Chưa khả dụng',
          _ => 'Chưa có số liệu',
        };
    Color color(String status) => switch (status) {
          'limited' => const Color(0xffffa578),
          'measured' => _accent,
          'unavailable' => const Color(0xffffc889),
          _ => _muted,
        };
    return _panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _heading('Quota & hạn mức', 'Từng nguồn trên máy host',
          trailing: OutlinedButton.icon(
              onPressed: _busy || _demo ? null : _refreshQuotas,
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Kiểm tra lại'))),
      const SizedBox(height: 6),
      const Text(
          'Số còn lại chỉ hiện khi nguồn cung cấp dữ liệu quota. Trạng thái CLI đã đăng nhập không có nghĩa là còn lượt sử dụng.',
          style: TextStyle(color: _muted, fontSize: 11)),
      const SizedBox(height: 12),
      Wrap(spacing: 10, runSpacing: 10, children: [
        for (final raw in rows)
          Builder(builder: (context) {
            final item = raw as Map;
            final status = '${item['status'] ?? 'unknown'}';
            final remaining = item['remaining'] as num?;
            final limit = item['limit'] as num?;
            final reset =
                DateTime.tryParse('${item['resetAt'] ?? ''}')?.toLocal();
            final checked =
                DateTime.tryParse('${item['checkedAt'] ?? ''}')?.toLocal();
            final detail = '${item['detail'] ?? ''}';
            final isLarkApi =
                item['id'] == 'lark_personal' || item['id'] == 'lark';
            return Container(
                width: 245,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: _background,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _border)),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(category('${item['kind']}'),
                          style: const TextStyle(
                              color: _muted, fontSize: 10, letterSpacing: 1.1)),
                      const SizedBox(height: 5),
                      Text('${item['name']}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700)),
                      const SizedBox(height: 7),
                      Text(
                          remaining == null
                              ? (isLarkApi && status == 'limited'
                                  ? 'API báo lỗi quota'
                                  : state(status))
                              : '${remaining.toString()} ${item['unit'] ?? 'lượt'} còn lại${limit == null ? '' : ' / ${limit.toString()}'}',
                          style: TextStyle(
                              color: color(status),
                              fontWeight: FontWeight.w600,
                              fontSize: 12)),
                      if (remaining != null && limit != null && limit > 0) ...[
                        const SizedBox(height: 7),
                        LinearProgressIndicator(
                            value:
                                (remaining / limit).clamp(0.0, 1.0).toDouble(),
                            minHeight: 4,
                            color: color(status),
                            backgroundColor: _border),
                      ],
                      if (reset != null) ...[
                        const SizedBox(height: 6),
                        Text(
                            'Làm mới ${reset.day}/${reset.month} · ${TimeOfDay.fromDateTime(reset).format(context)}',
                            style:
                                const TextStyle(color: _muted, fontSize: 11)),
                      ],
                      if (detail.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(detail,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style:
                                const TextStyle(color: _muted, fontSize: 11)),
                      ],
                      if (isLarkApi) ...[
                        const SizedBox(height: 8),
                        const Text(
                            'Số lượt đã dùng nằm ở Lark Admin → Billing → My Quota → API usage. Host chưa đọc được số này tự động.',
                            style: TextStyle(color: _muted, fontSize: 11)),
                        if (item['appId'] != null) ...[
                          const SizedBox(height: 4),
                          SelectableText(
                              'CLI ${item['profile'] ?? ''} · App ID: ${item['appId']}',
                              style:
                                  const TextStyle(color: _muted, fontSize: 11)),
                        ],
                        if (status == 'limited') ...[
                          const SizedBox(height: 4),
                          const Text(
                              'Lệnh CLI nhận lỗi 99991403. Nếu Admin còn lượt, hãy đối chiếu đúng tổ chức và App ID, rồi xem log API của ứng dụng.',
                              style: TextStyle(
                                  color: Color(0xffffa578), fontSize: 11)),
                        ],
                        const SizedBox(height: 5),
                        Wrap(spacing: 2, runSpacing: 0, children: [
                          TextButton.icon(
                              onPressed: () => launchUrl(
                                  Uri.parse('https://www.larksuite.com/admin'),
                                  webOnlyWindowName: '_blank'),
                              icon: const Icon(Icons.open_in_new, size: 14),
                              label: const Text('Lark Admin')),
                          TextButton.icon(
                              onPressed: () => launchUrl(
                                  Uri.parse(
                                      'https://open.larksuite.com/document/uAjLw4CM/ukTMukTMukTM/api-call-guide/api-billing'),
                                  webOnlyWindowName: '_blank'),
                              icon: const Icon(Icons.help_outline, size: 14),
                              label: const Text('Về quota API')),
                        ]),
                      ],
                      if (checked != null) ...[
                        const SizedBox(height: 6),
                        Text(
                            'Kiểm tra ${TimeOfDay.fromDateTime(checked).format(context)}',
                            style:
                                const TextStyle(color: _muted, fontSize: 10)),
                      ],
                    ]));
          }),
      ]),
    ]));
  }

  Widget _workflowPanel(List<dynamic> messages) {
    final tagged = messages.where((item) => item['mentionsMe'] == true).length;
    final bugs = messages.where((item) => item['isBug'] == true).length;
    final running = _jobs.where((job) => job['status'] == 'running').length;
    final replied =
        _jobs.where((job) => job['reply']?['status'] == 'sent').length;
    final verified = _jobs
        .where((job) =>
            job['review']?['approved'] == true &&
            job['review']?['skipped'] != true)
        .length;
    final held = _jobs
        .where((job) =>
            job['reply']?['status'] == 'review_blocked' ||
            job['patchReview']?['approved'] == false)
        .length;
    Widget step(String number, String title, String detail, IconData icon) =>
        Container(
            width: 265,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: _background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _border)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(
                  radius: 16,
                  backgroundColor: _accent.withValues(alpha: .15),
                  child: Text(number,
                      style: const TextStyle(color: _accent, fontSize: 12))),
              const SizedBox(width: 9),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(title,
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text(detail,
                        style: const TextStyle(color: _muted, fontSize: 11)),
                  ])),
              Icon(icon, color: _accent, size: 17),
            ]));
    return _panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _heading('Luồng xử lý', 'Từ tin báo đến phản hồi'),
      const SizedBox(height: 12),
      Wrap(spacing: 10, runSpacing: 10, children: [
        step('1', 'Nhận tin', '$tagged tin tag bạn · $bugs tin báo bug',
            Icons.alternate_email),
        step(
            '2',
            'Agent chính',
            '$running phiên đang chạy · ${_codingPrimary == 'claude' ? 'Claude' : 'Codex'}',
            Icons.manage_search),
        step('3', 'Kiểm chứng', '$verified đạt · $held cần xem lại',
            Icons.verified_outlined),
        step('4', 'Trả lời thread', '$replied phản hồi tự động đã gửi',
            Icons.reply_all_outlined),
      ]),
    ]));
  }

  Widget _analysisSourcesPanel() {
    final sources = _snapshot?['analysisSources'] as List? ?? [];
    const kinds = {
      'logs': 'Logs',
      'errors': 'Error tracking',
      'metrics': 'Metrics',
      'issues': 'Issues',
      'docs': 'Tài liệu',
      'other': 'Khác',
    };
    return _panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _heading('Nguồn phân tích', 'Logs, issue và tài liệu ngoài repo'),
      const SizedBox(height: 8),
      const Text(
          'Nối CLI hoặc script đã có trên host, ví dụ truy vấn Grafana, Sentry hay hệ thống nội bộ. Agent nhận kết quả cùng source code khi điều tra bug hoặc trả lời câu hỏi.',
          style: TextStyle(color: _muted, fontSize: 12)),
      const SizedBox(height: 12),
      if (sources.isEmpty)
        const Text('Chưa có nguồn ngoài repo.',
            style: TextStyle(color: _muted, fontSize: 12)),
      for (final raw in sources) ...[
        const Divider(color: _border),
        Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${raw['name']} · ${kinds[raw['kind']] ?? raw['kind']}',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w700)),
                Text(
                    '${raw['command']} ${(raw['args'] as List? ?? []).join(' ')}',
                    style: const TextStyle(color: _muted, fontSize: 11)),
                if (raw['lastCheck'] case final Map last)
                  Text(
                      last['status'] == 'ok'
                          ? 'Kiểm tra thành công'
                          : 'Lỗi nguồn: ${last['error'] ?? ''}',
                      style: TextStyle(
                          color: last['status'] == 'ok'
                              ? _accent
                              : const Color(0xffffc889),
                          fontSize: 11)),
              ]),
              Switch(
                  value: raw['enabled'] == true,
                  onChanged: _busy || _demo
                      ? null
                      : (value) => _changeAnalysisSource(
                          'set-enabled', '${raw['id']}',
                          enabled: value)),
              OutlinedButton(
                  onPressed: _busy || _demo
                      ? null
                      : () => _checkAnalysisSource('${raw['id']}'),
                  child: const Text('Kiểm tra')),
              IconButton(
                  tooltip: 'Xóa nguồn',
                  onPressed: _busy || _demo
                      ? null
                      : () => _changeAnalysisSource('remove', '${raw['id']}'),
                  icon: const Icon(Icons.delete_outline, color: _muted)),
            ]),
      ],
      const SizedBox(height: 12),
      _input(_sourceQuery, 'recent errors', 'Truy vấn thử nguồn'),
      const SizedBox(height: 14),
      const Text('Thêm nguồn CLI',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      Wrap(spacing: 10, runSpacing: 10, children: [
        SizedBox(width: 220, child: _input(_sourceName, 'Sentry', 'Tên nguồn')),
        SizedBox(
            width: 220,
            child: DropdownButtonFormField<String>(
                value: _sourceKind,
                dropdownColor: _surface,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                    labelText: 'Loại nguồn',
                    labelStyle: const TextStyle(color: _muted),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12))),
                items: kinds.entries
                    .map((entry) => DropdownMenuItem(
                        value: entry.key, child: Text(entry.value)))
                    .toList(),
                onChanged: (value) =>
                    setState(() => _sourceKind = value ?? 'other'))),
        SizedBox(
            width: 320,
            child: _input(_sourceCommand, '/path/to/cli', 'Lệnh trên host')),
      ]),
      const SizedBox(height: 10),
      _input(_sourceArgs, '["search", "{query}"]', 'Tham số CLI (mảng JSON)'),
      const SizedBox(height: 6),
      const Text(
          'Biến hỗ trợ: {query}, {messageId}, {chatId}, {issue}. Lệnh chạy trực tiếp, không qua shell; giữ token trong môi trường của host.',
          style: TextStyle(color: _muted, fontSize: 11)),
      const SizedBox(height: 10),
      FilledButton.icon(
          onPressed: _busy || _demo ? null : _addAnalysisSource,
          icon: const Icon(Icons.add, size: 17),
          label: const Text('Lưu nguồn phân tích')),
    ]));
  }

  Widget _cliStatusPanel() {
    final clis = _snapshot?['cli'] as List? ?? [];
    String statusLabel(String status) => switch (status) {
          'ready' => 'Sẵn sàng',
          'installed' => 'Đã cài',
          'auth_required' => 'Cần đăng nhập',
          'missing' => 'Chưa cài',
          _ => 'Lỗi kiểm tra',
        };
    return _panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _heading('CLI AI trên host', 'Trạng thái và hướng dẫn cài',
          trailing: OutlinedButton.icon(
              onPressed: _busy || _demo ? null : _refreshCliStatus,
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Kiểm tra lại'))),
      const SizedBox(height: 8),
      const Text(
          'Claude và Codex có thể làm agent chính. CLI có adapter headless có thể tham gia kiểm chứng; CLI khác cần cấu hình adapter trước khi dùng.',
          style: TextStyle(color: _muted, fontSize: 12)),
      for (final raw in clis) ...[
        const Divider(color: _border),
        Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('${raw['name']} · ${raw['command']}',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700)),
              _badge(
                  statusLabel('${raw['status']}'),
                  raw['status'] == 'ready' || raw['status'] == 'installed'
                      ? _accent
                      : const Color(0xfff6d47c)),
              if ('${raw['version'] ?? ''}'.isNotEmpty)
                Text('${raw['version']}',
                    style: const TextStyle(color: _muted, fontSize: 11)),
              if (raw['reviewerCapable'] == true &&
                  raw['integrated'] != true &&
                  raw['status'] == 'installed')
                _badge('CÓ THỂ KIỂM CHỨNG', const Color(0xffd8b4ff)),
              if (raw['reviewerCapable'] != true &&
                  raw['integrated'] != true &&
                  raw['status'] == 'installed')
                _badge('CHƯA CÓ ADAPTER', const Color(0xffd8b4ff)),
            ]),
        if (raw['status'] == 'missing' || raw['status'] == 'auth_required') ...[
          const SizedBox(height: 7),
          SelectableText(
              '${raw['status'] == 'missing' ? raw['installHint'] ?? '' : raw['authHint'] ?? ''}',
              style: const TextStyle(color: _muted, fontSize: 12)),
          Wrap(spacing: 8, children: [
            TextButton.icon(
                onPressed: () => _copyCliHint(
                    '${raw['status'] == 'missing' ? raw['installHint'] ?? '' : raw['authHint'] ?? ''}'),
                icon: const Icon(Icons.copy, size: 14),
                label: const Text('Sao chép lệnh')),
            if ('${raw['installUrl'] ?? ''}'.startsWith('https://'))
              TextButton.icon(
                  onPressed: () => launchUrl(Uri.parse('${raw['installUrl']}'),
                      webOnlyWindowName: '_blank'),
                  icon: const Icon(Icons.open_in_new, size: 14),
                  label: const Text('Hướng dẫn chính thức')),
          ]),
        ],
      ],
    ]));
  }

  Widget _modelPolicyPanel() {
    final clis = (_snapshot?['cli'] as List? ?? [])
        .where((raw) => raw['reviewerCapable'] == true)
        .toList();
    final fallback = _codingPrimary == 'claude' ? 'Codex' : 'Claude';
    final primary = _codingPrimary == 'claude' ? 'Claude' : 'Codex';
    final reviewCount = _reviewers.length;
    return _panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _heading('Điều phối mô hình', 'Agent chính và các vòng kiểm chứng'),
      const SizedBox(height: 8),
      const Text(
          'Một agent chính đọc code, phân tích và sửa bug. Nếu CLI hết quota hoặc lỗi xác thực, agent dự phòng tiếp quản khi an toàn. Các CLI kiểm chứng đọc lại bản nháp hoặc diff trước khi hệ thống tự trả lời.',
          style: TextStyle(color: _muted, fontSize: 12)),
      const SizedBox(height: 16),
      const Text('Agent chính · hiểu codebase và implement',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      const SizedBox(height: 7),
      Wrap(spacing: 9, runSpacing: 9, children: [
        for (final id in ['claude', 'codex'])
          ChoiceChip(
              label: Text(id == 'claude' ? 'Claude' : 'Codex'),
              selected: _codingPrimary == id,
              onSelected: _busy || _demo
                  ? null
                  : (_) => setState(() {
                        _codingPrimary = id;
                        if (_reviewers.remove(id) && _reviewers.isEmpty) {
                          _reviewers.add(id == 'claude' ? 'codex' : 'claude');
                        }
                        _modelPolicyDirty = true;
                      })),
        _badge('Dự phòng: $fallback', _muted),
      ]),
      const SizedBox(height: 16),
      const Divider(color: _border),
      const SizedBox(height: 8),
      const Text('Người kiểm chứng độc lập',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      const SizedBox(height: 5),
      const Text(
          'Chọn tối đa 3 CLI khác agent chính. Tất cả phải đồng ý trong một vòng; nếu có góp ý, agent chính sửa rồi kiểm tra lại. Nếu hết vòng mà chưa đạt, bản nháp/bản vá được giữ để xem xét và không tự gửi.',
          style: TextStyle(color: _muted, fontSize: 12)),
      const SizedBox(height: 7),
      for (final raw in clis)
        ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text('${raw['name']}',
                style: const TextStyle(color: Colors.white, fontSize: 13)),
            subtitle: Text(
                (raw['status'] == 'ready'
                        ? 'Đã xác thực · có thể chạy'
                        : raw['status'] == 'installed'
                            ? 'Đã cài · quyền đăng nhập sẽ được xác nhận khi chạy'
                            : raw['status'] == 'auth_required'
                                ? 'Cần đăng nhập trước khi dùng'
                                : 'Chưa cài trên host') +
                    (raw['reviewProbe'] is Map
                        ? ' · ${raw['reviewProbe']['status'] == 'ready' ? 'thử chạy đạt' : raw['reviewProbe']['detail'] ?? 'thử chạy lỗi'}'
                        : ''),
                style: const TextStyle(color: _muted, fontSize: 11)),
            leading: IconButton(
                tooltip: 'Thử CLI kiểm chứng',
                onPressed: _busy ||
                        _demo ||
                        !['ready', 'installed'].contains(raw['status'])
                    ? null
                    : () => _probeReviewer('${raw['id']}'),
                icon: Icon(Icons.play_circle_outline,
                    color: ['ready', 'installed'].contains(raw['status'])
                        ? _accent
                        : _muted)),
            trailing: Checkbox(
                activeColor: _accent,
                value: _reviewers.contains('${raw['id']}'),
                onChanged: _busy ||
                        _demo ||
                        raw['id'] == _codingPrimary ||
                        (!_reviewers.contains('${raw['id']}') &&
                            (!['ready', 'installed'].contains(raw['status']) ||
                                (raw['reviewProbe'] is Map &&
                                    raw['reviewProbe']['status'] == 'error')))
                    ? null
                    : (selected) => setState(() {
                          if (selected == true && _reviewers.length < 3) {
                            _reviewers.add('${raw['id']}');
                          } else if (selected == false) {
                            _reviewers.remove('${raw['id']}');
                            if (_reviewers.isEmpty) {
                              _reviewReplies = false;
                              _reviewFixes = false;
                            }
                          }
                          _modelPolicyDirty = true;
                        }))),
      const SizedBox(height: 12),
      Wrap(
          spacing: 16,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Tối đa số vòng',
                style: TextStyle(color: Colors.white, fontSize: 12)),
            DropdownButton<int>(
                value: _maxReviewRounds,
                dropdownColor: _surface,
                style: const TextStyle(color: Colors.white),
                items: [1, 2, 3]
                    .map((count) => DropdownMenuItem(
                        value: count, child: Text('$count vòng')))
                    .toList(),
                onChanged: _busy || _demo
                    ? null
                    : (value) => setState(() {
                          _maxReviewRounds = value ?? 2;
                          _modelPolicyDirty = true;
                        })),
            _badge('$primary → $reviewCount kiểm chứng viên', _accent),
          ]),
      SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Kiểm chứng trước khi reply',
              style: TextStyle(color: Colors.white, fontSize: 13)),
          subtitle: const Text(
              'Áp dụng cho bản nháp, câu trả lời đồng nghiệp và Lark tự động',
              style: TextStyle(color: _muted, fontSize: 11)),
          activeColor: _accent,
          value: _reviewReplies,
          onChanged: _busy || _demo || _reviewers.isEmpty
              ? null
              : (value) => setState(() {
                    _reviewReplies = value;
                    _modelPolicyDirty = true;
                  })),
      SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Kiểm chứng bản vá bug',
              style: TextStyle(color: Colors.white, fontSize: 13)),
          subtitle: const Text(
              'Đọc diff và kết quả test, yêu cầu sửa nếu có vấn đề',
              style: TextStyle(color: _muted, fontSize: 11)),
          activeColor: _accent,
          value: _reviewFixes,
          onChanged: _busy || _demo || _reviewers.isEmpty
              ? null
              : (value) => setState(() {
                    _reviewFixes = value;
                    _modelPolicyDirty = true;
                  })),
      const SizedBox(height: 10),
      FilledButton.icon(
          onPressed:
              _busy || _demo || !_modelPolicyDirty ? null : _saveModelPolicy,
          icon: const Icon(Icons.save_outlined, size: 17),
          label: Text(_modelPolicyDirty ? 'Lưu điều phối' : 'Đã lưu')),
    ]));
  }

  Widget _settingsGroup(String title, String subtitle, IconData icon,
      Widget child) =>
      Container(
        decoration: BoxDecoration(
          color: _surface,
          border: Border.all(color: _border),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            leading: Icon(icon, color: _accent, size: 20),
            tilePadding: const EdgeInsets.symmetric(horizontal: 18),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            title: Text(title, style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.w700)),
            subtitle: Text(subtitle, style: const TextStyle(
              color: _muted, fontSize: 12)),
            children: [child],
          ),
        ),
      );

  Widget _settingsPanel() {
    final connections = _snapshot?['connections'] as List? ?? [];
    final workspace = _snapshot?['workspace'] as Map? ?? {};
    final repoCount = (workspace['repos'] as List? ?? []).length +
      (workspace['configuredRepos'] as List? ?? []).length;
    final gitlabCount = (workspace['gitlabRepos'] as List? ?? []).length;
    final sourceCount = (_snapshot?['analysisSources'] as List? ?? [])
      .where((source) => source['enabled'] == true).length;
    final agents = _snapshot?['cli'] as List? ?? [];
    final readyAgents = agents.where((agent) => agent['status'] == 'ready').length;
    final lark = connections.where((item) => item['id'] == 'lark_personal').firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _heading('CÀI ĐẶT', 'Kết nối máy host và nguồn công việc'),
        const SizedBox(height: 8),
        const Text('Chọn từng mục bên dưới để cấu hình. Trạng thái vận hành và nút dừng quét nằm ở Tổng quan.',
          style: TextStyle(color: _muted, fontSize: 12)),
      ])),
      const SizedBox(height: 12),
      _settingsGroup('1. Kết nối host và Lark',
        lark == null ? 'Chưa có Lark' :
          'Lark: ${lark['detail'] ?? 'chưa kết nối'} · ${lark['connected'] == true ? 'sẵn sàng' : 'cần kiểm tra'}',
        Icons.link_outlined,
        _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Host: ${_endpoint.text.isEmpty ? 'Chưa kết nối' : _endpoint.text}',
            style: const TextStyle(color: Colors.white, fontSize: 12)),
          if (lark != null) ...[
            const SizedBox(height: 8),
            SelectableText('Lark CLI: profile ${lark['profile'] ?? '(mặc định)'} · App ID ${lark['appId'] ?? '(chưa có)'}',
              style: const TextStyle(color: _muted, fontSize: 12)),
          ],
          const SizedBox(height: 10),
          for (final connection in connections)
            Padding(padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                Icon(connection['connected'] == true ? Icons.check_circle_outline : Icons.error_outline,
                  size: 16, color: connection['connected'] == true ? _accent : const Color(0xffffc889)),
                const SizedBox(width: 7),
                Expanded(child: Text('${connection['name']}: ${connection['detail'] ?? ''}',
                  style: const TextStyle(color: _muted, fontSize: 12))),
              ])),
          Theme(data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Đổi URL hoặc token của host',
                style: TextStyle(color: Colors.white, fontSize: 13)),
              children: [
                _input(_endpoint, 'https://agent.example.com', 'URL HTTPS'),
                const SizedBox(height: 10),
                _input(_token, 'Access token', 'Token', secret: true),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton.icon(onPressed: _busy ? null : () => _refresh(),
                    icon: const Icon(Icons.sync, size: 16),
                    label: const Text('Kết nối / làm mới')),
                  OutlinedButton.icon(onPressed: _busy ? null : _connectLocal,
                    icon: const Icon(Icons.computer, size: 16),
                    label: const Text('Kết nối máy này')),
                ]),
              ],
            )),
        ])),
      ),
      const SizedBox(height: 12),
      _settingsGroup('2. Source code',
        '$repoCount repo local · $gitlabCount repo GitLab dự phòng',
        Icons.code_outlined, _repoPanel()),
      const SizedBox(height: 12),
      _settingsGroup('3. Logs và tài liệu',
        '$sourceCount nguồn phân tích đang bật',
        Icons.manage_search_outlined, _analysisSourcesPanel()),
      const SizedBox(height: 12),
      _settingsGroup('4. AI và kiểm chứng',
        '$readyAgents CLI sẵn sàng · chọn agent chính và người kiểm chứng',
        Icons.smart_toy_outlined,
        Column(children: [_cliStatusPanel(), const SizedBox(height: 12),
          _modelPolicyPanel()])),
      const SizedBox(height: 12),
      _settingsGroup('5. Quota và giới hạn',
        'Xem trạng thái sử dụng và đường dẫn tới nhà cung cấp',
        Icons.data_usage_outlined, _quotaPanel()),
    ]);
  }

  Widget _directPanel() {
    final person = _directPeople
        .where((item) => item['id'] == _directRecipientId)
        .firstOrNull;
    final draftJob =
        _jobs.where((item) => item['id'] == _directDraftJobId).firstOrNull;
    final ready = draftJob?['status'] == 'completed' &&
        (draftJob?['review'] as Map?)?['approved'] == true;
    final bothDocuments = _directPath.text.trim().isNotEmpty &&
        _directMarkdown.text.trim().isNotEmpty;
    final sourceChanged = _directPreview != null &&
        (_directPath.text.trim().isNotEmpty
            ? _directPreview!['source'] != _directPath.text.trim()
            : _directPreview!['text'] != _directMarkdown.text);
    return _panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _heading('TIN RIÊNG', 'Soạn theo ngữ cảnh người nhận'),
      const SizedBox(height: 6),
      const Text(
          'Nhập yêu cầu, chọn đúng người trong Lark, rồi xem bản nháp và tài liệu trước khi gửi bằng tài khoản của bạn.',
          style: TextStyle(color: _muted, fontSize: 13)),
      const SizedBox(height: 18),
      _input(_directCommand, 'Gởi tài liệu markdown cho Quốc Huỳnh',
          'Bạn muốn làm gì?'),
      const SizedBox(height: 10),
      FilledButton.icon(
        style: FilledButton.styleFrom(
            disabledBackgroundColor: const Color(0xff26354a),
            disabledForegroundColor: _muted),
        onPressed: _busy || _demo || _directCommand.text.trim().length < 3
            ? null
            : _findDirectPeople,
        icon: const Icon(Icons.person_search_outlined, size: 17),
        label: const Text('1. Tìm người nhận'),
      ),
      if (_directSearched) ...[
        const SizedBox(height: 14),
        Text(
            _directPeople.isEmpty
                ? 'Không tìm thấy người phù hợp. Thử tên đầy đủ hoặc email.'
                : 'Chọn đúng người nhận trong ${_directPeople.length} kết quả:',
            style: const TextStyle(color: _muted, fontSize: 12)),
        for (final raw in _directPeople) ...[
          const SizedBox(height: 6),
          InkWell(
            onTap: () => setState(() {
              _directRecipientId = '${raw['id']}';
              _directDraftJobId = null;
              _directPreview = null;
              _directIntro.clear();
            }),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                  border: Border.all(
                      color:
                          _directRecipientId == raw['id'] ? _accent : _border),
                  borderRadius: BorderRadius.circular(10)),
              child: Row(children: [
                Icon(
                    _directRecipientId == raw['id']
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: _directRecipientId == raw['id'] ? _accent : _muted),
                const SizedBox(width: 10),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text('${raw['name']}',
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600)),
                      Text(
                          [raw['email'], raw['department'], raw['chatHint']]
                              .where((value) => '$value'.isNotEmpty)
                              .join(' · '),
                          style: const TextStyle(color: _muted, fontSize: 11)),
                    ])),
                if (raw['hasChatted'] == true) _badge('ĐÃ TỪNG CHAT', _accent),
              ]),
            ),
          ),
        ],
      ],
      if (person != null) ...[
        const SizedBox(height: 18),
        const Text('Tài liệu Markdown',
            style: TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 5),
        const Text(
            'Dán nội dung hoặc nhập đường dẫn file .md trên máy host trong thư mục source đã cho phép. Tài liệu sẽ được gửi nguyên văn dưới dạng tin Markdown.',
            style: TextStyle(color: _muted, fontSize: 12)),
        const SizedBox(height: 12),
        _input(_directPath, '/path/to/repo/docs/guide.md',
            'Đường dẫn file trên host (tùy chọn)'),
        const SizedBox(height: 10),
        _input(
            _directMarkdown, '# Tài liệu\n\nNội dung...', 'Hoặc dán Markdown',
            lines: 6),
        if (bothDocuments)
          const Text('Chỉ dùng một nguồn: file trên host hoặc nội dung dán.',
              style: TextStyle(color: Color(0xffffc889), fontSize: 12)),
        const SizedBox(height: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(
              disabledBackgroundColor: const Color(0xff26354a),
              disabledForegroundColor: _muted),
          onPressed: _busy ||
                  _demo ||
                  bothDocuments ||
                  (_directPath.text.trim().isEmpty &&
                      _directMarkdown.text.trim().isEmpty)
              ? null
              : _draftDirect,
          icon: const Icon(Icons.auto_awesome_outlined, size: 17),
          label: const Text('2. Soạn lời nhắn với AI'),
        ),
      ],
      if (draftJob != null) ...[
        const SizedBox(height: 18),
        _badge(
            draftJob['status'] == 'completed'
                ? 'BẢN NHÁP SẴN SÀNG'
                : draftJob['status'] == 'failed'
                    ? 'SOẠN LỖI'
                    : 'AI ĐANG SOẠN',
            draftJob['status'] == 'completed'
                ? _accent
                : const Color(0xffffc889)),
        const SizedBox(height: 8),
        Text('${draftJob['contextNote'] ?? ''}',
            style: const TextStyle(color: _muted, fontSize: 12)),
        if (draftJob['status'] == 'failed')
          Text('${draftJob['output']}',
              style: const TextStyle(color: Color(0xffffa6a6), fontSize: 12)),
        if (ready && _directPreview != null) ...[
          const SizedBox(height: 12),
          _input(_directIntro, 'Lời nhắn...', 'Lời nhắn có thể chỉnh sửa',
              lines: 4),
          const SizedBox(height: 8),
          Text(
              'Tài liệu: ${_directPreview!['source']} · ${('${_directPreview!['text']}').length} ký tự',
              style: const TextStyle(color: _muted, fontSize: 12)),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
                disabledBackgroundColor: const Color(0xff26354a),
                disabledForegroundColor: _muted),
            onPressed: _busy ||
                    _demo ||
                    sourceChanged ||
                    bothDocuments ||
                    draftJob['sentAt'] != null ||
                    _directIntro.text.trim().isEmpty
                ? null
                : _sendDirect,
            icon: const Icon(Icons.send_outlined, size: 17),
            label: const Text('3. Xem lại và gửi riêng'),
          ),
          if (sourceChanged)
            const Text('Tài liệu đã đổi. Hãy soạn lại để gửi phiên bản mới.',
                style: TextStyle(color: Color(0xffffc889), fontSize: 12)),
          if (draftJob['sentAt'] != null)
            const Text('Đã gửi tin riêng. Không thể gửi trùng bản nháp này.',
                style: TextStyle(color: _accent, fontSize: 12)),
        ],
      ],
    ]));
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 900;
    final messages = _snapshot?['messages'] as List<dynamic>? ?? [];
    final testMessages = _snapshot?['testMessages'] as List<dynamic>? ?? [];
    final issues = _snapshot?['issues'] as List<dynamic>? ?? [];
    final workspace = _snapshot?['workspace'] as Map<String, dynamic>? ?? {};
    final hasIssueSources = workspace['gitlabIssuesConfigured'] == true || [
      ...(workspace['repos'] as List? ?? []),
      ...(workspace['configuredRepos'] as List? ?? []),
    ].any((repo) => repo is Map && repo['github'] != null);
    final tasks = _snapshot?['tasks'] as List<dynamic>? ?? [];
    final targets = _snapshot?['targets'] as List<dynamic>? ?? [];
    final today = DateTime.now();
    final messagesToday = messages.where((item) {
      final date = DateTime.tryParse('${item['time'] ?? ''}')?.toLocal();
      return date != null &&
          date.year == today.year &&
          date.month == today.month &&
          date.day == today.day;
    }).length;
    final dueToday = tasks.where((item) {
      final date = DateTime.tryParse('${item['due'] ?? ''}')?.toLocal();
      return date != null &&
          date.year == today.year &&
          date.month == today.month &&
          date.day == today.day;
    }).length;
    final active = _jobs
        .where((job) => job['status'] == 'running' || job['status'] == 'queued')
        .length;
    final larkUnavailable = (_snapshot?['errors'] as List? ?? [])
        .any((error) => '$error'.contains('Lark'));

    return Scaffold(
      backgroundColor: _background,
      body: SingleChildScrollView(
        padding:
            EdgeInsets.fromLTRB(compact ? 18 : 32, 28, compact ? 18 : 32, 48),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1400),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(
                  spacing: 20,
                  runSpacing: 16,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                            color: _accent.withValues(alpha: .13),
                            borderRadius: BorderRadius.circular(15)),
                        child: const Icon(Icons.hub_rounded, color: _accent)),
                    const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('AGENT HUB',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 26,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: .4)),
                          Text('Trạm làm việc AI trên máy host 24/7',
                              style: TextStyle(color: _muted, fontSize: 13)),
                        ]),
                    if (_snapshot != null)
                      _badge(
                          _demo
                              ? '●  DEMO · dữ liệu minh họa'
                              : '●  Đã kết nối',
                          _demo ? const Color(0xfff6d47c) : _accent),
                      if (!_demo && Uri.base.host == '127.0.0.1')
                        OutlinedButton.icon(
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: _token.text));
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Đã sao chép token host. Chỉ dán vào Agent Hub trên máy của bạn.')));
                          },
                          icon: const Icon(Icons.copy, size: 16),
                          label: const Text('Sao chép token cho máy khác'),
                        ),
                  ]),
              const SizedBox(height: 22),
              if (_snapshot == null)
                _panel(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      _heading('Kết nối riêng tư', 'Máy host của bạn'),
                      const SizedBox(height: 8),
                      const Text('Trang web là bảng điều khiển. AI và công cụ làm việc chạy trên máy host.',
                          style: TextStyle(color: _muted, fontSize: 13)),
                      const SizedBox(height: 16),
                      const Text('1. Agent Hub chạy trên máy đang mở Chrome',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                          onPressed: _busy ? null : _connectLocal,
                          icon: const Icon(Icons.computer, size: 17),
                          label: Text(Uri.base.scheme == 'https'
                              ? 'Mở Agent Hub trên máy này' : 'Kết nối máy này')),
                      const SizedBox(height: 6),
                      const Text('Mở địa chỉ local và tự kết nối, không cần nhập URL hoặc token. Máy này phải đang chạy Agent Hub; nếu chưa, chạy flutter build web và node agent_hub/start_local.mjs trong thư mục dự án.',
                          style: TextStyle(color: _muted, fontSize: 12)),
                      const SizedBox(height: 6),
                      const Text('Đang mở trên Windows? 127.0.0.1 là Windows, không phải Mac. Nếu dùng cùng mạng, bật Remote Login trên Mac và tạo SSH tunnel từ Windows tới Mac trước khi bấm nút trên.',
                          style: TextStyle(color: _muted, fontSize: 12)),
                      const SizedBox(height: 16),
                      ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          childrenPadding: EdgeInsets.zero,
                          title: const Text('2. Agent Hub chạy trên máy khác',
                              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                          subtitle: const Text('Nhập URL HTTPS và token của host',
                              style: TextStyle(color: _muted, fontSize: 12)),
                          children: [
                            const Text('127.0.0.1 trên máy này không phải MacBook. Trên Mac, tạo URL HTTPS cho API host rồi sao chép token từ trang Agent Hub local trên Mac. Mở trang Agent Hub công khai trên Windows, dán URL HTTPS và token vào đây.',
                                style: TextStyle(color: _muted, fontSize: 12)),
                            const SizedBox(height: 10),
                            if (compact) ...[
                              _input(_endpoint, 'https://agent.example.com', 'URL HTTPS của host'),
                              const SizedBox(height: 10),
                              _input(_token, 'Access token', 'Token', secret: true),
                            ] else Row(children: [
                              Expanded(flex: 2, child: _input(_endpoint,
                                  'https://agent.example.com', 'URL HTTPS của host')),
                              const SizedBox(width: 12),
                              Expanded(child: _input(_token, 'Access token',
                                  'Token', secret: true)),
                            ]),
                            const SizedBox(height: 10),
                            FilledButton.icon(onPressed: _busy ? null : () => _refresh(),
                                icon: const Icon(Icons.sync, size: 17),
                                label: const Text('Kết nối host HTTPS')),
                          ]),
                      const SizedBox(height: 10),
                      Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            OutlinedButton.icon(
                                onPressed: _busy ? null : _showDemo,
                                icon: const Icon(Icons.visibility_outlined,
                                    size: 17),
                                label: const Text('Xem demo')),
                            const Text(
                                'Token chỉ lưu trong phiên trình duyệt này.',
                                style: TextStyle(color: _muted, fontSize: 12)),
                          ]),
                      const SizedBox(height: 10),
                      const Text(
                          'Trang web dùng được trên mọi máy. Máy chạy Agent Hub cần Node.js, Git, Claude hoặc Codex CLI và nguồn tin công việc. Để truy cập từ máy khác, nhập URL HTTPS của host; localhost chỉ dùng trên chính máy host.',
                          style: TextStyle(color: _muted, fontSize: 12)),
                    ])),
              if (_error != null) ...[
                const SizedBox(height: 12),
                _panel(
                    child: Text(_error!,
                        style: const TextStyle(color: Color(0xffffa6a6)))),
              ],
              const SizedBox(height: 18),
              if (_snapshot == null)
                _emptyState()
              else ...[
                _panel(
                    padding: const EdgeInsets.all(16),
                    child: Wrap(
                        spacing: 20,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('ƯU TIÊN HÔM NAY',
                                    style: TextStyle(
                                        color: _accent,
                                        fontSize: 11,
                                        letterSpacing: 1.5,
                                        fontWeight: FontWeight.bold)),
                                Text(
                                    '${today.day.toString().padLeft(2, '0')}/${today.month.toString().padLeft(2, '0')}/${today.year}',
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700)),
                              ]),
                          _badge(
                              larkUnavailable && messagesToday == 0
                                  ? 'Chưa tải được tin Lark'
                                  : '$messagesToday tin hôm nay',
                              const Color(0xff84b5ff)),
                          _badge('$dueToday task đến hạn',
                              const Color(0xfff6d47c)),
                          if (hasIssueSources)
                            _badge('${issues.length} issue bug',
                                const Color(0xffffa578)),
                          _badge('$active agent đang chạy', _accent),
                        ])),
                const SizedBox(height: 12),
                if ((_snapshot!['errors'] as List).isNotEmpty) ...[
                  _panel(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        const Text('KẾT NỐI CẦN CHÚ Ý',
                            style: TextStyle(
                                color: Color(0xffffc889),
                                fontSize: 11,
                                fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        Text((_snapshot!['errors'] as List).join('\n'),
                            style: const TextStyle(
                                color: Color(0xffffc889), fontSize: 12)),
                      ])),
                  const SizedBox(height: 18),
                ],
                Wrap(spacing: 8, runSpacing: 8, children: [
                  _sectionButton(
                      'overview', 'Tổng quan', Icons.dashboard_outlined),
                  _sectionButton('inbox', 'Tin & xử lý', Icons.forum_outlined),
                  _sectionButton(
                      'direct', 'Soạn tin riêng', Icons.edit_note_outlined),
                  _sectionButton('settings', 'Cài đặt', Icons.tune_outlined),
                ]),
                const SizedBox(height: 16),
                if (_section == 'overview') ...[
                  _scanPanel(),
                  const SizedBox(height: 12),
                  _hostRequirementsPanel(),
                  const SizedBox(height: 12),
                  _panel(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        _heading('BƯỚC TIẾP THEO', 'Chọn việc cần làm'),
                        const SizedBox(height: 10),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          FilledButton.icon(
                              onPressed: () =>
                                  setState(() => _section = 'inbox'),
                              icon: const Icon(Icons.forum_outlined, size: 16),
                              label: Text(messages.isEmpty
                                  ? 'Mở hàng đợi tin'
                                  : 'Xem ${messages.length} tin cần xử lý')),
                          OutlinedButton.icon(
                              onPressed: () =>
                                  setState(() => _section = 'direct'),
                              icon: const Icon(Icons.edit_note_outlined,
                                  size: 16),
                              label: const Text('Soạn tin riêng')),
                          OutlinedButton.icon(
                              onPressed: () =>
                                  setState(() => _section = 'settings'),
                              icon: const Icon(Icons.tune_outlined, size: 16),
                              label: const Text('Kiểm tra tích hợp')),
                        ]),
                      ])),
                  const SizedBox(height: 12),
                  _panel(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        _heading('HOẠT ĐỘNG', 'Agent gần đây'),
                        const SizedBox(height: 10),
                        if (_jobs.isEmpty)
                          const Text('Chưa có phiên agent.',
                              style: TextStyle(color: _muted)),
                        for (final raw in _jobs.take(6))
                          _jobRow(raw as Map<String, dynamic>),
                      ])),
                ],
                if (_section == 'inbox') ...[
                  if (compact) ...[
                    _inbox(messages),
                    const SizedBox(height: 12),
                    _compose(targets),
                  ] else
                    Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: _inbox(messages)),
                          const SizedBox(width: 18),
                          Expanded(child: _compose(targets)),
                        ]),
                  const SizedBox(height: 12),
                  _workflowPanel(messages),
                  if (hasIssueSources) ...[
                    const SizedBox(height: 12),
                    _bugs(issues),
                  ],
                  if (testMessages.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _inbox(testMessages, testMode: true),
                  ],
                  if (tasks.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _panel(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          _heading('NGUỒN KHÁC', 'Việc cần làm'),
                          for (final raw in tasks.take(15)) ...[
                            const Divider(color: _border),
                            Text('${raw['title']}',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600)),
                            Text('${raw['source']}  ${raw['due'] ?? ''}',
                                style: const TextStyle(
                                    color: _muted, fontSize: 11)),
                            if ('${raw['detail'] ?? ''}'.isNotEmpty)
                              Text('${raw['detail']}',
                                  style: const TextStyle(
                                      color: _muted, fontSize: 12)),
                          ],
                        ])),
                  ],
                ],
                if (_section == 'direct') _directPanel(),
                if (_section == 'settings') _settingsPanel(),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Widget _input(TextEditingController controller, String hint, String label,
          {bool secret = false, int lines = 1}) =>
      TextField(
        controller: controller,
        obscureText: secret,
        maxLines: lines,
        style: const TextStyle(color: Colors.white, fontSize: 14),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          labelStyle: const TextStyle(color: _muted),
          hintStyle: const TextStyle(color: _muted),
          filled: true,
          fillColor: _background,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: _border)),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: _border)),
        ),
      );

  Widget _sectionButton(String id, String label, IconData icon) => ChoiceChip(
        selected: _section == id,
        onSelected: (_) => setState(() => _section = id),
        avatar:
            Icon(icon, size: 17, color: _section == id ? _background : _muted),
        label: Text(label),
        labelStyle: TextStyle(
            color: _section == id ? _background : Colors.white,
            fontWeight: FontWeight.w700),
        selectedColor: _accent,
        backgroundColor: _surface,
        side: const BorderSide(color: _border),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      );

  Widget _repoPanel() {
    final workspace = _snapshot?['workspace'] as Map<String, dynamic>? ?? {};
    final githubReady = workspace['githubAuthenticated'] == true;
    final gitlabRepos = workspace['gitlabRepos'] as List? ?? [];
    final hasGitHubRepos = [
      ...(workspace['repos'] as List? ?? []),
      ...(workspace['configuredRepos'] as List? ?? []),
    ].any((repo) => repo is Map && repo['github'] != null);
    return _panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _heading('Source code', 'Repo được phép phân tích'),
      const SizedBox(height: 8),
      const Text(
          'Nhập đường dẫn thư mục trên máy host chứa các repo frontend/backend. Agent chỉ được chọn repo đã lưu ở đây.',
          style: TextStyle(color: _muted, fontSize: 12)),
      const SizedBox(height: 12),
      TextField(
        controller: _repoRoot,
        onChanged: (_) => setState(() {
          _repoScanned = false;
          _repoDirty = true;
        }),
        style: const TextStyle(color: Colors.white, fontSize: 13),
        decoration: InputDecoration(
          labelText: 'Thư mục chứa repo trên máy host',
          labelStyle: const TextStyle(color: _muted),
          hintText: '/path/to/projects',
          hintStyle: const TextStyle(color: _muted),
          filled: true,
          fillColor: _background,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      const SizedBox(height: 10),
      Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
                onPressed: _busy || _demo ? null : _scanRepos,
                icon: const Icon(Icons.folder_open_outlined, size: 17),
                label: const Text('Quét repo')),
            FilledButton.icon(
                onPressed: _busy || _demo || !_repoScanned ? null : _saveRepos,
                icon: const Icon(Icons.check, size: 17),
                label: const Text('Lưu repo được phép đọc')),
            if (hasGitHubRepos)
              _badge(
                  githubReady
                      ? 'GitHub CLI đã xác thực'
                      : 'GitHub CLI chưa xác thực',
                  githubReady ? _accent : const Color(0xfff6d47c)),
          ]),
      if (hasGitHubRepos && !githubReady) ...[
        const SizedBox(height: 8),
        const Text(
            'Repo local vẫn phân tích được. Để đọc GitHub issue, chạy gh auth login -h github.com trên máy host.',
            style: TextStyle(color: _muted, fontSize: 11)),
      ],
      if (_discoveredRepos.isNotEmpty) ...[
        const SizedBox(height: 10),
        for (final raw in _discoveredRepos)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            activeColor: _accent,
            value: _repoSelectedPaths.contains('${raw['path']}'),
            onChanged: _busy || _demo || !_repoScanned
                ? null
                : (checked) => setState(() {
                      if (checked == true) {
                        _repoSelectedPaths.add('${raw['path']}');
                      } else {
                        _repoSelectedPaths.remove('${raw['path']}');
                      }
                    }),
            title: Text('${raw['name']}',
                style: const TextStyle(color: Colors.white)),
            subtitle: Text(
                '${raw['path']}${raw['github'] != null ? ' · GitHub ${raw['github']}' : ''}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: _muted, fontSize: 11)),
          ),
      ] else if (_repoScanned) ...[
        const SizedBox(height: 10),
        const Text('Không tìm thấy repo Git trong thư mục này hoặc ba cấp con.',
            style: TextStyle(color: _muted, fontSize: 12)),
      ],
      const SizedBox(height: 18),
      const Divider(color: _border),
      const SizedBox(height: 12),
      const Text('Repo GitLab khi không có bản local',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Text(workspace['gitlabIssuesConfigured'] == true
          ? 'GitLab issue đã kết nối; bug có nhãn sẽ xuất hiện trong hàng đợi.'
          : 'Để đọc GitLab issue, đặt gitlabIssues.host và AGENT_HUB_GITLAB_TOKEN trên máy host. Repo local vẫn dùng được để phân tích code.',
          style: const TextStyle(color: _muted, fontSize: 11)),
      const SizedBox(height: 5),
      const Text(
          'Agent dùng bản local trước. Nếu chưa có, host clone repo GitLab đã cho phép bằng phiên Git đăng nhập trên máy, đọc code trong job rồi xóa bản tạm. Không lưu token trong dashboard.',
          style: TextStyle(color: _muted, fontSize: 12)),
      if (gitlabRepos.isNotEmpty) ...[
        const SizedBox(height: 8),
        for (final raw in gitlabRepos)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('${raw['name']}',
                style: const TextStyle(color: Colors.white, fontSize: 13)),
            subtitle: Text('${raw['remote']}',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: _muted, fontSize: 11)),
            trailing: IconButton(
              tooltip: 'Bỏ quyền đọc repo GitLab',
              onPressed: _busy || _demo
                  ? null
                  : () => _removeGitlabRepo('${raw['remoteKey']}'),
              icon: const Icon(Icons.close, size: 18),
            ),
          ),
      ],
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        SizedBox(
            width: 190,
            child: _input(_gitlabRepoName, 'cs-backend', 'Tên repo GitLab')),
        SizedBox(
            width: 460,
            child: _input(_gitlabRepoUrl,
                'git@git.stacktech.org:group/project.git', 'GitLab clone URL')),
        FilledButton.icon(
            onPressed: _busy || _demo ? null : _addGitlabRepo,
            icon: const Icon(Icons.add, size: 17),
            label: const Text('Cho phép repo GitLab')),
      ]),
    ]));
  }

  Widget _badge(String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
            color: color.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(30)),
        child: Text(label,
            style: TextStyle(
                color: color, fontSize: 11, fontWeight: FontWeight.bold)),
      );

  Widget _emptyState() => _panel(
          child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
            Icon(Icons.dns_outlined, color: _accent, size: 32),
            SizedBox(height: 12),
            Text('Kết nối Agent Hub để xem công việc hôm nay',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            SizedBox(height: 8),
            Text(
                'Dịch vụ chạy trên máy luôn bật, dùng CLI và quyền truy cập có sẵn trên máy đó. ',
                style: TextStyle(color: _muted)),
          ]));

  Widget _inbox(List<dynamic> messages, {bool testMode = false}) => _panel(
          child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heading(
              testMode ? 'Kiểm tra Lark' : 'Tin cần xử lý',
              testMode
                  ? 'Tin bạn tự gửi · không tính là việc'
                  : 'Bug và tin tag bạn'),
          const SizedBox(height: 12),
          if (testMode)
            const Text(
                'Dùng các tin này để thử mở thread và phân tích bằng agent. Tin gửi từ một tài khoản Lark khác sẽ xuất hiện ở mục Hôm nay.',
                style: TextStyle(color: _muted, fontSize: 12)),
          if (messages.isEmpty)
            Text(
                (_snapshot?['errors'] as List? ?? [])
                        .any((error) => '$error'.contains('Lark'))
                    ? 'Lark chưa tải được tin do lỗi API. Xem thông báo kết nối ở phía trên và thử quét lại sau.'
                    : 'Chưa có tin từ người khác. Lượt quét tiếp theo ở Tổng quan; tin bạn tự gửi nằm trong Kiểm tra Lark.',
                style: const TextStyle(color: _muted)),
          for (final raw in messages.take(10)) ...[
            const Divider(color: _border),
            InkWell(
                onTap: () => _select(raw),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          _badge(
                              '${raw['source']}'.toUpperCase(),
                              raw['source'] == 'slack'
                                  ? const Color(0xffe4a4d7)
                                  : const Color(0xff8db6ff)),
                          const SizedBox(width: 8),
                          Expanded(
                              child: Text(
                                  '${raw['targetName']} · ${raw['author']}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: _muted, fontSize: 11))),
                          _messageJobStatus(raw as Map<String, dynamic>),
                        ]),
                        if (raw['selfTest'] == true) ...[
                          const SizedBox(height: 6),
                          _badge(
                              'TIN THỬ · BẠN TỰ GỬI', const Color(0xfff6d47c)),
                        ] else if (raw['mentionsMe'] == true) ...[
                          const SizedBox(height: 6),
                          _badge('@ TAG BẠN', const Color(0xfff6d47c)),
                        ],
                        if (raw['isBug'] == true &&
                            raw['selfTest'] != true) ...[
                          const SizedBox(height: 6),
                          _badge('BÁO BUG', const Color(0xffffa578)),
                        ],
                        const SizedBox(height: 8),
                        Text('${raw['text']}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 13)),
                        if (_larkItemUri(raw) != null)
                          Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                  onPressed: () => _openLarkItem(raw),
                                  icon: const Icon(Icons.open_in_new, size: 15),
                                  label: Text(raw['messageUrl'] != null
                                      ? 'Mở tin trong Lark'
                                      : 'Mở chat Lark'))),
                        if ((raw['relatedIssues'] as List? ?? [])
                            .isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                              'Liên quan: ${(raw['relatedIssues'] as List).map((issue) => '${issue['repo']} #${issue['number']}').join(', ')}',
                              style: const TextStyle(
                                  color: _accent, fontSize: 11)),
                        ],
                      ]),
                )),
          ],
        ],
      ));

  Widget _messageJobStatus(Map<String, dynamic> message) {
    final job = _jobs
        .where((item) =>
            item['messageId'] == message['id'] &&
            item['source'] == message['source'])
        .firstOrNull;
    if (job == null) return const SizedBox.shrink();
    final reply = job['reply'] as Map?;
    if (reply?['status'] == 'sent') return _badge('ĐÃ TRẢ LỜI', _accent);
    if (reply?['status'] == 'already_replied') {
      return _badge('ĐÃ CÓ PHẢN HỒI', _accent);
    }
    if (reply?['status'] == 'failed') {
      return _badge('LỖI GỬI', const Color(0xffffa578));
    }
    if (job['status'] == 'running' || job['status'] == 'queued') {
      return _badge('AI ĐANG XỬ LÝ', const Color(0xff8db6ff));
    }
    return _badge('ĐÃ PHÂN TÍCH', const Color(0xffd8b4ff));
  }

  Widget _compose(List<dynamic> targets) {
    final values = targets.map((e) => '${e['source']}:${e['id']}').toList();
    if (_target != null && !values.contains(_target)) _target = null;
    final selectedTarget = targets
        .where((item) => '${item['source']}:${item['id']}' == _target)
        .cast<dynamic>()
        .firstOrNull;
    final canSend = selectedTarget?['canSend'] != false;
    final autoReply = _selected != null &&
        (_snapshot?['automation'] as Map?)?['autoReply'] == true &&
        _selected?['selfTest'] != true;
    final existingReply =
        _selected != null && _thread.any((item) => item['self'] == true);
    return _panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _heading(
          'Chi tiết & hành động',
          _selected == null
              ? 'Chọn tin để điều tra'
              : 'Điều tra và trả lời thread',
          trailing: _selected == null
              ? TextButton.icon(
                  onPressed: () =>
                      setState(() => _newMessageOpen = !_newMessageOpen),
                  icon: Icon(
                      _newMessageOpen ? Icons.close : Icons.edit_outlined,
                      size: 16),
                  label: Text(_newMessageOpen ? 'Đóng' : 'Gửi tin mới'))
              : IconButton(
                  tooltip: 'Tin nhắn mới',
                  onPressed: () => setState(() {
                        _selected = null;
                        _thread = [];
                      }),
                  icon: const Icon(Icons.close, color: _muted))),
      const SizedBox(height: 12),
      if (_selected == null && !_newMessageOpen)
        const Text(
            'Mở một tin báo bug hoặc tin tag bạn ở bên trái để xem thread, phân tích source code và theo dõi phản hồi tự động.',
            style: TextStyle(color: _muted, fontSize: 13)),
      if (_selected != null || _newMessageOpen) ...[
        DropdownButtonFormField<String>(
          value: _target,
          dropdownColor: _surface,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
              labelText: 'Người nhận / kênh',
              labelStyle: const TextStyle(color: _muted),
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
          items: targets
              .map((raw) => DropdownMenuItem<String>(
                    value: '${raw['source']}:${raw['id']}',
                    child: Text('${raw['source']} · ${raw['name']}',
                        overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          onChanged: (value) => setState(() {
            _target = value;
            _selected = null;
            _thread = [];
          }),
        ),
        if (_selected != null) ...[
          Text(
              'Người báo: ${_selected!['author']} · ${_selected!['targetName']}',
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          if (existingReply) ...[
            _badge('BẠN ĐÃ TRẢ LỜI THREAD', _accent),
            const SizedBox(height: 8),
          ],
          if ((_selected!['relatedIssues'] as List? ?? []).isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final issue in _selected!['relatedIssues'] as List)
              Text(
                  '${issue['repo']} #${issue['number']} · ${issue['title']} — ${issue['reason']}',
                  style: const TextStyle(color: _accent, fontSize: 12)),
          ],
          const SizedBox(height: 12),
          for (final raw in _thread.take(12))
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text('${raw['author']}: ${raw['text']}',
                    style: const TextStyle(color: _muted, fontSize: 12))),
        ],
        const SizedBox(height: 12),
        _input(_message, 'Nội dung tin nhắn...', 'Nội dung', lines: 4),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
              onPressed:
                  _busy || _demo || _selected == null ? null : () => _analyze(),
              icon: const Icon(Icons.bug_report_outlined, size: 17),
              label: Text(
                  'Phân tích ${_codingPrimary == 'claude' ? 'Claude → Codex' : 'Codex → Claude'}')),
          OutlinedButton.icon(
              onPressed: _busy || _demo || _selected == null
                  ? null
                  : () => _analyze(autoWork: true),
              icon: const Icon(Icons.build_outlined, size: 17),
              label: const Text('Phân tích & sửa nếu đủ bằng chứng')),
          OutlinedButton.icon(
              onPressed: _busy || _demo || _selected == null ? null : _draft,
              icon: const Icon(Icons.auto_awesome, size: 17),
              label: const Text('Soạn bản nháp')),
          FilledButton.icon(
              onPressed: _busy ||
                      _demo ||
                      !canSend ||
                      _target == null ||
                      _message.text.trim().isEmpty
                  ? null
                  : _send,
              icon: const Icon(Icons.send_rounded, size: 17),
              label: Text(_selected == null
                  ? 'Gửi tin nhắn'
                  : 'Gửi trả lời vào thread')),
        ]),
        const SizedBox(height: 8),
        if (!canSend)
          const Text(
              'Lark cá nhân hiện ở chế độ đọc để phân tích; chưa cấp quyền gửi.',
              style: TextStyle(color: _muted, fontSize: 11)),
        Text(
            _selected == null
                ? 'Tin nhắn mới do bạn nhập sẽ được xác nhận trước khi gửi.'
                : autoReply
                    ? 'Sau khi phân tích xong, hệ thống tự trả lời thread và tag người báo bug. Bản nháp/kết quả vẫn hiện trong Hoạt động.'
                    : 'Bản nháp xuất hiện trong Hoạt động. Bạn kiểm tra rồi bấm Gửi.',
            style: const TextStyle(color: _muted, fontSize: 11)),
      ],
    ]));
  }

  Widget _bugs(List<dynamic> issues) => _panel(
          child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heading('Source code', 'Bug cần giải quyết'),
          const SizedBox(height: 10),
          if (issues.isEmpty)
            const Text('Chưa có issue gắn nhãn bug trong các repo đã cấu hình.',
                style: TextStyle(color: _muted)),
          for (final raw in issues.take(12)) ...[
            const Divider(color: _border),
            Row(children: [
              const Icon(Icons.bug_report_outlined,
                  color: Color(0xffffa578), size: 19),
              const SizedBox(width: 10),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text('${raw['title']}',
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w600)),
                    Text('${raw['source'] ?? 'github'} · ${raw['repo']} · #${raw['number']}',
                        style: const TextStyle(color: _muted, fontSize: 11)),
                  ])),
              const SizedBox(width: 8),
              OutlinedButton(
                  onPressed: _busy || _demo || raw['canSolve'] == false
                      ? null
                      : () => _solve(raw as Map<String, dynamic>),
                  child: Text(raw['canSolve'] == false
                      ? 'Cần repo local' : 'Giao agent')),
            ]),
          ],
        ],
      ));

  Widget _jobRow(Map<String, dynamic> job) {
    final id = '${job['id']}';
    final expanded = _jobExpanded[id] == true;
    final output = '${job['output'] ?? ''}';
    final canUseDraft = (job['type'] == 'draft' ||
            (job['type'] == 'analyze' && '${job['draft'] ?? ''}'.isNotEmpty)) &&
        job['status'] == 'completed' &&
        !['sent', 'already_replied']
            .contains((job['reply'] as Map?)?['status']) &&
        _selected?['source'] == job['source'] &&
        _selected?['targetId'] == job['targetId'] &&
        _selected?['threadId'] == job['threadId'];
    return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: _background,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          InkWell(
              onTap: () => setState(() => _jobExpanded[id] = !expanded),
              child: Row(children: [
                Icon(
                    job['type'] == 'solve'
                        ? Icons.build_outlined
                        : Icons.edit_note,
                    color: job['status'] == 'completed' ? _accent : _muted,
                    size: 18),
                const SizedBox(width: 8),
                Expanded(
                    child: Text('${job['label']}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 13))),
                _badge('${job['status']}',
                    job['status'] == 'completed' ? _accent : _muted),
                const SizedBox(width: 6),
                Icon(expanded ? Icons.expand_less : Icons.expand_more,
                    color: _muted),
              ])),
          if (output.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(output,
                maxLines: expanded ? null : 2,
                overflow:
                    expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                style:
                    const TextStyle(color: _muted, fontSize: 12, height: 1.45)),
          ],
          if (expanded) ...[
            if ((job['repoSources'] as List? ?? []).isNotEmpty) ...[
              Text(
                  'Code đã đọc: ${(job['repoSources'] as List).map((item) => '${item['name']} (${item['source'] == 'gitlab' ? 'GitLab' : 'local'})').join(', ')}',
                  style: const TextStyle(color: _muted, fontSize: 11)),
              const SizedBox(height: 8),
            ],
            if (job['triage'] case final Map triage) ...[
              Text(
                  'Phân loại: ${triage['kind']} · ${triage['action']} · ${triage['reason']}',
                  style: const TextStyle(color: _muted, fontSize: 11)),
              const SizedBox(height: 8),
            ],
            if (job['implementation'] case final Map implementation) ...[
              Text(
                  'Code: ${implementation['status']} · ${implementation['repo']}${job['worktree'] != null ? ' · ${job['worktree']}' : ''}',
                  style: const TextStyle(color: _accent, fontSize: 11)),
              const SizedBox(height: 8),
            ],
            if ((job['providerAttempts'] as List? ?? []).isNotEmpty) ...[
              Text(
                  'Model đã dùng: ${(job['providerAttempts'] as List).join(' → ')}',
                  style: const TextStyle(color: _accent, fontSize: 11)),
              const SizedBox(height: 8),
            ],
            if ((job['evidenceSources'] as List? ?? []).isNotEmpty) ...[
              Text(
                  'Nguồn đã tra: ${(job['evidenceSources'] as List).map((item) => '${item['name']} (${item['status'] == 'ok' ? 'OK' : 'lỗi'})').join(', ')}',
                  style: const TextStyle(color: _muted, fontSize: 11)),
              const SizedBox(height: 8),
            ],
            if (job['patchReview'] case final Map patchReview)
              Text(
                  'Bản vá: ${patchReview['approved'] == true ? 'đã qua kiểm chứng' : 'chưa qua kiểm chứng'}',
                  style: TextStyle(
                      color: patchReview['approved'] == true
                          ? _accent
                          : const Color(0xffffc889),
                      fontSize: 11)),
            if (job['review'] case final Map review) ...[
              Text(
                  review['skipped'] == true
                      ? 'Kiểm chứng: đã tắt trong cấu hình'
                      : review['approved'] == true
                          ? 'Kiểm chứng: đạt'
                          : 'Kiểm chứng: chưa đạt · cần xem lại trước khi dùng',
                  style: TextStyle(
                      color: review['approved'] == true
                          ? _accent
                          : const Color(0xffffc889),
                      fontWeight: FontWeight.w700,
                      fontSize: 11)),
              for (final check in review['checks'] as List? ?? [])
                Text(
                    'Vòng ${check['round']} · ${check['reviewer']}: ${check['verdict']} — ${check['reason']}',
                    style: const TextStyle(color: _muted, fontSize: 11)),
              const SizedBox(height: 8),
            ],
            if (job['reply'] case final Map reply) ...[
              Text(
                  reply['status'] == 'sent'
                      ? 'Đã tự trả lời thread · ID ${reply['messageId'] ?? ''}'
                      : reply['status'] == 'already_replied'
                          ? 'Thread đã có phản hồi từ bạn · không gửi trùng'
                          : reply['status'] == 'watching'
                              ? 'Đang theo dõi thread · ${reply['reason'] ?? 'chưa có điểm mới chắc chắn để trả lời'}'
                              : reply['status'] == 'review_blocked'
                                  ? 'Chưa tự gửi vì kiểm chứng chưa đạt · ${reply['reason'] ?? ''}'
                                  : reply['status'] == 'failed'
                                      ? 'Tự trả lời lỗi: ${reply['error'] ?? ''}'
                                      : 'Đang gửi trả lời vào thread…',
                  style: TextStyle(
                      color: reply['status'] == 'sent' ||
                              reply['status'] == 'already_replied' ||
                              reply['status'] == 'watching'
                          ? _accent
                          : const Color(0xffffc889),
                      fontSize: 11)),
              const SizedBox(height: 8),
            ],
            if ('${job['draft'] ?? ''}'.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('Bản nháp trả lời',
                  style: TextStyle(
                      color: _accent,
                      fontWeight: FontWeight.bold,
                      fontSize: 12)),
              const SizedBox(height: 5),
              Text('${job['draft']}',
                  style: const TextStyle(
                      color: Colors.white, fontSize: 12, height: 1.45)),
            ],
            if ('${job['draftError'] ?? ''}'.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Chưa soạn được trả lời: ${job['draftError']}',
                  style:
                      const TextStyle(color: Color(0xffffc889), fontSize: 11)),
            ],
            if (job['worktree'] != null) ...[
              const SizedBox(height: 8),
              Text('Worktree: ${job['worktree']}',
                  style: const TextStyle(color: _accent, fontSize: 11)),
            ],
            Wrap(spacing: 8, children: [
              if (output.isNotEmpty)
                TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: output));
                    },
                    icon: const Icon(Icons.copy, size: 15),
                    label: const Text('Sao chép kết quả')),
              if (canUseDraft)
                TextButton.icon(
                    onPressed: () => _useDraft(job),
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: const Text('Đưa vào ô soạn')),
              if (job['status'] == 'running' && !_demo)
                TextButton(
                    onPressed: () => _action(() async {
                          await _api('/api/jobs/${job['id']}/cancel', data: {});
                        }),
                    child: const Text('Dừng agent')),
            ]),
          ],
        ]));
  }
}
