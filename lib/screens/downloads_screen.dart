import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/session_controller.dart';
import '../theme/app_theme.dart';

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key, required this.session});

  final SessionController session;

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  Timer? _pollTimer;

  bool _loading = true;
  bool _syncing = false;
  String? _error;
  DownloadsOverview? _overview;
  List<RssFeed> _feeds = const [];
  final Set<int> _pollingFeedIds = {};

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _load();
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) _load(silent: true);
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait<dynamic>([
        widget.session.api.getDownloadsOverview(),
        widget.session.api.listRssFeeds(),
      ]);
      if (!mounted) return;
      setState(() {
        _overview = results[0] as DownloadsOverview;
        _feeds = results[1] as List<RssFeed>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (!silent) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _syncNow() async {
    setState(() => _syncing = true);
    try {
      final ov = await widget.session.api.syncDownloads();
      if (!mounted) return;
      setState(() {
        _overview = ov;
        _syncing = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已同步 qBittorrent 状态')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _syncing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('同步失败: $e')),
      );
    }
  }

  Future<void> _pollFeed(RssFeed feed) async {
    setState(() => _pollingFeedIds.add(feed.id));
    try {
      final res = await widget.session.api.pollRssFeed(feed.id);
      if (!mounted) return;
      final fetched = res['fetched'] ?? 0;
      final queued = res['queued'] ?? 0;
      final skipped = res['skipped'] ?? 0;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('「${feed.name}」读取 $fetched 条，新增下载 $queued 条，跳过 $skipped 条'),
        ),
      );
      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('拉取失败: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _pollingFeedIds.remove(feed.id));
      }
    }
  }

  Future<void> _toggleTorrentPause(LiveTorrent t) async {
    try {
      if (t.isPaused) {
        await widget.session.api.resumeTorrents([t.hash]);
      } else {
        await widget.session.api.pauseTorrents([t.hash]);
      }
      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('操作失败: $e')),
      );
    }
  }

  Future<void> _triggerScan(int jobId) async {
    try {
      await widget.session.api.scanDownloadJob(jobId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已提交媒体库扫描任务')),
      );
      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('触发扫描失败: $e')),
      );
    }
  }

  Future<void> _showAddDialog() async {
    final urlCtrl = TextEditingController();
    final titleCtrl = TextEditingController();
    final catCtrl = TextEditingController();
    int? selectedLibId = widget.session.libraries.isNotEmpty
        ? widget.session.libraries.first.id
        : null;
    bool submitting = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('推送磁力 / 种子到 qBittorrent'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: urlCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: '磁力链接或 .torrent URL',
                    hintText: 'magnet:?xt=urn:btih:... 或 https://.../download.torrent',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: '名称（可选）',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int?>(
                  initialValue: selectedLibId,
                  decoration: const InputDecoration(labelText: '完成后自动扫库媒体库'),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('仅下载不自动扫库'),
                    ),
                    for (final lib in widget.session.libraries)
                      DropdownMenuItem<int?>(
                        value: lib.id,
                        child: Text(lib.name),
                      ),
                  ],
                  onChanged: (v) => setDlgState(() => selectedLibId = v),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: catCtrl,
                  decoration: const InputDecoration(
                    labelText: 'qBittorrent 分类（可选）',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: submitting
                  ? null
                  : () async {
                      final u = urlCtrl.text.trim();
                      if (u.isEmpty) return;
                      setDlgState(() => submitting = true);
                      try {
                        await widget.session.api.addManualDownload(
                          url: u,
                          title: titleCtrl.text.trim(),
                          libraryId: selectedLibId,
                          category: catCtrl.text.trim(),
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('已推送下载任务')),
                          );
                          await _load(silent: true);
                        }
                      } catch (e) {
                        setDlgState(() => submitting = false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('推送失败: $e')),
                          );
                        }
                      }
                    },
              child: Text(submitting ? '推送中...' : '推送下载'),
            ),
          ],
        ),
      ),
    );
  }

  String _formatSpeed(int bps) {
    if (bps <= 0) return '0 B/s';
    return '${formatBytes(bps)}/s';
  }

  String _formatEta(int sec) {
    if (sec <= 0 || sec >= 8640000) return '∞';
    final h = sec ~/ 3600;
    final m = (sec % 3600) ~/ 60;
    final s = sec % 60;
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }

  String _stateLabel(LiveTorrent t) {
    switch (t.state) {
      case 'downloading':
      case 'forcedDL':
        return '下载中';
      case 'pausedDL':
      case 'stoppedDL':
        return '已暂停';
      case 'uploading':
      case 'stalledUP':
      case 'queuedUP':
      case 'pausedUP':
      case 'stoppedUP':
      case 'forcedUP':
        return '已完成 / 做种中';
      case 'moving':
        return '移动文件中';
      case 'metaDL':
        return '解析元数据';
      default:
        return t.state.isEmpty ? '-' : t.state;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ov = _overview;
    final allTorrents = ov?.torrents ?? const <LiveTorrent>[];
    final downloading = allTorrents.where((t) => !t.isSeeding).toList();
    final seeding = allTorrents.where((t) => t.isSeeding).toList();
    final libMap = {for (final l in widget.session.libraries) l.id: l.name};

    return Scaffold(
      appBar: AppBar(
        title: const Text('PT RSS 与下载监控'),
        actions: [
          IconButton(
            tooltip: '推送磁力/种子',
            onPressed: _showAddDialog,
            icon: const Icon(Icons.add_link_rounded),
          ),
          IconButton(
            tooltip: '同步 qB 状态',
            onPressed: _syncing ? null : _syncNow,
            icon: _syncing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: '下载队列 (${downloading.length})'),
            Tab(text: 'PT 保种 (${seeding.length})'),
            Tab(text: 'PT RSS (${_feeds.length})'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _error!,
                          style: const TextStyle(color: AppColors.danger),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: _load, child: const Text('重试')),
                      ],
                    ),
                  ),
                )
              : TabBarView(
                  controller: _tabs,
                  children: [
                    _buildTorrentListTab(ov, downloading, libMap, seedingTab: false),
                    _buildTorrentListTab(ov, seeding, libMap, seedingTab: true),
                    _buildFeedsTab(libMap),
                  ],
                ),
    );
  }

  Widget _buildTorrentListTab(
    DownloadsOverview? ov,
    List<LiveTorrent> torrents,
    Map<int, String> libMap, {
    required bool seedingTab,
  }) {
    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (ov != null && !ov.qbConfigured)
            Container(
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.accentGold),
              ),
              child: const Text(
                '尚未启用或配置 qBittorrent，请先在服务端 Web 管理后台「RSS 与下载 -> 下载器配置」中填写连接信息。',
                style: TextStyle(color: AppColors.textPrimary),
              ),
            )
          else if (ov != null && ov.qbError.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.danger),
              ),
              child: Text(
                '连接 qBittorrent 异常：${ov.qbError}',
                style: const TextStyle(color: AppColors.danger),
              ),
            ),
          if (torrents.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: Text(
                  seedingTab ? '暂无做种或已完成任务' : '当前没有正在下载的任务',
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ),
            )
          else
            for (final t in torrents)
              Card(
                color: AppColors.surface,
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              t.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: t.isPaused ? '继续' : '暂停',
                            onPressed: () => _toggleTorrentPause(t),
                            icon: Icon(
                              t.isPaused
                                  ? Icons.play_arrow_rounded
                                  : Icons.pause_rounded,
                            ),
                          ),
                          if (t.jobId != null && t.libraryId != null)
                            IconButton(
                              tooltip: '触发媒体库扫库',
                              onPressed: () => _triggerScan(t.jobId!),
                              icon: const Icon(Icons.radar_rounded),
                            ),
                        ],
                      ),
                      if (!seedingTab) ...[
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: t.progress.clamp(0.0, 1.0),
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          Text(
                            seedingTab
                                ? formatBytes(t.size)
                                : '${(t.progress * 100).toStringAsFixed(1)}% · ${formatBytes(t.size)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          Text(
                            seedingTab
                                ? '↑ ${_formatSpeed(t.upSpeed)}'
                                : '↓ ${_formatSpeed(t.dlSpeed)}  ↑ ${_formatSpeed(t.upSpeed)} · ETA ${_formatEta(t.eta)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          Text(
                            _stateLabel(t),
                            style: TextStyle(
                              fontSize: 12,
                              color: t.isCompleted
                                  ? AppColors.primary
                                  : AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (t.jobStatus.isNotEmpty)
                            Text(
                              '入库: ${t.jobStatus}${t.libraryId != null && libMap.containsKey(t.libraryId) ? ' (${libMap[t.libraryId]})' : ''}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildFeedsTab(Map<int, String> libMap) {
    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_feeds.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: Text(
                  '暂无 PT RSS 订阅，请先在服务端 Web 管理后台添加',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
            )
          else
            for (final f in _feeds)
              Card(
                color: AppColors.surface,
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  title: Text(
                    f.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Text(
                        '${f.enabled ? "已启用" : "已停用"} · 每 ${f.pollIntervalMin} 分钟'
                        '${f.libraryId != null ? " · 目标库: ${libMap[f.libraryId] ?? "#${f.libraryId}"}" : ""}'
                        '${f.qbCategory.isNotEmpty ? " · 分类: ${f.qbCategory}" : ""}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      if (f.lastError.isNotEmpty)
                        Text(
                          f.lastError,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.danger,
                          ),
                        ),
                    ],
                  ),
                  trailing: FilledButton.tonal(
                    onPressed: _pollingFeedIds.contains(f.id)
                        ? null
                        : () => _pollFeed(f),
                    child: Text(
                      _pollingFeedIds.contains(f.id) ? '拉取中...' : '立即拉取',
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
