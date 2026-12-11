import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/api_client.dart';
import '../theme/app_theme.dart';
import 'poster_image.dart';

class MediaPosterCard extends StatefulWidget {
  const MediaPosterCard({
    super.key,
    required this.api,
    required this.item,
    required this.onTap,
    this.width,
    this.subtitle,
    this.progress,
    this.isWatched = false,
  });

  final DockApiClient api;
  final MediaItem item;
  final VoidCallback onTap;
  final double? width;
  final String? subtitle;
  final double? progress;
  final bool isWatched;

  @override
  State<MediaPosterCard> createState() => _MediaPosterCardState();
}

class _MediaPosterCardState extends State<MediaPosterCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final ud = item.userData;
    final effectiveWatched = widget.isWatched || (ud?.isWatched ?? false);
    final effectiveProgress = widget.progress ??
        (effectiveWatched ? 0.0 : (ud?.progressRatio ?? 0.0));

    String? progressBadge;
    if (!effectiveWatched && ud != null) {
      if (ud.totalEpisodes > 0 && ud.watchedEpisodes > 0) {
        progressBadge = '${ud.watchedEpisodes}/${ud.totalEpisodes} 集';
      } else if (ud.positionSec > 0 && ud.durationSec > 0) {
        final pct = ((ud.positionSec / ud.durationSec) * 100)
            .round()
            .clamp(1, 99);
        progressBadge = '$pct%';
      } else if (ud.positionSec > 0) {
        progressBadge = '观看中';
      }
    }

    final sub = widget.subtitle ??
        [
          if (item.isEpisode) item.episodeCode,
          if (item.year > 0) '${item.year}',
          item.itemTypeLabel,
        ].join(' · ');

    final card = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 2 / 3,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _hovered
                        ? AppColors.primary.withValues(alpha: 0.9)
                        : AppColors.border,
                    width: _hovered ? 1.5 : 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: _hovered
                          ? AppColors.primary.withValues(alpha: 0.18)
                          : Colors.black.withValues(alpha: 0.32),
                      blurRadius: _hovered ? 20 : 12,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(13),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AnimatedScale(
                        scale: _hovered ? 1.03 : 1.0,
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOut,
                        child: DockImage(
                          api: widget.api,
                          imagePath: item.posterPath,
                          size: 'thumb',
                          placeholderTitle: item.title,
                        ),
                      ),
                      if (progressBadge != null || effectiveProgress > 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: 64,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Colors.black.withValues(alpha: 0.78),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (_hovered)
                        Container(
                          color: Colors.black.withValues(alpha: 0.25),
                          alignment: Alignment.center,
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.92),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: Color(0xFF061325),
                              size: 26,
                            ),
                          ),
                        ),
                      if (item.rating > 0)
                        Positioned(
                          top: 8,
                          left: 8,
                          child: _OverlayBadge(
                            icon: Icons.star_rounded,
                            iconColor: AppColors.accentGold,
                            label: item.rating.toStringAsFixed(1),
                          ),
                        ),
                      if (effectiveWatched)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: const BoxDecoration(
                              color: AppColors.success,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.check_rounded,
                              size: 14,
                              color: Color(0xFF052016),
                            ),
                          ),
                        )
                      else if (ud?.isFavorite == true)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.68),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.favorite_rounded,
                              size: 13,
                              color: AppColors.danger,
                            ),
                          ),
                        ),
                      if (progressBadge != null)
                        Positioned(
                          right: 8,
                          bottom: effectiveProgress > 0 ? 10 : 8,
                          child: _OverlayBadge(
                            label: progressBadge,
                            iconColor: AppColors.primary,
                          ),
                        ),
                      if (effectiveProgress > 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: LinearProgressIndicator(
                            value: effectiveProgress.clamp(0.0, 1.0),
                            minHeight: 4,
                            backgroundColor: Colors.black54,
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
            const SizedBox(height: 8),
            Text(
              item.title.isNotEmpty ? item.title : '未命名',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                sub,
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
    );

    if (widget.width != null) {
      return SizedBox(width: widget.width, child: card);
    }
    return card;
  }
}

class HomeBackdropCard extends StatefulWidget {
  const HomeBackdropCard({
    super.key,
    required this.api,
    required this.homeItem,
    required this.onTap,
    required this.onPlayTap,
    this.width = 290,
  });

  final DockApiClient api;
  final HomeItem homeItem;
  final VoidCallback onTap;
  final VoidCallback onPlayTap;
  final double width;

  @override
  State<HomeBackdropCard> createState() => _HomeBackdropCardState();
}

class _HomeBackdropCardState extends State<HomeBackdropCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final hi = widget.homeItem;
    final ud = hi.userData;
    final progress = ud.progressRatio;
    final remainingSec = ud.durationSec > ud.positionSec
        ? ud.durationSec - ud.positionSec
        : 0;

    return SizedBox(
      width: widget.width,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _hovered
                          ? AppColors.primary.withValues(alpha: 0.85)
                          : AppColors.border,
                      width: _hovered ? 1.5 : 1,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedScale(
                          scale: _hovered ? 1.025 : 1.0,
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOut,
                          child: DockImage(
                            api: widget.api,
                            imagePath: hi.preferredBackdropPath,
                            size: 'medium',
                            placeholderTitle: hi.displayTitle,
                          ),
                        ),
                        Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.08),
                                Colors.black.withValues(alpha: 0.72),
                              ],
                            ),
                          ),
                        ),
                        Center(
                          child: InkWell(
                            onTap: widget.onPlayTap,
                            borderRadius: BorderRadius.circular(999),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                color: _hovered
                                    ? AppColors.primary
                                    : Colors.black.withValues(alpha: 0.62),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.25),
                                ),
                              ),
                              child: Icon(
                                Icons.play_arrow_rounded,
                                color: _hovered
                                    ? const Color(0xFF061325)
                                    : Colors.white,
                                size: 26,
                              ),
                            ),
                          ),
                        ),
                        if (ud.positionSec > 0 && remainingSec > 0)
                          Positioned(
                            right: 10,
                            bottom: 10,
                            child: _OverlayBadge(
                              label: '剩余 ${formatRuntimeMinutes(remainingSec)}',
                            ),
                          ),
                        if (progress > 0)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 4,
                              backgroundColor: Colors.black54,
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
              const SizedBox(height: 8),
              Text(
                hi.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
              if (hi.displaySubtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  hi.displaySubtitle,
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
      ),
    );
  }
}

class _OverlayBadge extends StatelessWidget {
  const _OverlayBadge({
    this.icon,
    this.iconColor,
    required this.label,
  });

  final IconData? icon;
  final Color? iconColor;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.74),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: iconColor ?? Colors.white),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class EmptyStateView extends StatelessWidget {
  const EmptyStateView({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 52, color: AppColors.textMuted),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 18),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

class ErrorStateView extends StatelessWidget {
  const ErrorStateView({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return EmptyStateView(
      icon: Icons.cloud_off_rounded,
      title: '加载失败',
      subtitle: message,
      action: FilledButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh_rounded, size: 18),
        label: const Text('重试'),
      ),
    );
  }
}
