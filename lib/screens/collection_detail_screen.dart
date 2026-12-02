import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../navigation/app_routes.dart';
import '../state/session_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/media_cards.dart';
import '../widgets/poster_image.dart';

class CollectionDetailScreen extends StatefulWidget {
  const CollectionDetailScreen({
    super.key,
    required this.session,
    required this.collectionId,
    this.initialCollection,
  });

  final SessionController session;
  final int collectionId;
  final CollectionModel? initialCollection;

  @override
  State<CollectionDetailScreen> createState() => _CollectionDetailScreenState();
}

class _CollectionDetailScreenState extends State<CollectionDetailScreen> {
  bool _loading = true;
  String? _error;
  CollectionDetail? _detail;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail =
          await widget.session.api.getCollectionDetail(widget.collectionId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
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

  @override
  Widget build(BuildContext context) {
    final col = _detail?.collection ?? widget.initialCollection;

    return Scaffold(
      appBar: AppBar(title: Text(col?.name ?? '系列合集')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorStateView(message: _error!, onRetry: _load)
              : _detail == null
                  ? const EmptyStateView(
                      icon: Icons.collections_bookmark_outlined,
                      title: '未找到合集信息',
                    )
                  : CustomScrollView(
                      slivers: [
                        SliverToBoxAdapter(
                          child: _buildHeader(_detail!.collection),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                          sliver: _detail!.items.isEmpty
                              ? const SliverToBoxAdapter(
                                  child: EmptyStateView(
                                    icon: Icons.movie_outlined,
                                    title: '当前权限下暂无可访问影片',
                                  ),
                                )
                              : SliverGrid(
                                  gridDelegate:
                                      const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 185,
                                    mainAxisSpacing: 18,
                                    crossAxisSpacing: 16,
                                    childAspectRatio: 0.56,
                                  ),
                                  delegate: SliverChildBuilderDelegate(
                                    (context, index) {
                                      final item = _detail!.items[index];
                                      return MediaPosterCard(
                                        api: widget.session.api,
                                        item: item,
                                        onTap: () async {
                                          final changed =
                                              await AppRoutes.openItemDetail(
                                            context,
                                            widget.session,
                                            item.id,
                                            initialItem: item,
                                          );
                                          if (changed == true && mounted) {
                                            try {
                                              final d = await widget.session.api
                                                  .getItemDetail(item.id);
                                              if (!mounted || _detail == null) {
                                                return;
                                              }
                                              setState(() {
                                                final next =
                                                    List<MediaItem>.of(
                                                  _detail!.items,
                                                );
                                                next[index] = next[index]
                                                    .copyWith(
                                                        userData: d.userData);
                                                _detail = CollectionDetail(
                                                  collection:
                                                      _detail!.collection,
                                                  items: next,
                                                );
                                              });
                                            } catch (_) {}
                                          }
                                        },
                                      );
                                    },
                                    childCount: _detail!.items.length,
                                  ),
                                ),
                        ),
                      ],
                    ),
    );
  }

  Widget _buildHeader(CollectionModel col) {
    final bg = col.backdropPath.isNotEmpty ? col.backdropPath : col.posterPath;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 220,
          child: Stack(
            fit: StackFit.expand,
            children: [
              DockImage(
                api: widget.session.api,
                imagePath: bg,
                size: 'orig',
                placeholderTitle: col.name,
              ),
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomLeft,
                    end: Alignment.topRight,
                    colors: [
                      AppColors.bg.withValues(alpha: 0.94),
                      AppColors.bg.withValues(alpha: 0.55),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      col.name,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (col.overview.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        col.overview,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                          height: 1.45,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      '共 ${_detail!.items.length} 部作品',
                      style: const TextStyle(
                        color: AppColors.primary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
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
