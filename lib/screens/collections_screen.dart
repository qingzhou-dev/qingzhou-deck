import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../navigation/app_routes.dart';
import '../state/session_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/media_cards.dart';
import '../widgets/poster_image.dart';

class CollectionsScreen extends StatefulWidget {
  const CollectionsScreen({super.key, required this.session});

  final SessionController session;

  @override
  State<CollectionsScreen> createState() => _CollectionsScreenState();
}

class _CollectionsScreenState extends State<CollectionsScreen> {
  bool _loading = true;
  String? _error;
  List<CollectionModel> _collections = const [];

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
      final list = await widget.session.api.getCollections();
      if (!mounted) return;
      setState(() {
        _collections = list;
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
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ErrorStateView(message: _error!, onRetry: _load);
    }
    if (_collections.isEmpty) {
      return const EmptyStateView(
        icon: Icons.collections_bookmark_outlined,
        title: '暂无系列合集',
        subtitle: '当影片关联到 TMDB 系列合集后会自动在此呈现',
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: GridView.builder(
        padding: const EdgeInsets.all(20),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 260,
          mainAxisSpacing: 18,
          crossAxisSpacing: 16,
          childAspectRatio: 0.72,
        ),
        itemCount: _collections.length,
        itemBuilder: (context, index) {
          final col = _collections[index];
          return InkWell(
            onTap: () => AppRoutes.openCollectionDetail(
              context,
              widget.session,
              col.id,
              initialCollection: col,
            ),
            borderRadius: BorderRadius.circular(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(13),
                      child: DockImage(
                        api: widget.session.api,
                        imagePath: col.posterPath.isNotEmpty
                            ? col.posterPath
                            : col.backdropPath,
                        size: 'thumb',
                        placeholderIcon: Icons.collections_bookmark_outlined,
                        placeholderTitle: col.name,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  col.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                if (col.overview.isNotEmpty) ...[
                  const SizedBox(height: 2),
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
          );
        },
      ),
    );
  }
}
