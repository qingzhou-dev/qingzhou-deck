import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../navigation/app_routes.dart';
import '../state/session_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/media_cards.dart';
import '../widgets/poster_image.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.session,
    required this.onOpenLibrary,
    this.onOpenFavorites,
  });

  final SessionController session;
  final void Function(int? libraryId) onOpenLibrary;
  final VoidCallback? onOpenFavorites;

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> {
  bool _loading = true;
  String? _error;

  List<HomeItem> _continueWatching = const [];
  List<HomeItem> _nextUp = const [];
  List<MediaItem> _recent = const [];
  List<MediaItem> _favorites = const [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      _loading = _continueWatching.isEmpty &&
          _nextUp.isEmpty &&
          _recent.isEmpty &&
          _favorites.isEmpty;
      _error = null;
    });

    try {
      final api = widget.session.api;
      final results = await Future.wait([
        api.getContinueWatching(limit: 20),
        api.getNextUp(limit: 20),
        api.getRecentItems(limit: 24),
        api.listItems(favoriteOnly: true, limit: 20),
      ]);
      if (!mounted) return;
      final favPage = results[3] as PaginatedItems<MediaItem>;
      setState(() {
        _continueWatching = results[0] as List<HomeItem>;
        _nextUp = results[1] as List<HomeItem>;
        _recent = results[2] as List<MediaItem>;
        _favorites = favPage.items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _openItem(int id, {MediaItem? initialItem}) async {
    final changed = await AppRoutes.openItemDetail(
      context,
      widget.session,
      id,
      initialItem: initialItem,
    );
    if (changed == true && mounted) {
      load();
    }
  }

  Future<void> _playHomeItem(HomeItem hi) async {
    final changed = await AppRoutes.playItemById(
      context,
      widget.session,
      hi.item.id,
      resumePositionSec: hi.userData.positionSec,
    );
    if (changed == true && mounted) {
      load();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null &&
        _continueWatching.isEmpty &&
        _nextUp.isEmpty &&
        _recent.isEmpty &&
        _favorites.isEmpty) {
      return ErrorStateView(message: _error!, onRetry: load);
    }

    final heroHome = _continueWatching.isNotEmpty
        ? _continueWatching.first
        : (_nextUp.isNotEmpty ? _nextUp.first : null);
    final heroMedia = heroHome?.item ?? (_recent.isNotEmpty ? _recent.first : null);
    final libraries = widget.session.libraries;

    final hasNothing = _continueWatching.isEmpty &&
        _nextUp.isEmpty &&
        _recent.isEmpty &&
        _favorites.isEmpty &&
        libraries.isEmpty;

    return RefreshIndicator(
      onRefresh: load,
      child: hasNothing
          ? ListView(
              children: const [
                SizedBox(height: 120),
                EmptyStateView(
                  icon: Icons.video_library_outlined,
                  title: '暂无可观看的媒体内容',
                  subtitle: '请在 qingzhou-dock 管理后台挂载并扫描媒体库后下拉刷新',
                ),
              ],
            )
          : ListView(
              key: const PageStorageKey<String>('home_scroll_view'),
              padding: const EdgeInsets.only(bottom: 40),
              children: [
                if (heroMedia != null)
                  _HeroBanner(
                    session: widget.session,
                    heroMedia: heroMedia,
                    heroHome: heroHome,
                    onPlay: () {
                      if (heroHome != null) {
                        _playHomeItem(heroHome);
                      } else if (heroMedia.isMovie) {
                        AppRoutes.playItemById(
                          context,
                          widget.session,
                          heroMedia.id,
                        ).then((changed) {
                          if (changed == true && mounted) load();
                        });
                      } else {
                        _openItem(heroMedia.id, initialItem: heroMedia);
                      }
                    },
                    onDetails: () => _openItem(
                      heroHome?.series?.id ?? heroMedia.id,
                      initialItem: heroHome?.series ?? heroMedia,
                    ),
                  ),
                if (libraries.isNotEmpty) ...[
                  _SectionHeader(
                    title: '我的媒体库',
                    actionLabel: '浏览全部',
                    onAction: () => widget.onOpenLibrary(null),
                  ),
                  SizedBox(
                    height: 92,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: libraries.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, index) {
                        final lib = libraries[index];
                        return _LibraryChipCard(
                          library: lib,
                          onTap: () => widget.onOpenLibrary(lib.id),
                        );
                      },
                    ),
                  ),
                ],
                if (_continueWatching.isNotEmpty) ...[
                  const _SectionHeader(title: '继续观看'),
                  SizedBox(
                    height: 224,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: _continueWatching.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 16),
                      itemBuilder: (context, index) {
                        final hi = _continueWatching[index];
                        return HomeBackdropCard(
                          api: widget.session.api,
                          homeItem: hi,
                          onTap: () => _openItem(
                            hi.item.id,
                            initialItem: hi.item,
                          ),
                          onPlayTap: () => _playHomeItem(hi),
                        );
                      },
                    ),
                  ),
                ],
                if (_nextUp.isNotEmpty) ...[
                  const _SectionHeader(title: '下一集'),
                  SizedBox(
                    height: 224,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: _nextUp.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 16),
                      itemBuilder: (context, index) {
                        final hi = _nextUp[index];
                        return HomeBackdropCard(
                          api: widget.session.api,
                          homeItem: hi,
                          onTap: () => _openItem(
                            hi.series?.id ?? hi.item.id,
                            initialItem: hi.series ?? hi.item,
                          ),
                          onPlayTap: () => _playHomeItem(hi),
                        );
                      },
                    ),
                  ),
                ],
                if (_favorites.isNotEmpty) ...[
                  _SectionHeader(
                    title: '我的收藏',
                    actionLabel: '查看全部',
                    onAction: widget.onOpenFavorites,
                  ),
                  SizedBox(
                    height: 286,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: _favorites.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (context, index) {
                        final item = _favorites[index];
                        return MediaPosterCard(
                          api: widget.session.api,
                          item: item,
                          width: 152,
                          onTap: () => _openItem(item.id, initialItem: item),
                        );
                      },
                    ),
                  ),
                ],
                if (_recent.isNotEmpty) ...[
                  _SectionHeader(
                    title: '最近入库',
                    actionLabel: '查看更多',
                    onAction: () => widget.onOpenLibrary(null),
                  ),
                  SizedBox(
                    height: 286,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: _recent.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (context, index) {
                        final item = _recent[index];
                        return MediaPosterCard(
                          api: widget.session.api,
                          item: item,
                          width: 152,
                          onTap: () => _openItem(item.id, initialItem: item),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

class _HeroBanner extends StatelessWidget {
  const _HeroBanner({
    required this.session,
    required this.heroMedia,
    this.heroHome,
    required this.onPlay,
    required this.onDetails,
  });

  final SessionController session;
  final MediaItem heroMedia;
  final HomeItem? heroHome;
  final VoidCallback onPlay;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final title = heroHome?.displayTitle ?? heroMedia.title;
    final subtitle = heroHome?.displaySubtitle ?? '';
    final backdrop = heroHome?.preferredBackdropPath ??
        (heroMedia.backdropPath.isNotEmpty
            ? heroMedia.backdropPath
            : heroMedia.posterPath);
    final overview = heroHome?.series?.overview.isNotEmpty == true
        ? heroHome!.series!.overview
        : heroMedia.overview;
    final heroUD = heroHome?.userData ?? heroMedia.userData;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).width > 700 ? 340 : 280,
          child: Stack(
            fit: StackFit.expand,
            children: [
              DockImage(
                api: session.api,
                imagePath: backdrop,
                size: 'orig',
                placeholderTitle: title,
              ),
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      AppColors.bg.withValues(alpha: 0.94),
                      AppColors.bg.withValues(alpha: 0.68),
                      AppColors.bg.withValues(alpha: 0.2),
                    ],
                  ),
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      AppColors.bg.withValues(alpha: 0.9),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.22),
                            ),
                          ),
                          child: Text(
                            heroHome != null ? '正在追看' : '最近精选',
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (heroMedia.year > 0) ...[
                          const SizedBox(width: 10),
                          Text(
                            '${heroMedia.year}',
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                        if (heroMedia.rating > 0) ...[
                          const SizedBox(width: 10),
                          const Icon(
                            Icons.star_rounded,
                            color: AppColors.accentGold,
                            size: 16,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            heroMedia.rating.toStringAsFixed(1),
                            style: const TextStyle(
                              color: AppColors.accentGold,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ],
                        if (heroUD?.isWatched == true) ...[
                          const SizedBox(width: 10),
                          const Icon(
                            Icons.check_circle_rounded,
                            color: AppColors.success,
                            size: 15,
                          ),
                          const SizedBox(width: 4),
                          const Text(
                            '已看',
                            style: TextStyle(
                              color: AppColors.success,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ] else if (heroUD != null &&
                            heroUD.totalEpisodes > 0 &&
                            heroUD.watchedEpisodes > 0) ...[
                          const SizedBox(width: 10),
                          Text(
                            '已看 ${heroUD.watchedEpisodes}/${heroUD.totalEpisodes} 集',
                            style: const TextStyle(
                              color: AppColors.primaryHover,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        height: 1.15,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.primaryHover,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (overview.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 620),
                        child: Text(
                          overview,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: onPlay,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.textPrimary,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 22,
                              vertical: 14,
                            ),
                          ),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: Text(
                            (heroUD != null &&
                                    heroUD.positionSec > 0 &&
                                    !heroUD.isWatched)
                                ? '继续观看 (${formatDurationSec(heroUD.positionSec)})'
                                : (heroMedia.isSeries ? '进入详情' : '立即播放'),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: onDetails,
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white.withValues(alpha: 0.1),
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.22),
                            ),
                          ),
                          icon: const Icon(Icons.info_outline_rounded, size: 18),
                          label: const Text('查看详情'),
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
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
      child: Row(
        children: [
          Text(
            title,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
          const Spacer(),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(actionLabel!),
                  const SizedBox(width: 2),
                  const Icon(Icons.chevron_right_rounded, size: 18),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _LibraryChipCard extends StatelessWidget {
  const _LibraryChipCard({
    required this.library,
    required this.onTap,
  });

  final Library library;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    IconData icon;
    switch (library.mediaType) {
      case 'tv':
        icon = Icons.tv_rounded;
        break;
      case 'anime':
        icon = Icons.auto_awesome_rounded;
        break;
      default:
        icon = Icons.local_movies_rounded;
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 184,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppColors.surfaceElevated,
              AppColors.surface,
            ],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: Icon(icon, color: AppColors.textPrimary, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    library.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    library.mediaTypeLabel,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
