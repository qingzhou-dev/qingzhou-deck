import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../navigation/app_routes.dart';
import '../state/session_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/media_cards.dart';
import '../widgets/poster_image.dart';

class ItemDetailScreen extends StatefulWidget {
  const ItemDetailScreen({
    super.key,
    required this.session,
    required this.itemId,
    this.initialItem,
  });

  final SessionController session;
  final int itemId;
  final MediaItem? initialItem;

  @override
  State<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends State<ItemDetailScreen> {
  bool _loading = true;
  String? _error;
  ItemDetail? _detail;
  bool _hasMutations = false;

  int _selectedSourceIdx = 0;

  // For Series -> Seasons -> Episodes
  int _selectedSeasonIdx = 0;
  ItemDetail? _seasonDetail;
  bool _loadingSeason = false;

  // For BDMV sources
  BdmvManifest? _bdmvManifest;
  bool _loadingBdmv = false;
  String? _bdmvError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final detail = await widget.session.api.getItemDetail(widget.itemId);
      if (!mounted) return;
      final prevSeasonIdx = _selectedSeasonIdx;
      final prevSourceIdx = _selectedSourceIdx;
      setState(() {
        _detail = detail;
        if (!silent) {
          _selectedSourceIdx = 0;
        } else if (detail.playableSources.isNotEmpty) {
          _selectedSourceIdx =
              prevSourceIdx.clamp(0, detail.playableSources.length - 1);
        }
        _loading = false;
      });
      if (detail.item.isSeries && detail.children.isNotEmpty) {
        if (silent && prevSeasonIdx < detail.children.length) {
          _selectedSeasonIdx = prevSeasonIdx;
        } else {
          final regularIdx = detail.children.indexWhere((s) => s.seasonNumber > 0);
          _selectedSeasonIdx = regularIdx >= 0 ? regularIdx : 0;
        }
        await _loadSeason(
          detail.children[_selectedSeasonIdx].id,
          silent: silent && _seasonDetail != null,
        );
      } else if (!silent && detail.playableSources.isNotEmpty) {
        final primary = detail.playableSources[_selectedSourceIdx];
        if (primary.isBdmv) {
          await _loadBdmvManifest(primary);
        }
      }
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

  Future<void> _loadSeason(int seasonId, {bool silent = false}) async {
    if (!silent) {
      setState(() => _loadingSeason = true);
    }
    try {
      final detail = await widget.session.api.getItemDetail(seasonId);
      if (!mounted) return;
      setState(() {
        _seasonDetail = detail;
        _loadingSeason = false;
      });
    } catch (_) {
      if (mounted && !silent) {
        setState(() => _loadingSeason = false);
      }
    }
  }

  Future<void> _loadBdmvManifest(MediaSource source) async {
    setState(() {
      _loadingBdmv = true;
      _bdmvError = null;
      _bdmvManifest = null;
    });
    try {
      final token = await widget.session.api.issuePlaybackToken(source.id);
      final manifest =
          await widget.session.api.getBdmvManifest(source.id, token.token);
      if (!mounted) return;
      setState(() {
        _bdmvManifest = manifest;
        _loadingBdmv = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _bdmvError = e.toString();
        _loadingBdmv = false;
      });
    }
  }

  Future<void> _toggleWatched() async {
    final d = _detail;
    if (d == null) return;
    final next = !(d.userData?.isWatched ?? false);
    try {
      await widget.session.api.setWatched(d.item.id, next);
      _hasMutations = true;
      await _load(silent: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('操作失败: $e')),
        );
      }
    }
  }

  Future<void> _toggleFavorite() async {
    final d = _detail;
    if (d == null) return;
    final next = !(d.userData?.isFavorite ?? false);
    try {
      await widget.session.api.setFavorite(d.item.id, next);
      _hasMutations = true;
      setState(() {
        _detail = d.copyWith(
          userData: (d.userData ?? const UserMediaData()).copyWith(
            isFavorite: next,
          ),
        );
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('收藏操作失败: $e')),
        );
      }
    }
  }

  Future<void> _playCurrentSource({BdmvFile? bdmvFile}) async {
    final d = _detail;
    if (d == null) return;
    final sources = d.playableSources;
    if (sources.isEmpty) {
      if (d.item.isSeries && _seasonDetail != null && _seasonDetail!.children.isNotEmpty) {
        final eps = _seasonDetail!.children;
        final changed = await AppRoutes.playItemById(
          context,
          widget.session,
          eps.first.id,
        );
        if (changed == true && mounted) {
          _hasMutations = true;
          _load(silent: true);
        }
      }
      return;
    }
    final chosen = sources[_selectedSourceIdx.clamp(0, sources.length - 1)];
    final resume = d.userData?.isWatched == true
        ? 0
        : (d.userData?.positionSec ?? 0);
    final changed = await AppRoutes.playItemDetail(
      context,
      widget.session,
      d,
      source: chosen,
      bdmvFile: bdmvFile,
      resumePositionSec: resume,
    );
    if (changed == true && mounted) {
      _hasMutations = true;
      _load(silent: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _detail?.item.title ?? widget.initialItem?.title ?? '详情';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        Navigator.of(context).pop(_hasMutations);
      },
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          backgroundColor: AppColors.bg.withValues(alpha: 0.45),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? ErrorStateView(message: _error!, onRetry: _load)
                : _detail == null
                    ? const EmptyStateView(
                        icon: Icons.movie_outlined,
                        title: '未找到条目信息',
                      )
                    : _buildContent(_detail!),
      ),
    );
  }

  Widget _buildContent(ItemDetail detail) {
    final item = detail.item;
    final ud = detail.userData;
    final sources = detail.playableSources;
    final selectedSource = sources.isNotEmpty
        ? sources[_selectedSourceIdx.clamp(0, sources.length - 1)]
        : null;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 48),
        children: [
          _buildHeroHeader(detail, selectedSource),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (item.overview.isNotEmpty) ...[
                  const Text(
                    '剧情简介',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    item.overview,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                      height: 1.6,
                    ),
                  ),
                  const SizedBox(height: 22),
                ],
                if (detail.collection != null) ...[
                  _buildCollectionCard(detail.collection!),
                  const SizedBox(height: 22),
                ],
                if (sources.isNotEmpty) ...[
                  _buildSourcesSection(sources, selectedSource!),
                  const SizedBox(height: 22),
                ],
                if (selectedSource != null && selectedSource.isBdmv) ...[
                  _buildBdmvSection(selectedSource),
                  const SizedBox(height: 22),
                ],
                if (item.isSeries && detail.children.isNotEmpty) ...[
                  _buildSeriesSeasonsSection(detail),
                  const SizedBox(height: 22),
                ],
                if (item.isSeason && detail.children.isNotEmpty) ...[
                  _buildEpisodesList(detail.children),
                  const SizedBox(height: 22),
                ],
                if (detail.credits.isNotEmpty) ...[
                  _buildCreditsSection(detail.credits),
                  const SizedBox(height: 22),
                ],
                if (ud != null && ud.watchCount > 0)
                  Text(
                    '已观看 ${ud.watchCount} 次',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroHeader(ItemDetail detail, MediaSource? selectedSource) {
    final item = detail.item;
    final ud = detail.userData;
    final isWide = MediaQuery.sizeOf(context).width >= 720;
    final backdrop = item.backdropPath.isNotEmpty
        ? item.backdropPath
        : item.posterPath;

    final canPlayDirectly = selectedSource != null ||
        (item.isSeries &&
            _seasonDetail != null &&
            _seasonDetail!.children.isNotEmpty);

    final playLabel = (ud != null && ud.positionSec > 0 && !ud.isWatched)
        ? '继续观看 ${formatDurationSec(ud.positionSec)}'
        : (item.isSeries ? '播放剧集' : '立即播放');

    return SizedBox(
      height: isWide ? 430 : 480,
      child: Stack(
        fit: StackFit.expand,
        children: [
          DockImage(
            api: widget.session.api,
            imagePath: backdrop,
            size: 'orig',
            placeholderTitle: item.title,
          ),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppColors.bg.withValues(alpha: 0.35),
                  AppColors.bg.withValues(alpha: 0.78),
                  AppColors.bg,
                ],
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 48, 20, 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (isWide) ...[
                    Container(
                      width: 190,
                      height: 285,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.borderStrong),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.55),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: DockImage(
                        api: widget.session.api,
                        imagePath: item.posterPath,
                        size: 'medium',
                        borderRadius: BorderRadius.circular(13),
                        placeholderTitle: item.title,
                      ),
                    ),
                    const SizedBox(width: 24),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (item.isEpisode)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              item.episodeCode,
                              style: const TextStyle(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            height: 1.15,
                          ),
                        ),
                        if (item.originalTitle.isNotEmpty &&
                            item.originalTitle != item.title) ...[
                          const SizedBox(height: 4),
                          Text(
                            item.originalTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 15,
                            ),
                          ),
                        ],
                        if (item.tagline.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            item.tagline,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.accentGold,
                              fontSize: 13,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (item.year > 0) _MetaTag('${item.year}'),
                            if (item.runtimeSec > 0)
                              _MetaTag(formatRuntimeMinutes(item.runtimeSec)),
                            if (item.rating > 0)
                              _MetaTag(
                                '★ ${item.rating.toStringAsFixed(1)}',
                                color: AppColors.accentGold,
                              ),
                            if (selectedSource != null &&
                                selectedSource.resolutionLabel.isNotEmpty)
                              _MetaTag(
                                selectedSource.resolutionLabel,
                                color: AppColors.primary,
                              ),
                            if (selectedSource != null &&
                                selectedSource.hdrType.isNotEmpty)
                              _MetaTag(
                                selectedSource.hdrType,
                                color: AppColors.accentGold,
                              ),
                            if (ud?.isWatched == true)
                              _MetaTag(
                                '已看',
                                color: AppColors.success,
                              )
                            else if (ud != null &&
                                ud.totalEpisodes > 0 &&
                                ud.watchedEpisodes > 0)
                              _MetaTag(
                                '已看 ${ud.watchedEpisodes}/${ud.totalEpisodes} 集',
                                color: AppColors.primary,
                              )
                            else if (ud != null &&
                                ud.positionSec > 0 &&
                                ud.durationSec > 0)
                              _MetaTag(
                                '已看 ${((ud.positionSec / ud.durationSec) * 100).round().clamp(1, 99)}%',
                                color: AppColors.primary,
                              ),
                            for (final g in detail.genres) _MetaTag(g.name),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            if (canPlayDirectly)
                              FilledButton.icon(
                                onPressed: () => _playCurrentSource(),
                                icon: const Icon(Icons.play_arrow_rounded),
                                label: Text(playLabel),
                              ),
                            OutlinedButton.icon(
                              onPressed: _toggleWatched,
                              icon: Icon(
                                ud?.isWatched == true
                                    ? Icons.check_circle_rounded
                                    : Icons.check_circle_outline_rounded,
                                color: ud?.isWatched == true
                                    ? AppColors.success
                                    : AppColors.textPrimary,
                                size: 18,
                              ),
                              label: Text(
                                ud?.isWatched == true ? '已观看' : '标为已看',
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: _toggleFavorite,
                              icon: Icon(
                                ud?.isFavorite == true
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                color: ud?.isFavorite == true
                                    ? AppColors.danger
                                    : AppColors.textPrimary,
                                size: 18,
                              ),
                              label: Text(
                                ud?.isFavorite == true ? '已收藏' : '收藏',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCollectionCard(CollectionModel col) {
    return InkWell(
      onTap: () => AppRoutes.openCollectionDetail(
        context,
        widget.session,
        col.id,
        initialCollection: col,
      ),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 52,
              height: 76,
              child: DockImage(
                api: widget.session.api,
                imagePath: col.posterPath.isNotEmpty
                    ? col.posterPath
                    : col.backdropPath,
                size: 'thumb',
                borderRadius: BorderRadius.circular(8),
                placeholderIcon: Icons.collections_bookmark_outlined,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '所属系列合集',
                    style: TextStyle(
                      color: AppColors.primary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    col.name,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (col.overview.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      col.overview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSourcesSection(
    List<MediaSource> sources,
    MediaSource selected,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '片源与媒体流信息',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                '共 ${sources.length} 个版本',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          if (sources.length > 1) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (int i = 0; i < sources.length; i++)
                  ChoiceChip(
                    label: Text(sources[i].displayTitle),
                    selected: i == _selectedSourceIdx,
                    onSelected: (_) {
                      setState(() => _selectedSourceIdx = i);
                      if (sources[i].isBdmv) {
                        _loadBdmvManifest(sources[i]);
                      } else {
                        setState(() => _bdmvManifest = null);
                      }
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Text(
            selected.relPath,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontFamily: 'monospace',
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (selected.container.isNotEmpty)
                _MetaTag(selected.container.toUpperCase()),
              if (selected.width > 0 && selected.height > 0)
                _MetaTag('${selected.width}×${selected.height}'),
              if (selected.videoCodec.isNotEmpty)
                _MetaTag(selected.videoCodec.toUpperCase()),
              if (selected.hdrType.isNotEmpty)
                _MetaTag(selected.hdrType, color: AppColors.accentGold),
              if (selected.fileSize > 0) _MetaTag(formatBytes(selected.fileSize)),
              if (selected.durationSec > 0)
                _MetaTag(formatDurationSec(selected.durationSec)),
            ],
          ),
          if (selected.audioStreams.isNotEmpty ||
              selected.subtitleStreams.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 10),
            if (selected.audioStreams.isNotEmpty)
              _StreamRow(
                icon: Icons.audiotrack_rounded,
                label: '音轨',
                streams: selected.audioStreams,
              ),
            if (selected.subtitleStreams.isNotEmpty) ...[
              const SizedBox(height: 8),
              _StreamRow(
                icon: Icons.subtitles_outlined,
                label: '字幕',
                streams: selected.subtitleStreams,
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildBdmvSection(MediaSource source) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.album_rounded, color: AppColors.primary, size: 20),
              const SizedBox(width: 8),
              const Text(
                '蓝光原盘 BDMV 流清单',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (_loadingBdmv)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (_bdmvError != null)
            Text(
              '无法加载 BDMV 清单: $_bdmvError',
              style: const TextStyle(color: AppColors.danger, fontSize: 13),
            )
          else if (_bdmvManifest != null) ...[
            if (_bdmvManifest!.videoStreams.isEmpty)
              const Text(
                '未发现可播放的 .m2ts 视频流文件',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              )
            else
              ..._bdmvManifest!.videoStreams.take(8).map(
                (f) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.movie_filter_outlined,
                    color: AppColors.primary,
                  ),
                  title: Text(
                    f.relPath,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                    ),
                  ),
                  subtitle: Text(
                    formatBytes(f.size),
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  trailing: FilledButton.tonalIcon(
                    onPressed: () => _playCurrentSource(bdmvFile: f),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text('播放'),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildSeriesSeasonsSection(ItemDetail seriesDetail) {
    final seasons = seriesDetail.children;
    final episodes = _seasonDetail?.children ?? const <MediaItem>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '季与分集',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (int i = 0; i < seasons.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(
                    () {
                      final s = seasons[i];
                      final base = s.title.isNotEmpty
                          ? s.title
                          : (s.seasonNumber == 0
                              ? '特典'
                              : '第 ${s.seasonNumber} 季');
                      final sud = s.userData;
                      if (sud != null && sud.totalEpisodes > 0) {
                        if (sud.isWatched) return '$base · 已看';
                        if (sud.watchedEpisodes > 0) {
                          return '$base (${sud.watchedEpisodes}/${sud.totalEpisodes})';
                        }
                      } else if (sud?.isWatched == true) {
                        return '$base · 已看';
                      }
                      return base;
                    }(),
                  ),
                  selected: i == _selectedSeasonIdx,
                  onSelected: (_) {
                    setState(() => _selectedSeasonIdx = i);
                    _loadSeason(seasons[i].id);
                  },
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_loadingSeason)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else
          _buildEpisodesList(episodes),
      ],
    );
  }

  Widget _buildEpisodesList(List<MediaItem> episodes) {
    if (episodes.isEmpty) {
      return const Text(
        '该季暂无可播放剧集',
        style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
      );
    }

    return Column(
      children: [
        for (final ep in episodes)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: InkWell(
              onTap: () async {
                final changed = await AppRoutes.openItemDetail(
                  context,
                  widget.session,
                  ep.id,
                  initialItem: ep,
                );
                if (changed == true && mounted) {
                  _hasMutations = true;
                  _load(silent: true);
                }
              },
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    SizedBox(
                      width: 128,
                      height: 72,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          DockImage(
                            api: widget.session.api,
                            imagePath: ep.backdropPath.isNotEmpty
                                ? ep.backdropPath
                                : ep.posterPath,
                            size: 'thumb',
                            borderRadius: BorderRadius.circular(8),
                            placeholderIcon: Icons.tv_rounded,
                          ),
                          Center(
                            child: InkWell(
                              onTap: () async {
                                final detail = await widget.session.api
                                    .getItemDetail(ep.id);
                                if (!mounted) return;
                                final changed = await AppRoutes.playItemDetail(
                                  context,
                                  widget.session,
                                  detail,
                                  resumePositionSec:
                                      detail.userData?.isWatched == true
                                          ? 0
                                          : (detail.userData?.positionSec ?? 0),
                                  siblingEpisodes: episodes,
                                );
                                if (changed == true && mounted) {
                                  _hasMutations = true;
                                  _load(silent: true);
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.65),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 22,
                                ),
                              ),
                            ),
                          ),
                          if (ep.userData?.isWatched == true)
                            Positioned(
                              top: 6,
                              right: 6,
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: const BoxDecoration(
                                  color: AppColors.success,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.check_rounded,
                                  size: 12,
                                  color: Color(0xFF052016),
                                ),
                              ),
                            ),
                          if (ep.userData?.hasPartialProgress == true)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              child: ClipRRect(
                                borderRadius: const BorderRadius.vertical(
                                  bottom: Radius.circular(8),
                                ),
                                child: LinearProgressIndicator(
                                  value: ep.userData!.progressRatio,
                                  minHeight: 3.5,
                                  backgroundColor: Colors.black54,
                                  valueColor:
                                      const AlwaysStoppedAnimation<Color>(
                                    AppColors.primary,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                ep.episodeCode,
                                style: const TextStyle(
                                  color: AppColors.primary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (ep.runtimeSec > 0) ...[
                                const SizedBox(width: 8),
                                Text(
                                  formatRuntimeMinutes(ep.runtimeSec),
                                  style: const TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                              if (ep.userData?.isWatched == true) ...[
                                const SizedBox(width: 8),
                                const Text(
                                  '已看',
                                  style: TextStyle(
                                    color: AppColors.success,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ] else if ((ep.userData?.positionSec ?? 0) > 0) ...[
                                const SizedBox(width: 8),
                                Text(
                                  '已播 ${formatDurationSec(ep.userData!.positionSec)}',
                                  style: const TextStyle(
                                    color: AppColors.primaryHover,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            ep.title.isNotEmpty
                                ? ep.title
                                : '第 ${ep.episodeNumber} 集',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          if (ep.overview.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              ep.overview,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.textMuted,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCreditsSection(List<MediaCredit> credits) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '演职员表',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 182,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: credits.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final c = credits[index];
              final person = c.person;
              return InkWell(
                onTap: person == null
                    ? null
                    : () => AppRoutes.openPersonDetail(
                          context,
                          widget.session,
                          person.id,
                          initialPerson: person,
                        ),
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 108,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 108,
                        height: 132,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: DockImage(
                            api: widget.session.api,
                            imagePath: person?.profilePath ?? '',
                            size: 'thumb',
                            borderRadius: BorderRadius.circular(11),
                            placeholderIcon: Icons.person_outline_rounded,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        person?.name ?? '未知',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        c.roleDisplay,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MetaTag extends StatelessWidget {
  const _MetaTag(this.label, {this.color});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: c.withValues(alpha: 0.32)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color ?? AppColors.textPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _StreamRow extends StatelessWidget {
  const _StreamRow({
    required this.icon,
    required this.label,
    required this.streams,
  });

  final IconData icon;
  final String label;
  final List<MediaStream> streams;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: AppColors.textSecondary),
        const SizedBox(width: 6),
        SizedBox(
          width: 42,
          child: Text(
            label,
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
        ),
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final st in streams)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(
                    st.displayLabel,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 11,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
