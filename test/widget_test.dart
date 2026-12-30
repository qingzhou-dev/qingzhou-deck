import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qiangzhou_deck/main.dart';
import 'package:qiangzhou_deck/models/models.dart';
import 'package:qiangzhou_deck/screens/item_detail_screen.dart';
import 'package:qiangzhou_deck/services/api_client.dart';
import 'package:qiangzhou_deck/services/lan_discovery.dart';
import 'package:qiangzhou_deck/state/session_controller.dart';

void main() {
  testWidgets('Renders login screen when no saved session exists', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final session = SessionController();

    await tester.pumpWidget(QingzhouDeckApp(session: session));
    await tester.pumpAndSettle();

    expect(find.text('轻舟影院'), findsOneWidget);
    expect(find.text('服务器地址'), findsOneWidget);
    expect(find.text('登录影院'), findsOneWidget);

    await tester.tap(find.text('登录影院'));
    await tester.pump();

    expect(find.text('请输入用户名'), findsOneWidget);
    expect(find.text('请输入密码'), findsOneWidget);
  });

  testWidgets('Renders home shell and navigation rail on wide desktop viewport', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final session = _FakeAuthenticatedSession();

    await tester.pumpWidget(QingzhouDeckApp(session: session));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('首页'), findsWidgets);
    expect(find.text('媒体库'), findsWidgets);
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('继续观看'), findsOneWidget);
    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('电影库'), findsOneWidget);
    // "全部" shows only completely unwatched items; in-progress live in "继续观看"
    expect(find.text('未看影片E'), findsOneWidget);
    expect(find.text('测试电影A'), findsNothing);
    expect(find.text('测试剧集B'), findsNothing);
    expect(find.text('测试电影C'), findsNothing);
    expect(find.byIcon(Icons.check_rounded), findsNothing);

    // Tap continue watching pill and confirm in-progress items remain accessible
    await tester.tap(find.text('继续观看'));
    await tester.pumpAndSettle();
    expect(find.text('测试电影A'), findsOneWidget);
    expect(find.text('测试剧集B'), findsOneWidget);

    // Tap favorites filter pill and confirm only unwatched favorites appear
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    expect(find.text('收藏影片D'), findsOneWidget);
    expect(find.text('已看收藏F'), findsNothing);

    // Switch to Library tab and verify compact filter bar with watch_status & favorite filter
    await tester.tap(find.text('媒体库').first);
    await tester.pumpAndSettle();

    expect(find.text('全部媒体库'), findsOneWidget);
    expect(find.text('全部进度'), findsOneWidget);
    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('筛选'), findsOneWidget);
  });

  testWidgets('Home poster wall opens ItemDetailScreen directly on narrow phone', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final session = _FakeAuthenticatedSession();

    await tester.pumpWidget(QingzhouDeckApp(session: session));
    await tester.pumpAndSettle();

    expect(find.text('全部'), findsOneWidget);
    expect(find.text('未看影片E'), findsOneWidget);
    expect(find.text('测试电影A'), findsNothing);
    expect(find.text('测试电影C'), findsNothing);

    await tester.tap(find.text('未看影片E'));
    await tester.pumpAndSettle();

    expect(find.byType(ItemDetailScreen), findsOneWidget);
  });

  testWidgets('ItemDetailScreen renders without overlap on narrow mobile viewport', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final session = _FakeAuthenticatedSession();

    await tester.pumpWidget(
      MaterialApp(
        home: ItemDetailScreen(
          session: session,
          itemId: 99,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('标为已看'), findsOneWidget);
    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('立即播放'), findsOneWidget);

    // Ensure backdrop FlexibleSpaceBar, title, tags, and action buttons do not overlap vertically.
    final bannerRect = tester.getRect(find.byType(FlexibleSpaceBar));
    final titleRect = tester.getRect(
      find.text('一个非常非常长的电影标题用来测试窄屏详情页是否会出现遮挡或重叠问题').last,
    );
    final playBtnRect = tester.getRect(find.text('立即播放'));
    expect(titleRect.top, greaterThanOrEqualTo(bannerRect.bottom));
    expect(playBtnRect.top, greaterThan(titleRect.bottom));
  });

  testWidgets('LoginScreen LAN discovery button populates server URL on tap', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final session = _FakeDiscoverySession();

    await tester.pumpWidget(QingzhouDeckApp(session: session));
    await tester.pumpAndSettle();

    expect(find.text('发现局域网服务'), findsOneWidget);
    await tester.tap(find.text('发现局域网服务'));
    await tester.pumpAndSettle();

    expect(
      find.text('NAS.local · http://192.168.1.88:8090'),
      findsOneWidget,
    );
    await tester.tap(find.text('NAS.local · http://192.168.1.88:8090'));
    await tester.pumpAndSettle();

    expect(find.text('http://192.168.1.88:8090'), findsWidgets);
    expect(find.text('服务器连接正常，请输入账号密码登录'), findsOneWidget);
  });

  testWidgets('LoginScreen shows top toast on 401 and dialog on 429 lockout', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final session = _FakeAuthErrorSession();

    await tester.pumpWidget(QingzhouDeckApp(session: session));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextFormField).at(1),
      'admin',
    );
    await tester.enterText(
      find.byType(TextFormField).at(2),
      'wrong-pw',
    );

    // First attempt -> 401 triggers top toast without status code prefix
    await tester.tap(find.text('登录影院'));
    await tester.pumpAndSettle();
    expect(find.text('用户名或密码错误（还剩 4 次尝试机会）'), findsOneWidget);

    // Second attempt -> 429 triggers AlertDialog
    session.nextStatus = 429;
    await tester.tap(find.text('登录影院'));
    await tester.pumpAndSettle();
    expect(find.text('登录暂时受限'), findsOneWidget);
    expect(find.text('连续登录失败次数过多，该 IP 已被锁定 10 分钟'), findsOneWidget);
    await tester.tap(find.text('我知道了'));
    await tester.pumpAndSettle();
    expect(find.text('登录暂时受限'), findsNothing);
  });

  testWidgets('ItemDetailScreen double-tapping a source version chip triggers playback', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final session = _FakeAuthenticatedSession();
    final playedSourceIds = <int>[];

    await tester.pumpWidget(
      MaterialApp(
        home: ItemDetailScreen(
          session: session,
          itemId: 100,
          onPlaySource: (detail, source, bdmvFile, resumeSec) async {
            playedSourceIds.add(source.id);
            return false;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final secondVersionChip = find.widgetWithText(ChoiceChip, '导演剪辑版 · 1080P · H264');
    expect(secondVersionChip, findsOneWidget);

    // Single tap only selects the version and updates displayed relPath without playing.
    await tester.tap(secondVersionChip);
    await tester.pumpAndSettle();
    expect(playedSourceIds, isEmpty);
    expect(find.text('Multi.Version.2025.1080p.Directors.Cut.mkv'), findsOneWidget);

    // Wait past double-tap window, then double-tap the chip to play directly.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(secondVersionChip);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(secondVersionChip);
    await tester.pumpAndSettle();
    expect(playedSourceIds, [602]);

    // Inline "播放此版本" button also plays the currently selected version.
    await tester.tap(find.text('播放此版本'));
    await tester.pumpAndSettle();
    expect(playedSourceIds, [602, 602]);
  });
}

class _FakeAuthErrorSession extends SessionController {
  int nextStatus = 401;

  @override
  bool get initialized => true;

  @override
  bool get isRestoring => false;

  @override
  Future<void> init() async {}

  @override
  Future<bool> checkServerAndNeedsSetup(String serverUrlInput) async => false;

  @override
  Future<void> login({
    required String serverUrlInput,
    required String username,
    required String password,
    bool isSetup = false,
  }) async {
    if (nextStatus == 429) {
      throw const ApiException(429, '连续登录失败次数过多，该 IP 已被锁定 10 分钟');
    }
    throw const ApiException(401, '用户名或密码错误（还剩 4 次尝试机会）');
  }
}

class _FakeDiscoverySession extends SessionController {
  @override
  bool get initialized => true;

  @override
  bool get isRestoring => false;

  @override
  Future<void> init() async {}

  @override
  Future<List<DiscoveredServer>> discoverServers() async {
    return const [
      DiscoveredServer(
        hostname: 'NAS.local',
        url: 'http://192.168.1.88:8090',
        httpPort: 8090,
        addresses: ['192.168.1.88'],
        needsSetup: false,
      ),
    ];
  }

  @override
  Future<bool> checkServerAndNeedsSetup(String serverUrlInput) async {
    return false;
  }
}

class _FakeAuthenticatedSession extends SessionController {
  late final DockApiClient _mockApi = DockApiClient(
    baseUrl: 'http://localhost:8090',
    accessToken: 'jwt',
    httpClient: MockClient((req) async {
      if (req.url.path == '/api/v1/home/continue-watching') {
        return http.Response.bytes(
          utf8.encode(jsonEncode([
            {
              'item': {
                'id': 10,
                'library_id': 1,
                'item_type': 'movie',
                'title': '测试电影A',
                'year': 2024,
              },
              'user_data': {
                'position_sec': 400,
                'duration_sec': 1000,
                'is_watched': false,
              },
            },
            {
              'item': {
                'id': 11,
                'library_id': 1,
                'item_type': 'series',
                'title': '测试剧集B',
                'year': 2024,
              },
              'user_data': {
                'is_watched': false,
                'watched_episodes': 3,
                'total_episodes': 12,
              },
            },
          ])),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (req.url.path == '/api/v1/home/recent') {
        return http.Response.bytes(
          utf8.encode(jsonEncode([
            {
              'id': 10,
              'library_id': 1,
              'item_type': 'movie',
              'title': '测试电影A',
              'year': 2024,
              'user_data': {
                'position_sec': 400,
                'duration_sec': 1000,
                'is_watched': false,
              },
            },
            {
              'id': 11,
              'library_id': 1,
              'item_type': 'series',
              'title': '测试剧集B',
              'year': 2024,
              'user_data': {
                'is_watched': false,
                'watched_episodes': 3,
                'total_episodes': 12,
              },
            },
            {
              'id': 12,
              'library_id': 1,
              'item_type': 'movie',
              'title': '测试电影C',
              'year': 2023,
              'user_data': {
                'is_watched': true,
              },
            },
          ])),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (req.url.path == '/api/v1/items/100') {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'item': {
              'id': 100,
              'library_id': 1,
              'item_type': 'movie',
              'title': '多版本测试电影',
              'year': 2025,
            },
            'sources': [
              {
                'id': 601,
                'media_item_id': 100,
                'source_type': 'file',
                'source_role': 'main',
                'rel_path': 'Multi.Version.2025.2160p.mkv',
                'width': 3840,
                'height': 2160,
                'video_codec': 'hevc',
                'hdr_type': 'HDR10',
              },
              {
                'id': 602,
                'media_item_id': 100,
                'source_type': 'file',
                'source_role': 'main',
                'edition': '导演剪辑版',
                'rel_path': 'Multi.Version.2025.1080p.Directors.Cut.mkv',
                'width': 1920,
                'height': 1080,
                'video_codec': 'h264',
              },
            ],
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (req.url.path == '/api/v1/items/99') {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'item': {
              'id': 99,
              'library_id': 1,
              'item_type': 'movie',
              'title': '一个非常非常长的电影标题用来测试窄屏详情页是否会出现遮挡或重叠问题',
              'original_title': 'A Very Long Original Movie Title For Layout Overlap Testing',
              'tagline': '测试副标题标语在移动端的换行显示效果',
              'overview': '这是一段用于测试详情页简介展示和滚动布局的剧情介绍。',
              'year': 2025,
              'runtime_sec': 7200,
              'rating': 8.9,
            },
            'sources': [
              {
                'id': 501,
                'media_item_id': 99,
                'source_type': 'file',
                'source_role': 'main',
                'rel_path': 'Long.Title.2025.2160p.mkv',
                'width': 3840,
                'height': 2160,
                'video_codec': 'hevc',
                'hdr_type': 'Dolby Vision',
              },
            ],
            'genres': [
              {'id': 1, 'name': '科幻'},
              {'id': 2, 'name': '动作'},
              {'id': 3, 'name': '冒险'},
              {'id': 4, 'name': '悬疑'},
              {'id': 5, 'name': '惊悚'},
              {'id': 6, 'name': '剧情'},
            ],
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (req.url.path == '/api/v1/items') {
        if (req.url.queryParameters['favorite'] == 'true') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'items': [
                {
                  'id': 20,
                  'library_id': 1,
                  'item_type': 'movie',
                  'title': '收藏影片D',
                  'year': 2022,
                  'user_data': {
                    'is_favorite': true,
                    'is_watched': false,
                  },
                },
                {
                  'id': 21,
                  'library_id': 1,
                  'item_type': 'movie',
                  'title': '已看收藏F',
                  'year': 2021,
                  'user_data': {
                    'is_favorite': true,
                    'is_watched': true,
                  },
                },
              ],
              'total': 2,
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.queryParameters['watch_status'] == 'unwatched') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'items': [
                {
                  'id': 22,
                  'library_id': 1,
                  'item_type': 'movie',
                  'title': '未看影片E',
                  'year': 2025,
                  'user_data': {
                    'is_watched': false,
                  },
                },
              ],
              'total': 1,
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode({'items': [], 'total': 0})),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('[]', 200);
    }),
  );

  @override
  DockApiClient get api => _mockApi;

  @override
  bool get initialized => true;

  @override
  bool get isRestoring => false;

  @override
  bool get isAuthenticated => true;

  @override
  User? get user => const User(
        id: 1,
        username: 'alice',
        role: 'user',
        isActive: true,
      );

  @override
  List<Library> get libraries => const [
        Library(
          id: 1,
          name: '电影库',
          mediaType: 'movie',
          mountId: 1,
          rootPaths: ['/movies'],
        ),
      ];

  @override
  Future<void> init() async {}
}
