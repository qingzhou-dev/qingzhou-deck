import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../navigation/app_routes.dart';
import '../services/api_client.dart';
import '../state/session_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/media_cards.dart';
import '../widgets/poster_image.dart';

enum _WallFilterKind { all, continueWatching, favorites, library }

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
  bool _loadingLibrary = false;
  String? _error;

  List<HomeItem> _continueWatching = const [];
  List<HomeItem> _nextUp = const [];
  List<MediaItem> _recent = const [];
  List<MediaItem> _unwatched = const [];
  List<MediaItem> _favorites = const [];
  final Map<int, List<MediaItem>> _libraryCache = {};

  _WallFilterKind _filter = _WallFilterKind.all;
  int? _selectedLibraryId;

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
          _unwatched.isEmpty &&
          _favorites.isEmpty;
      _error = null;
    });

    try {
      final api = widget.session.api;
      final results = await Future.wait([
        api.getContinueWatching(limit: 24),
        api.getNextUp(limit: 24),
        api.getRecentItems(limit: 60),
        api.listItems(
          type: 'movie,series',
          watchStatus: 'unwatched',
          sort: 'added',
          limit: 60,
        ),
        api.listItems(favoriteOnly: true, limit: 60),
      ]);
      if (!mounted) return;
      final unwatchedPage = results[3] as PaginatedItems<MediaItem>;
      final favPage = results[4] as PaginatedItems<MediaItem>;
      setState(() {
        _continueWatching = results[0] as List<HomeItem>;
        _nextUp = results[1] as List<HomeItem>;
        _recent = results[2] as List<MediaItem>;
        _unwatched = unwatchedPage.items;
        _favorites = favPage.items;
        _libraryCache.clear();
        _loading = false;
      });
      if (_filter == _WallFilterKind.library && _selectedLibraryId != null) {
        await _loadLibraryWall(_selectedLibraryId!);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _loadLibraryWall(int libraryId) async {
    if (_libraryCache.containsKey(libraryId)) return;
    setState(() => _loadingLibrary = true);
    try {
      final page = await widget.session.api.listItems(
        libraryId: libraryId,
        type: 'movie,series',
        watchStatus: 'unwatched',
        sort: 'added',
        limit: 60,
      );
      if (!mounted) return;
      setState(() {
        _libraryCache[libraryId] = page.items;
        _loadingLibrary = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingLibrary = false);
    }
  }

  void _selectFilter(_WallFilterKind kind, {int? libraryId}) {
    if (_filter == kind && _selectedLibraryId == libraryId) return;
    setState(() {
      _filter = kind;
      _selectedLibraryId = libraryId;
    });
    if (kind == _WallFilterKind.library && libraryId != null) {
      _loadLibraryWall(libraryId);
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

  static bool _isFullyWatched(MediaItem item) {
    final ud = item.userData;
    if (ud == null) return false;
    if (ud.isWatched) return true;
    if (ud.totalEpisodes > 0 && ud.watchedEpisodes >= ud.totalEpisodes) {
      return true;
    }
    return false;
  }

  static bool _hasProgress(MediaItem item) {
    final ud = item.userData;
    if (ud == null) return false;
    return ud.positionSec > 0 || ud.watchedEpisodes > 0;
  }

  static bool _isUnwatched(MediaItem item) {
    return !_isFullyWatched(item) && !_hasProgress(item);
  }

  /// Build deduplicated poster wall tiles for the "全部" view:
  /// show only unwatched items (in-progress items live in the "继续观看" tab).
  List<_WallTileData> _buildAllWallTiles() {
    final tiles = <_WallTileData>[];
    final seen = <int>{};

    for (final item in _unwatched) {
      if (!_isUnwatched(item)) continue;
      if (!seen.add(item.id)) continue;
      tiles.add(_WallTileData(item: item));
    }
    for (final item in _recent) {
      if (!_isUnwatched(item)) continue;
      if (!seen.add(item.id)) continue;
      tiles.add(_WallTileData(item: item));
    }
    return tiles;
  }

  List<_WallTileData> _buildFavoriteTiles() {
    return _favorites
        .where((item) => !_isFullyWatched(item))
        .map((item) => _WallTileData(item: item))
        .toList();
  }

  List<_WallTileData> _buildLibraryTiles(int libId) {
    final items = _libraryCache[libId] ?? const [];
    return items
        .where(_isUnwatched)
        .map((item) => _WallTileData(item: item))
        .toList();
  }

  String _ambientBackdropPath() {
    if (_filter == _WallFilterKind.continueWatching) {
      for (final hi in _continueWatching) {
        final target = hi.series ?? hi.item;
        if (!hi.userData.isWatched && !_isFullyWatched(target)) {
          return hi.preferredBackdropPath;
        }
      }
    }
    for (final m in _unwatched) {
      if (!_isUnwatched(m)) continue;
      return m.backdropPath.isNotEmpty ? m.backdropPath : m.posterPath;
    }
    for (final m in _recent) {
      if (!_isUnwatched(m)) continue;
      return m.backdropPath.isNotEmpty ? m.backdropPath : m.posterPath;
    }
    return '';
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
        _unwatched.isEmpty &&
        _favorites.isEmpty) {
      return ErrorStateView(message: _error!, onRetry: load);
    }

    final libraries = widget.session.libraries;
    final hasNothing = _continueWatching.isEmpty &&
        _nextUp.isEmpty &&
        _recent.isEmpty &&
        _unwatched.isEmpty &&
        _favorites.isEmpty &&
        libraries.isEmpty;

    final viewportWidth = MediaQuery.sizeOf(context).width;
    final isCompact = viewportWidth < 640;
    final horizontalPad = isCompact ? 12.0 : 20.0;
    final ambientPath = _ambientBackdropPath();

    final unwatchedFavoriteCount =
        _favorites.where((item) => !_isFullyWatched(item)).length;

    final continueList = [
      ..._continueWatching.where((hi) => !hi.userData.isWatched),
      ..._nextUp.where(
        (n) =>
            !n.userData.isWatched &&
            !_continueWatching.any(
              (c) => (c.series?.id ?? c.item.id) == (n.series?.id ?? n.item.id),
            ),
      ),
    ];

    final tiles = switch (_filter) {
      _WallFilterKind.all => _buildAllWallTiles(),
      _WallFilterKind.favorites => _buildFavoriteTiles(),
      _WallFilterKind.library => _selectedLibraryId != null
          ? _buildLibraryTiles(_selectedLibraryId!)
          : const <_WallTileData>[],
      _WallFilterKind.continueWatching => const <_WallTileData>[],
    };

    return ClipRect(
      child: Stack(
      fit: StackFit.expand,
      children: [
        // Subtle atmospheric backdrop tint behind the top of the poster wall
        if (ambientPath.isNotEmpty)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 260,
            child: IgnorePointer(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Opacity(
                    opacity: 0.24,
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                      child: DockImage(
                        api: widget.session.api,
                        imagePath: ambientPath,
                        size: 'medium',
                        placeholderTitle: '',
                      ),
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x55000000),
                          Color(0xCC000000),
                          AppColors.bg,
                        ],
                        stops: [0.0, 0.55, 1.0],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

        RefreshIndicator(
          onRefresh: load,
          child: hasNothing
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(height: 120),
                    EmptyStateView(
                      icon: Icons.video_library_outlined,
                      title: '暂无可观看的媒体内容',
                      subtitle: '请在 qingzhou-dock 管理后台挂载并扫描媒体库后下拉刷新',
                    ),
                  ],
                )
              : CustomScrollView(
                  key: const PageStorageKey<String>('home_scroll_view'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    // Ultra-clean floating filter pill bar directly above the poster wall
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 50,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: EdgeInsets.fromLTRB(
                            horizontalPad,
                            6,
                            horizontalPad,
                            10,
                          ),
                          children: [
                            _FilterPill(
                              label: '全部',
                              selected: _filter == _WallFilterKind.all,
                              onTap: () => _selectFilter(_WallFilterKind.all),
                            ),
                            if (continueList.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              _FilterPill(
                                label: '继续观看',
                                count: continueList.length,
                                selected:
                                    _filter == _WallFilterKind.continueWatching,
                                onTap: () => _selectFilter(
                                  _WallFilterKind.continueWatching,
                                ),
                              ),
                            ],
                            if (unwatchedFavoriteCount > 0) ...[
                              const SizedBox(width: 8),
                              _FilterPill(
                                label: '收藏',
                                count: unwatchedFavoriteCount,
                                selected: _filter == _WallFilterKind.favorites,
                                onTap: () =>
                                    _selectFilter(_WallFilterKind.favorites),
                              ),
                            ],
                            for (final lib in libraries) ...[
                              const SizedBox(width: 8),
                              _FilterPill(
                                label: lib.name,
                                selected: _filter == _WallFilterKind.library &&
                                    _selectedLibraryId == lib.id,
                                onTap: () => _selectFilter(
                                  _WallFilterKind.library,
                                  libraryId: lib.id,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),

                    if (_filter == _WallFilterKind.continueWatching)
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPad,
                          4,
                          horizontalPad,
                          36,
                        ),
                        sliver: SliverLayoutBuilder(
                          builder: (context, constraints) {
                            final w = constraints.crossAxisExtent;
                            final cols = w >= 1100
                                ? 4
                                : w >= 720
                                    ? 3
                                    : w >= 480
                                        ? 2
                                        : 1;
                            final spacing = isCompact ? 12.0 : 16.0;
                            final cardW = (w - spacing * (cols - 1)) / cols;
                            final cardH = cardW * (9 / 16) + 46.0;
                            return SliverGrid(
                              delegate: SliverChildBuilderDelegate(
                                (context, index) {
                                  final hi = continueList[index];
                                  return _ResumeWallCard(
                                    api: widget.session.api,
                                    homeItem: hi,
                                    onTap: () => _openItem(
                                      hi.series?.id ?? hi.item.id,
                                      initialItem: hi.series ?? hi.item,
                                    ),
                                    onPlayTap: () => _playHomeItem(hi),
                                  );
                                },
                                childCount: continueList.length,
                              ),
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: cols,
                                mainAxisSpacing: spacing,
                                crossAxisSpacing: spacing,
                                mainAxisExtent: cardH,
                              ),
                            );
                          },
                        ),
                      )
                    else if (_filter == _WallFilterKind.library &&
                        _loadingLibrary &&
                        tiles.isEmpty)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (tiles.isEmpty)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: EmptyStateView(
                          icon: Icons.movie_outlined,
                          title: '暂无未观看内容',
                          subtitle: '已看完的内容可在“媒体库”中查看，新入库后下拉刷新',
                        ),
                      )
                    else
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPad,
                          4,
                          horizontalPad,
                          40,
                        ),
                        sliver: SliverLayoutBuilder(
                          builder: (context, constraints) {
                            final w = constraints.crossAxisExtent;
                            final cols = w >= 1400
                                ? 8
                                : w >= 1160
                                    ? 7
                                    : w >= 940
                                        ? 6
                                        : w >= 740
                                            ? 5
                                            : w >= 540
                                                ? 4
                                                : 3;
                            final colGap = cols <= 3 ? 9.0 : 13.0;
                            final rowGap = cols <= 3 ? 14.0 : 18.0;
                            final tileW = (w - colGap * (cols - 1)) / cols;
                            // 2:3 poster art + 6px gap + single crisp title line (~20px)
                            final tileH = tileW * 1.5 + 28.0;
                            return SliverGrid(
                              delegate: SliverChildBuilderDelegate(
                                (context, index) {
                                  final t = tiles[index];
                                  return _PosterWallTile(
                                    api: widget.session.api,
                                    data: t,
                                    onTap: () => _openItem(
                                      t.item.id,
                                      initialItem: t.item,
                                    ),
                                  );
                                },
                                childCount: tiles.length,
                              ),
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: cols,
                                mainAxisSpacing: rowGap,
                                crossAxisSpacing: colGap,
                                mainAxisExtent: tileH,
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
        ),
      ],
      ),
    );
  }
}

class _WallTileData {
  const _WallTileData({required this.item});

  final MediaItem item;
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? count;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.textPrimary
                : Colors.white.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(999),
            border: selected
                ? null
                : Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                    width: 0.8,
                  ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: selected ? Colors.black : AppColors.textPrimary,
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  height: 1.1,
                ),
              ),
              if (count != null && count! > 0) ...[
                const SizedBox(width: 5),
                Text(
                  '$count',
                  style: TextStyle(
                    color: selected
                        ? Colors.black.withValues(alpha: 0.58)
                        : AppColors.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    height: 1.1,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PosterWallTile extends StatefulWidget {
  const _PosterWallTile({
    required this.api,
    required this.data,
    required this.onTap,
  });

  final DockApiClient api;
  final _WallTileData data;
  final VoidCallback onTap;

  @override
  State<_PosterWallTile> createState() => _PosterWallTileState();
}

class _PosterWallTileState extends State<_PosterWallTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.data.item;
    final ud = item.userData;
    final isWatched = ud?.isWatched ?? false;
    final progress = isWatched ? 0.0 : (ud?.progressRatio ?? 0.0);

    String? rightBadge;
    if (!isWatched && ud != null) {
      if (ud.totalEpisodes > 0 && ud.watchedEpisodes > 0) {
        rightBadge = '${ud.watchedEpisodes}/${ud.totalEpisodes} 集';
      } else if (ud.positionSec > 0 && ud.durationSec > 0) {
        final pct = ((ud.positionSec / ud.durationSec) * 100)
            .round()
            .clamp(1, 99);
        rightBadge = '$pct%';
      }
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 2 / 3,
              child: AnimatedScale(
                scale: _hovered ? 1.035 : 1.0,
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: _hovered
                        ? Border.all(
                            color: Colors.white.withValues(alpha: 0.72),
                            width: 1.5,
                          )
                        : null,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.55),
                        blurRadius: _hovered ? 20 : 10,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        DockImage(
                          api: widget.api,
                          imagePath: item.posterPath,
                          size: 'thumb',
                          placeholderTitle: '',
                        ),
                        // Subtle bottom scrim only when showing a badge or progress bar
                        if (progress > 0 || rightBadge != null)
                          const Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: 44,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.transparent,
                                      Color(0xB8000000),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (_hovered)
                          Container(
                            color: Colors.black.withValues(alpha: 0.22),
                            alignment: Alignment.center,
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.92),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.black,
                                size: 24,
                              ),
                            ),
                          ),
                        // Top-left: restrained rating pill
                        if (item.rating > 0)
                          Positioned(
                            top: 6,
                            left: 6,
                            child: _MicroPill(
                              icon: Icons.star_rounded,
                              iconColor: AppColors.accentGold,
                              label: item.rating.toStringAsFixed(1),
                            ),
                          ),
                        // Top-right: watched check or favorite heart
                        if (isWatched)
                          Positioned(
                            top: 6,
                            right: 6,
                            child: Container(
                              padding: const EdgeInsets.all(3.5),
                              decoration: const BoxDecoration(
                                color: AppColors.success,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.check_rounded,
                                size: 12,
                                color: Colors.black,
                              ),
                            ),
                          )
                        else if (ud?.isFavorite == true)
                          Positioned(
                            top: 6,
                            right: 6,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.62),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.favorite_rounded,
                                size: 11,
                                color: AppColors.danger,
                              ),
                            ),
                          ),
                        // Bottom-right progress / episode badge
                        if (rightBadge != null)
                          Positioned(
                            right: 6,
                            bottom: progress > 0 ? 7 : 6,
                            child: _MicroPill(label: rightBadge),
                          ),
                        // Razor-thin bottom progress line
                        if (progress > 0)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: LinearProgressIndicator(
                              value: progress.clamp(0.0, 1.0),
                              minHeight: 3,
                              backgroundColor: Colors.white24,
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                AppColors.primary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              item.title.isNotEmpty ? item.title : '未命名',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFFEBEBF0),
                fontWeight: FontWeight.w500,
                fontSize: 12.5,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResumeWallCard extends StatelessWidget {
  const _ResumeWallCard({
    required this.api,
    required this.homeItem,
    required this.onTap,
    required this.onPlayTap,
  });

  final DockApiClient api;
  final HomeItem homeItem;
  final VoidCallback onTap;
  final VoidCallback onPlayTap;

  @override
  Widget build(BuildContext context) {
    final ud = homeItem.userData;
    final progress = ud.progressRatio;
    final remainingSec =
        ud.durationSec > ud.positionSec ? ud.durationSec - ud.positionSec : 0;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DockImage(
                    api: api,
                    imagePath: homeItem.preferredBackdropPath,
                    size: 'medium',
                    placeholderTitle: '',
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x14000000),
                          Color(0xAA000000),
                        ],
                      ),
                    ),
                  ),
                  Center(
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.52),
                      shape: CircleBorder(
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.38),
                          width: 1.0,
                        ),
                      ),
                      child: InkWell(
                        onTap: onPlayTap,
                        customBorder: const CircleBorder(),
                        child: const Padding(
                          padding: EdgeInsets.all(11),
                          child: Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 28,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (ud.positionSec > 0 && remainingSec > 0)
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: _MicroPill(
                        label: '剩余 ${formatRuntimeMinutes(remainingSec)}',
                      ),
                    ),
                  if (progress > 0)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        value: progress.clamp(0.0, 1.0),
                        minHeight: 3,
                        backgroundColor: Colors.white24,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          AppColors.primary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            homeItem.displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFFEBEBF0),
              fontWeight: FontWeight.w600,
              fontSize: 13.5,
            ),
          ),
          if (homeItem.displaySubtitle.isNotEmpty)
            Text(
              homeItem.displaySubtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 11.5,
              ),
            ),
        ],
      ),
    );
  }
}

class _MicroPill extends StatelessWidget {
  const _MicroPill({
    required this.label,
    this.icon,
    this.iconColor,
  });

  final String label;
  final IconData? icon;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.64),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 10.5, color: iconColor ?? Colors.white),
            const SizedBox(width: 2.5),
          ],
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w600,
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }
}
