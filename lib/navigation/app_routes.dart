import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../screens/collection_detail_screen.dart';
import '../screens/item_detail_screen.dart';
import '../screens/person_detail_screen.dart';
import '../screens/player_screen.dart';
import '../state/session_controller.dart';
import '../theme/app_theme.dart';

class AppRoutes {
  static Future<bool?> openItemDetail(
    BuildContext context,
    SessionController session,
    int itemId, {
    MediaItem? initialItem,
  }) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ItemDetailScreen(
          session: session,
          itemId: itemId,
          initialItem: initialItem,
        ),
      ),
    );
  }

  static Future<void> openCollectionDetail(
    BuildContext context,
    SessionController session,
    int collectionId, {
    CollectionModel? initialCollection,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CollectionDetailScreen(
          session: session,
          collectionId: collectionId,
          initialCollection: initialCollection,
        ),
      ),
    );
  }

  static Future<void> openPersonDetail(
    BuildContext context,
    SessionController session,
    int personId, {
    Person? initialPerson,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PersonDetailScreen(
          session: session,
          personId: personId,
          initialPerson: initialPerson,
        ),
      ),
    );
  }

  static Future<bool?> playItemById(
    BuildContext context,
    SessionController session,
    int itemId, {
    int? resumePositionSec,
  }) async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: Card(
          color: AppColors.surfaceElevated,
          child: Padding(
            padding: EdgeInsets.all(24),
            child: CircularProgressIndicator(),
          ),
        ),
      ),
    );

    try {
      final detail = await session.api.getItemDetail(itemId);
      if (!context.mounted) return null;
      Navigator.of(context, rootNavigator: true).pop();
      return await playItemDetail(
        context,
        session,
        detail,
        resumePositionSec: resumePositionSec ?? detail.userData?.positionSec ?? 0,
      );
    } catch (e) {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('无法加载播放信息: $e')),
        );
      }
      return null;
    }
  }

  static Future<bool?> playItemDetail(
    BuildContext context,
    SessionController session,
    ItemDetail detail, {
    MediaSource? source,
    BdmvFile? bdmvFile,
    int resumePositionSec = 0,
    List<MediaItem> siblingEpisodes = const [],
  }) async {
    final chosenSource = source ?? detail.primarySource;
    if (chosenSource == null) {
      if (detail.item.isSeries) {
        return openItemDetail(
          context,
          session,
          detail.item.id,
          initialItem: detail.item,
        );
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前条目暂无可用片源')),
      );
      return null;
    }

    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          session: session,
          detail: detail,
          initialSource: chosenSource,
          initialBdmvFile: bdmvFile,
          initialPositionSec: resumePositionSec,
          siblingEpisodes: siblingEpisodes,
        ),
      ),
    );
  }
}
