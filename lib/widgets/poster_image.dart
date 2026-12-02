import 'package:material_ui/material_ui.dart';

import '../services/api_client.dart';
import '../theme/app_theme.dart';

class DockImage extends StatelessWidget {
  const DockImage({
    super.key,
    required this.api,
    required this.imagePath,
    this.size = 'thumb',
    this.fit = BoxFit.cover,
    this.placeholderIcon = Icons.movie_outlined,
    this.placeholderTitle,
    this.borderRadius,
  });

  final DockApiClient api;
  final String imagePath;
  final String size;
  final BoxFit fit;
  final IconData placeholderIcon;
  final String? placeholderTitle;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final url = api.imageUrl(imagePath, size: size);
    Widget child;
    if (url.isEmpty) {
      child = _buildPlaceholder();
    } else {
      child = Image.network(
        url,
        fit: fit,
        width: double.infinity,
        height: double.infinity,
        frameBuilder: (context, imgChild, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded || frame != null) {
            return imgChild;
          }
          return Stack(
            fit: StackFit.expand,
            children: [
              _buildPlaceholder(showIcon: false),
              imgChild,
            ],
          );
        },
        errorBuilder: (_, _, _) => _buildPlaceholder(),
      );
    }

    if (borderRadius != null) {
      return ClipRRect(
        borderRadius: borderRadius!,
        child: child,
      );
    }
    return child;
  }

  Widget _buildPlaceholder({bool showIcon = true}) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.surfaceElevated,
            AppColors.surface,
          ],
        ),
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(12),
      child: showIcon
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(placeholderIcon, size: 32, color: AppColors.textMuted),
                if (placeholderTitle != null &&
                    placeholderTitle!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    placeholderTitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            )
          : null,
    );
  }
}
