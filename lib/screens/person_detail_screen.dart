import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../navigation/app_routes.dart';
import '../state/session_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/media_cards.dart';
import '../widgets/poster_image.dart';

class PersonDetailScreen extends StatefulWidget {
  const PersonDetailScreen({
    super.key,
    required this.session,
    required this.personId,
    this.initialPerson,
  });

  final SessionController session;
  final int personId;
  final Person? initialPerson;

  @override
  State<PersonDetailScreen> createState() => _PersonDetailScreenState();
}

class _PersonDetailScreenState extends State<PersonDetailScreen> {
  bool _loading = true;
  String? _error;
  PersonDetail? _detail;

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
      final detail = await widget.session.api.getPersonDetail(widget.personId);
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
    final p = _detail?.person ?? widget.initialPerson;

    return Scaffold(
      appBar: AppBar(title: Text(p?.name ?? '演职员详情')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorStateView(message: _error!, onRetry: _load)
              : _detail == null
                  ? const EmptyStateView(
                      icon: Icons.person_off_outlined,
                      title: '未找到该演职员信息',
                    )
                  : CustomScrollView(
                      slivers: [
                        SliverToBoxAdapter(
                          child: _buildProfileHeader(_detail!.person),
                        ),
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                            child: Text(
                              '参演作品 (${_detail!.items.length})',
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                          sliver: SliverGrid(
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
                                        if (!mounted || _detail == null) return;
                                        setState(() {
                                          final next = List<MediaItem>.of(
                                            _detail!.items,
                                          );
                                          next[index] = next[index]
                                              .copyWith(userData: d.userData);
                                          _detail = PersonDetail(
                                            person: _detail!.person,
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

  Widget _buildProfileHeader(Person p) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 560;
            final avatar = SizedBox(
              width: isNarrow ? 120 : 150,
              height: isNarrow ? 160 : 200,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: DockImage(
                  api: widget.session.api,
                  imagePath: p.profilePath,
                  size: 'medium',
                  placeholderIcon: Icons.person_outline_rounded,
                ),
              ),
            );

            final info = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.name,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (p.originalName.isNotEmpty && p.originalName != p.name) ...[
                  const SizedBox(height: 4),
                  Text(
                    p.originalName,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    if (p.birthday.isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.cake_outlined,
                            size: 16,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            p.birthday,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    if (p.placeOfBirth.isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.place_outlined,
                            size: 16,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            p.placeOfBirth,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                if (p.biography.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    p.biography,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                      height: 1.55,
                    ),
                  ),
                ],
              ],
            );

            if (isNarrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(child: avatar),
                  const SizedBox(height: 16),
                  info,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                avatar,
                const SizedBox(width: 22),
                Expanded(child: info),
              ],
            );
          },
        ),
      ),
    );
  }
}
