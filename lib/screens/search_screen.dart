import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../navigation/app_routes.dart';
import '../state/session_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/media_cards.dart';
import '../widgets/poster_image.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.session});

  final SessionController session;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _queryController = TextEditingController();
  Timer? _debounce;

  String _lastQuery = '';
  bool _searching = false;
  String? _error;

  List<MediaItem> _mediaResults = const [];
  int _mediaTotal = 0;
  List<PersonSummary> _personResults = const [];
  int _personTotal = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _queryController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _runSearch(value.trim());
    });
  }

  Future<void> _runSearch(String query) async {
    if (query.isEmpty) {
      setState(() {
        _lastQuery = '';
        _mediaResults = const [];
        _personResults = const [];
        _mediaTotal = 0;
        _personTotal = 0;
        _error = null;
        _searching = false;
      });
      return;
    }

    setState(() {
      _lastQuery = query;
      _searching = true;
      _error = null;
    });

    try {
      final api = widget.session.api;
      final results = await Future.wait([
        api.listItems(q: query, type: 'movie,series', limit: 48),
        api.listPersons(q: query, limit: 24),
      ]);
      if (!mounted) return;
      final mediaPage = results[0] as PaginatedItems<MediaItem>;
      final personPage = results[1] as PaginatedItems<PersonSummary>;
      setState(() {
        _mediaResults = mediaPage.items;
        _mediaTotal = mediaPage.total;
        _personResults = personPage.items;
        _personTotal = personPage.total;
        _searching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _searching = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: TextField(
            controller: _queryController,
            onChanged: _onQueryChanged,
            onSubmitted: (v) {
              _debounce?.cancel();
              _runSearch(v.trim());
            },
            decoration: InputDecoration(
              hintText: '搜索影片、剧集、原标题、简介或演职员...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _queryController.text.isNotEmpty
                  ? IconButton(
                      onPressed: () {
                        _queryController.clear();
                        _runSearch('');
                      },
                      icon: const Icon(Icons.close_rounded),
                    )
                  : null,
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _buildBody(),
        ),
      ],
    );
  }

  Widget _buildBody() {
    if (_lastQuery.isEmpty) {
      return const EmptyStateView(
        icon: Icons.manage_search_rounded,
        title: '全文检索引擎 (FTS5)',
        subtitle: '输入片名、外文原名、简介关键词或演员姓名即可快速查找',
      );
    }
    if (_searching) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ErrorStateView(
        message: _error!,
        onRetry: () => _runSearch(_lastQuery),
      );
    }
    if (_mediaResults.isEmpty && _personResults.isEmpty) {
      return EmptyStateView(
        icon: Icons.search_off_rounded,
        title: '未找到 "$_lastQuery" 相关结果',
        subtitle: '试试更换关键词或缩短搜索词',
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        if (_personResults.isNotEmpty) ...[
          Text(
            '演职员 ($_personTotal)',
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 146,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _personResults.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, index) {
                final ps = _personResults[index];
                return InkWell(
                  onTap: () => AppRoutes.openPersonDetail(
                    context,
                    widget.session,
                    ps.person.id,
                    initialPerson: ps.person,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 96,
                    child: Column(
                      children: [
                        Container(
                          width: 82,
                          height: 82,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: AppColors.border),
                          ),
                          child: ClipOval(
                            child: DockImage(
                              api: widget.session.api,
                              imagePath: ps.person.profilePath,
                              size: 'thumb',
                              placeholderIcon: Icons.person_outline_rounded,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          ps.person.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${ps.mediaCount} 部作品',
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
          const SizedBox(height: 20),
        ],
        if (_mediaResults.isNotEmpty) ...[
          Text(
            '影视作品 ($_mediaTotal)',
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 185,
              mainAxisSpacing: 18,
              crossAxisSpacing: 16,
              childAspectRatio: 0.56,
            ),
            itemCount: _mediaResults.length,
            itemBuilder: (context, index) {
              final item = _mediaResults[index];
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
                    try {
                      final d = await widget.session.api.getItemDetail(item.id);
                      if (!mounted) return;
                      setState(() {
                        final next = List<MediaItem>.of(_mediaResults);
                        next[index] = next[index].copyWith(userData: d.userData);
                        _mediaResults = next;
                      });
                    } catch (_) {}
                  }
                },
              );
            },
          ),
        ],
      ],
    );
  }
}
