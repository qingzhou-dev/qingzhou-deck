import 'package:material_ui/material_ui.dart';

import '../state/session_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/brand_logo.dart';
import 'collections_screen.dart';
import 'downloads_screen.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'persons_screen.dart';
import 'search_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.session});

  final SessionController session;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _tabIndex = 0;
  final GlobalKey<HomeScreenState> _homeKey = GlobalKey<HomeScreenState>();
  final GlobalKey<LibraryScreenState> _libraryKey =
      GlobalKey<LibraryScreenState>();

  void _openLibraryFromHome(int? libraryId) {
    setState(() => _tabIndex = 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _libraryKey.currentState?.selectLibrary(libraryId, favoriteOnly: false);
    });
  }

  void _openFavoritesFromHome() {
    setState(() => _tabIndex = 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _libraryKey.currentState?.openFavorites();
    });
  }

  void _openDownloadsScreen() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DownloadsScreen(session: widget.session),
      ),
    );
  }

  void _showAccountDialog() {
    final user = widget.session.user;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.account_circle_outlined, color: AppColors.primary),
            SizedBox(width: 10),
            Text('账号与服务器'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _InfoRow(label: '当前用户', value: user?.username ?? '-'),
            const SizedBox(height: 8),
            _InfoRow(
              label: '角色权限',
              value: widget.session.isAdmin ? '管理员 (${user?.role})' : (user?.role ?? '-'),
            ),
            const SizedBox(height: 8),
            _InfoRow(label: '服务器地址', value: widget.session.serverUrl),
            const SizedBox(height: 8),
            _InfoRow(
              label: '可见媒体库',
              value: '${widget.session.libraries.length} 个',
            ),
          ],
        ),
        actions: [
          if (widget.session.isAdmin)
            TextButton.icon(
              onPressed: () {
                Navigator.of(ctx).pop();
                _openDownloadsScreen();
              },
              icon: const Icon(Icons.download_for_offline_outlined),
              label: const Text('PT RSS 与下载'),
            ),
          TextButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              await widget.session.refreshSession();
              _homeKey.currentState?.load();
            },
            child: const Text('刷新权限与媒体库'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              widget.session.logout();
            },
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('退出登录'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 820;

    final pages = [
      HomeScreen(
        key: _homeKey,
        session: widget.session,
        onOpenLibrary: _openLibraryFromHome,
        onOpenFavorites: _openFavoritesFromHome,
      ),
      LibraryScreen(
        key: _libraryKey,
        session: widget.session,
      ),
      CollectionsScreen(session: widget.session),
      PersonsScreen(session: widget.session),
      SearchScreen(session: widget.session),
    ];

    const navItems = [
      (icon: Icons.home_outlined, activeIcon: Icons.home_rounded, label: '首页'),
      (
        icon: Icons.video_library_outlined,
        activeIcon: Icons.video_library_rounded,
        label: '媒体库'
      ),
      (
        icon: Icons.collections_bookmark_outlined,
        activeIcon: Icons.collections_bookmark_rounded,
        label: '合集'
      ),
      (
        icon: Icons.people_outline_rounded,
        activeIcon: Icons.people_rounded,
        label: '演职员'
      ),
      (
        icon: Icons.search_rounded,
        activeIcon: Icons.search_rounded,
        label: '搜索'
      ),
    ];

    return Scaffold(
      appBar: isWide
          ? null
          : AppBar(
              title: Text(navItems[_tabIndex].label),
              actions: [
                if (widget.session.isAdmin)
                  IconButton(
                    tooltip: 'PT RSS 与下载',
                    onPressed: _openDownloadsScreen,
                    icon: const Icon(Icons.download_for_offline_outlined),
                  ),
                IconButton(
                  tooltip: '搜索',
                  onPressed: () => setState(() => _tabIndex = 4),
                  icon: const Icon(Icons.search_rounded),
                ),
                IconButton(
                  tooltip: '账号与设置',
                  onPressed: _showAccountDialog,
                  icon: const Icon(Icons.account_circle_outlined),
                ),
              ],
            ),
      body: Row(
        children: [
          if (isWide)
            Container(
              width: 84,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.surface,
                    AppColors.bg.withValues(alpha: 0.96),
                  ],
                ),
                border: const Border(
                  right: BorderSide(color: AppColors.border),
                ),
              ),
              child: SafeArea(
                child: Column(
                  children: [
                    const SizedBox(height: 14),
                    const BrandLogo(size: 44, borderRadius: 12),
                    const SizedBox(height: 18),
                    Expanded(
                      child: NavigationRail(
                        backgroundColor: Colors.transparent,
                        selectedIndex: _tabIndex,
                        labelType: NavigationRailLabelType.all,
                        indicatorColor:
                            Colors.white.withValues(alpha: 0.14),
                        selectedIconTheme:
                            const IconThemeData(color: AppColors.textPrimary),
                        selectedLabelTextStyle: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                        unselectedIconTheme:
                            const IconThemeData(color: AppColors.textSecondary),
                        unselectedLabelTextStyle: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 11,
                        ),
                        onDestinationSelected: (idx) {
                          setState(() => _tabIndex = idx);
                          if (idx == 0) {
                            _homeKey.currentState?.load();
                          }
                        },
                        destinations: [
                          for (final item in navItems)
                            NavigationRailDestination(
                              icon: Icon(item.icon),
                              selectedIcon: Icon(item.activeIcon),
                              label: Text(item.label),
                            ),
                        ],
                      ),
                    ),
                    if (widget.session.isAdmin) ...[
                      IconButton(
                        tooltip: 'PT RSS 与下载',
                        onPressed: _openDownloadsScreen,
                        icon: const Icon(
                          Icons.download_for_offline_outlined,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    IconButton(
                      tooltip: '账号与服务器',
                      onPressed: _showAccountDialog,
                      icon: const Icon(
                        Icons.account_circle_outlined,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          Expanded(
            child: SafeArea(
              left: !isWide,
              child: IndexedStack(
                index: _tabIndex,
                children: pages,
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              backgroundColor: AppColors.surface,
              indicatorColor: Colors.white.withValues(alpha: 0.14),
              selectedIndex: _tabIndex,
              onDestinationSelected: (idx) {
                setState(() => _tabIndex = idx);
                if (idx == 0) {
                  _homeKey.currentState?.load();
                }
              },
              destinations: [
                for (final item in navItems)
                  NavigationDestination(
                    icon: Icon(item.icon),
                    selectedIcon: Icon(item.activeIcon, color: AppColors.textPrimary),
                    label: item.label,
                  ),
              ],
            ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 84,
          child: Text(
            label,
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}
