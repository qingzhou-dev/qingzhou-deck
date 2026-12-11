import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../navigation/app_routes.dart';
import '../state/session_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/media_cards.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.session,
    this.initialLibraryId,
  });

  final SessionController session;
  final int? initialLibraryId;

  @override
  State<LibraryScreen> createState() => LibraryScreenState();
}

class LibraryScreenState extends State<LibraryScreen> {
  final ScrollController _scrollController = ScrollController();

  int? _selectedLibraryId;
  String _selectedType = 'movie,series';
  String _selectedWatchStatus = '';
  bool _onlyFavorites = false;
  int? _selectedGenreId;
  int? _selectedYear;
  String _selectedMatchStatus = '';
  String _selectedSort = 'added';

  List<Genre> _genres = const [];
  List<MediaItem> _items = const [];
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  static const _pageSize = 48;

  @override
  void initState() {
    super.initState();
    _selectedLibraryId = widget.initialLibraryId;
    _scrollController.addListener(_onScroll);
    _loadInitial();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void selectLibrary(int? libraryId, {bool? favoriteOnly}) {
    final nextFav = favoriteOnly ?? _onlyFavorites;
    if (_selectedLibraryId == libraryId && _onlyFavorites == nextFav) return;
    setState(() {
      _selectedLibraryId = libraryId;
      _onlyFavorites = nextFav;
    });
    _fetchItems(reset: true);
  }

  void openFavorites() {
    setState(() {
      _selectedLibraryId = null;
      _selectedWatchStatus = '';
      _onlyFavorites = true;
    });
    _fetchItems(reset: true);
  }

  void _onScroll() {
    if (_loading || _loadingMore || _items.length >= _total) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 360) {
      _fetchItems(reset: false);
    }
  }

  Future<void> _loadInitial() async {
    try {
      final genres = await widget.session.api.getGenres();
      if (mounted) {
        setState(() => _genres = genres);
      }
    } catch (_) {
      // Genres are optional filter chips; do not block main item grid.
    }
    await _fetchItems(reset: true);
  }

  Future<void> _fetchItems({required bool reset}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      setState(() => _loadingMore = true);
    }

    try {
      final offset = reset ? 0 : _items.length;
      final res = await widget.session.api.listItems(
        libraryId: _selectedLibraryId,
        type: (_onlyFavorites && _selectedType == 'movie,series')
            ? null
            : _selectedType,
        watchStatus:
            _selectedWatchStatus.isEmpty ? null : _selectedWatchStatus,
        favoriteOnly: _onlyFavorites,
        genreId: _selectedGenreId,
        year: _selectedYear,
        matchStatus: _selectedMatchStatus.isEmpty ? null : _selectedMatchStatus,
        sort: _selectedSort,
        limit: _pageSize,
        offset: offset,
      );
      if (!mounted) return;
      setState(() {
        if (reset) {
          _items = res.items;
        } else {
          _items = [..._items, ...res.items];
        }
        _total = res.total;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  /// Updates an item's watched/progress state in place without resetting scroll.
  Future<void> _refreshItemInPlace(int itemId) async {
    try {
      final detail = await widget.session.api.getItemDetail(itemId);
      if (!mounted) return;
      final idx = _items.indexWhere((e) => e.id == itemId);
      if (idx < 0) return;

      final ud = detail.userData;
      final isWatched = ud?.isWatched ?? false;
      final isFavorite = ud?.isFavorite ?? false;
      final hasProgress = ud?.hasPartialProgress ?? false;

      final matchesWatchFilter = switch (_selectedWatchStatus) {
        'watched' => isWatched,
        'unwatched' => !isWatched && !hasProgress,
        'in_progress' => !isWatched && hasProgress,
        _ => true,
      };
      final matchesFavFilter = !_onlyFavorites || isFavorite;

      setState(() {
        final next = List<MediaItem>.of(_items);
        if (!matchesWatchFilter || !matchesFavFilter) {
          next.removeAt(idx);
          _total = (_total - 1).clamp(0, _total);
        } else {
          next[idx] = next[idx].copyWith(userData: ud);
        }
        _items = next;
      });
    } catch (_) {
      // Ignore transient refresh errors; keep current scroll & list intact.
    }
  }

  int get _advancedFilterCount {
    int count = 0;
    if (_selectedType != 'movie,series') count++;
    if (_selectedGenreId != null) count++;
    if (_selectedYear != null) count++;
    if (_selectedMatchStatus.isNotEmpty) count++;
    return count;
  }

  void _resetAllFilters() {
    setState(() {
      _selectedLibraryId = null;
      _selectedType = 'movie,series';
      _selectedWatchStatus = '';
      _onlyFavorites = false;
      _selectedGenreId = null;
      _selectedYear = null;
      _selectedMatchStatus = '';
      _selectedSort = 'added';
    });
    _fetchItems(reset: true);
  }

  void _showAdvancedFilterSheet() {
    final nowYear = DateTime.now().year;
    final years = List.generate(35, (i) => nowYear - i);

    var tempType = _selectedType;
    var tempGenreId = _selectedGenreId;
    var tempYear = _selectedYear;
    var tempMatch = _selectedMatchStatus;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        '更多筛选',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () {
                          setSheetState(() {
                            tempType = 'movie,series';
                            tempGenreId = null;
                            tempYear = null;
                            tempMatch = '';
                          });
                        },
                        child: const Text('重置'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '类型',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final opt in const [
                        ('movie,series', '全部'),
                        ('movie', '电影'),
                        ('series', '剧集'),
                      ])
                        ChoiceChip(
                          label: Text(opt.$2),
                          selected: tempType == opt.$1,
                          onSelected: (_) =>
                              setSheetState(() => tempType = opt.$1),
                        ),
                    ],
                  ),
                  if (_genres.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text(
                      '流派',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('全部流派'),
                          selected: tempGenreId == null,
                          onSelected: (_) =>
                              setSheetState(() => tempGenreId = null),
                        ),
                        for (final g in _genres)
                          ChoiceChip(
                            label: Text(g.name),
                            selected: tempGenreId == g.id,
                            onSelected: (_) =>
                                setSheetState(() => tempGenreId = g.id),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '发行年份',
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _CompactDropdown<int?>(
                              value: tempYear,
                              expanded: true,
                              items: [
                                const DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text('全部年份'),
                                ),
                                ...years.map(
                                  (y) => DropdownMenuItem<int?>(
                                    value: y,
                                    child: Text('$y'),
                                  ),
                                ),
                              ],
                              onChanged: (v) =>
                                  setSheetState(() => tempYear = v),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '匹配状态',
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _CompactDropdown<String>(
                              value: tempMatch,
                              expanded: true,
                              items: const [
                                DropdownMenuItem(value: '', child: Text('全部状态')),
                                DropdownMenuItem(
                                    value: 'matched', child: Text('已刮削')),
                                DropdownMenuItem(
                                    value: 'manual', child: Text('人工纠偏')),
                                DropdownMenuItem(
                                    value: 'local', child: Text('本地信息')),
                                DropdownMenuItem(
                                    value: 'unmatched', child: Text('未匹配')),
                              ],
                              onChanged: (v) {
                                if (v != null) {
                                  setSheetState(() => tempMatch = v);
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        setState(() {
                          _selectedType = tempType;
                          _selectedGenreId = tempGenreId;
                          _selectedYear = tempYear;
                          _selectedMatchStatus = tempMatch;
                        });
                        _fetchItems(reset: true);
                      },
                      child: const Text('应用筛选'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final libraries = widget.session.libraries;

    return RefreshIndicator(
      onRefresh: () => _fetchItems(reset: true),
      child: CustomScrollView(
        key: const PageStorageKey<String>('library_scroll_view'),
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverAppBar(
            floating: true,
            snap: true,
            automaticallyImplyLeading: false,
            backgroundColor: AppColors.surface.withValues(alpha: 0.92),
            surfaceTintColor: Colors.transparent,
            toolbarHeight: 58,
            titleSpacing: 0,
            title: _buildCompactFilterBar(libraries),
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(1),
              child: Divider(height: 1),
            ),
          ),
          if (_loading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null && _items.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: ErrorStateView(
                message: _error!,
                onRetry: () => _fetchItems(reset: true),
              ),
            )
          else if (_items.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyStateView(
                icon: Icons.filter_alt_off_outlined,
                title: '没有符合条件的影片',
                subtitle: '试试调整媒体库、观看状态或筛选条件',
                action: OutlinedButton(
                  onPressed: _resetAllFilters,
                  child: const Text('重置筛选'),
                ),
              ),
            )
          else ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 192,
                  mainAxisSpacing: 18,
                  crossAxisSpacing: 16,
                  childAspectRatio: 0.565,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final item = _items[index];
                    return MediaPosterCard(
                      api: widget.session.api,
                      item: item,
                      onTap: () async {
                        final changed = await AppRoutes.openItemDetail(
                          context,
                          widget.session,
                          item.id,
                          initialItem: item,
                        );
                        if (changed == true && mounted) {
                          _refreshItemInPlace(item.id);
                        }
                      },
                    );
                  },
                  childCount: _items.length,
                ),
              ),
            ),
            if (_loadingMore)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildCompactFilterBar(List<Library> libraries) {
    final advCount = _advancedFilterCount;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          _CompactDropdown<int?>(
            value: _selectedLibraryId,
            items: [
              const DropdownMenuItem<int?>(
                value: null,
                child: Text('全部媒体库'),
              ),
              ...libraries.map(
                (lib) => DropdownMenuItem<int?>(
                  value: lib.id,
                  child: Text(lib.name),
                ),
              ),
            ],
            onChanged: selectLibrary,
          ),
          const SizedBox(width: 8),
          _CompactDropdown<String>(
            value: _selectedWatchStatus,
            items: const [
              DropdownMenuItem(value: '', child: Text('全部进度')),
              DropdownMenuItem(value: 'unwatched', child: Text('未观看')),
              DropdownMenuItem(value: 'in_progress', child: Text('观看中')),
              DropdownMenuItem(value: 'watched', child: Text('已观看')),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() => _selectedWatchStatus = v);
              _fetchItems(reset: true);
            },
          ),
          const SizedBox(width: 8),
          InkWell(
            onTap: () {
              setState(() => _onlyFavorites = !_onlyFavorites);
              _fetchItems(reset: true);
            },
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: _onlyFavorites
                    ? AppColors.danger.withValues(alpha: 0.18)
                    : AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _onlyFavorites
                      ? AppColors.danger.withValues(alpha: 0.7)
                      : AppColors.border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _onlyFavorites
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    size: 16,
                    color: _onlyFavorites
                        ? AppColors.danger
                        : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '收藏',
                    style: TextStyle(
                      color: _onlyFavorites
                          ? AppColors.danger
                          : AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          _CompactDropdown<String>(
            value: _selectedSort,
            items: const [
              DropdownMenuItem(value: 'added', child: Text('最新入库')),
              DropdownMenuItem(value: 'rating', child: Text('评分最高')),
              DropdownMenuItem(value: 'year', child: Text('发行年份')),
              DropdownMenuItem(value: 'title', child: Text('标题排序')),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() => _selectedSort = v);
              _fetchItems(reset: true);
            },
          ),
          const SizedBox(width: 8),
          InkWell(
            onTap: _showAdvancedFilterSheet,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: advCount > 0
                    ? AppColors.primary.withValues(alpha: 0.18)
                    : AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: advCount > 0
                      ? AppColors.primary.withValues(alpha: 0.6)
                      : AppColors.border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.tune_rounded,
                    size: 16,
                    color: advCount > 0
                        ? AppColors.primary
                        : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    advCount > 0 ? '筛选 ($advCount)' : '筛选',
                    style: TextStyle(
                      color: advCount > 0
                          ? AppColors.primary
                          : AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          if (_selectedLibraryId != null ||
              _selectedWatchStatus.isNotEmpty ||
              _onlyFavorites ||
              advCount > 0) ...[
            InkWell(
              onTap: _resetAllFilters,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceHighlight,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.borderStrong),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.restart_alt_rounded,
                        size: 15, color: AppColors.textSecondary),
                    SizedBox(width: 4),
                    Text(
                      '重置',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.surfaceHighlight.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '共 $_total 部',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactDropdown<T> extends StatelessWidget {
  const _CompactDropdown({
    required this.value,
    required this.items,
    required this.onChanged,
    this.expanded = false,
  });

  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          items: items,
          onChanged: onChanged,
          isExpanded: expanded,
          dropdownColor: AppColors.surfaceElevated,
          style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 18,
            color: AppColors.textSecondary,
          ),
          isDense: true,
        ),
      ),
    );
  }
}
