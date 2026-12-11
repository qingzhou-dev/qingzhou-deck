import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qiangzhou_deck/models/models.dart';
import 'package:qiangzhou_deck/services/api_client.dart';

http.Response _jsonResponse(Object payload, [int status = 200]) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(payload)),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

void main() {
  group('DockApiClient URL helpers', () {
    test('normalizes base URL and builds media URLs', () {
      final api = DockApiClient(baseUrl: ' 192.168.1.20:8090/ ');
      expect(api.baseUrl, 'http://192.168.1.20:8090');
      expect(
        api.imageUrl('posters/movie_27205', size: 'medium'),
        'http://192.168.1.20:8090/api/v1/images/posters/movie_27205?size=medium',
      );
      expect(
        api.streamUrl(10, 'tok123'),
        'http://192.168.1.20:8090/api/v1/stream/10?token=tok123',
      );
      expect(
        api.subtitleUrl(103, 'tok123'),
        'http://192.168.1.20:8090/api/v1/subtitles/103?token=tok123',
      );
      expect(
        api.subtitleUrl(103, 'tok123', filename: 'movie.chs.ass'),
        'http://192.168.1.20:8090/api/v1/subtitles/103/movie.chs.ass?token=tok123',
      );
      expect(
        api.resolveUrl('/api/v1/stream/11/bdmv/BDMV/STREAM/00001.m2ts?token=abc'),
        'http://192.168.1.20:8090/api/v1/stream/11/bdmv/BDMV/STREAM/00001.m2ts?token=abc',
      );
    });
  });

  group('DockApiClient endpoints', () {
    test('login, getMe, and getLibraries parse payloads and send JWT', () async {
      final client = MockClient((req) async {
        if (req.url.path == '/api/v1/auth/status') {
          return _jsonResponse({'needs_setup': false});
        }
        if (req.url.path == '/api/v1/auth/login') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          expect(body['username'], 'alice');
          expect(body['password'], 'secret123');
          return _jsonResponse({
            'access_token': 'jwt-token-xyz',
            'user': {
              'id': 2,
              'username': 'alice',
              'role': 'user',
              'is_active': true,
            },
          });
        }
        if (req.url.path == '/api/v1/auth/me') {
          expect(req.headers['Authorization'], 'Bearer jwt-token-xyz');
          return _jsonResponse({
            'user': {
              'id': 2,
              'username': 'alice',
              'role': 'user',
              'is_active': true,
            },
            'is_admin': false,
            'allowed_library_ids': [1, 3],
          });
        }
        if (req.url.path == '/api/v1/libraries') {
          return _jsonResponse([
            {
              'id': 1,
              'name': '电影库',
              'media_type': 'movie',
              'mount_id': 1,
              'root_paths': ['/movies'],
            },
            {
              'id': 3,
              'name': '番剧库',
              'media_type': 'anime',
              'mount_id': 2,
              'root_paths': ['/anime'],
            },
          ]);
        }
        return http.Response('not found', 404);
      });

      final api = DockApiClient(
        baseUrl: 'http://localhost:8090',
        httpClient: client,
      );

      expect(await api.checkNeedsSetup(), isFalse);
      final loginResp = await api.login('alice', 'secret123');
      expect(loginResp.accessToken, 'jwt-token-xyz');
      expect(loginResp.user.username, 'alice');

      api.setAccessToken(loginResp.accessToken);
      final me = await api.getMe();
      expect(me.isAdmin, isFalse);
      expect(me.allowedLibraryIds, [1, 3]);

      final libs = await api.getLibraries();
      expect(libs.length, 2);
      expect(libs[1].mediaTypeLabel, '番剧');
    });

    test('handles Go null arrays gracefully on home endpoints', () async {
      final client = MockClient((req) async {
        return http.Response('null', 200);
      });
      final api = DockApiClient(
        baseUrl: 'http://localhost:8090',
        accessToken: 'jwt',
        httpClient: client,
      );

      expect(await api.getContinueWatching(), isEmpty);
      expect(await api.getNextUp(), isEmpty);
      expect(await api.getRecentItems(), isEmpty);
      expect(await api.getGenres(), isEmpty);
      expect(await api.getCollections(), isEmpty);
    });

    test('parses getItemDetail, playback token, bdmv manifest, and progress', () async {
      final client = MockClient((req) async {
        if (req.url.path == '/api/v1/items/1') {
          return _jsonResponse({
            'item': {
              'id': 1,
              'library_id': 1,
              'item_type': 'movie',
              'title': '盗梦空间',
              'original_title': 'Inception',
              'overview': '梦境窃贼的故事',
              'year': 2010,
              'runtime_sec': 8880,
              'rating': 8.4,
              'poster_path': 'posters/movie_27205',
              'backdrop_path': 'backdrops/movie_27205',
            },
            'sources': [
              {
                'id': 10,
                'media_item_id': 1,
                'source_type': 'file',
                'source_role': 'main',
                'rel_path': 'Inception.2010/Inception.2010.2160p.mkv',
                'file_size': 25400000000,
                'container': 'matroska',
                'duration_sec': 8880,
                'width': 3840,
                'height': 2160,
                'video_codec': 'hevc',
                'hdr_type': 'Dolby Vision',
                'streams': [
                  {
                    'id': 101,
                    'stream_index': 0,
                    'stream_type': 'video',
                    'codec': 'hevc',
                    'is_external': false,
                  },
                  {
                    'id': 102,
                    'stream_index': 1,
                    'stream_type': 'audio',
                    'codec': 'truehd',
                    'language': 'eng',
                    'channels': 8,
                    'is_default': true,
                    'is_external': false,
                  },
                  {
                    'id': 103,
                    'stream_index': 2,
                    'stream_type': 'subtitle',
                    'codec': 'ass',
                    'language': 'zh-hans',
                    'title': 'chs&eng',
                    'is_external': true,
                    'rel_path': 'Inception.2010/Inception.2010.chs&eng.ass',
                  },
                ],
              },
            ],
            'genres': [
              {'id': 1, 'name': '科幻'},
            ],
            'credits': [
              {
                'id': 1,
                'media_item_id': 1,
                'person_id': 5,
                'credit_type': 'actor',
                'character_name': 'Dom Cobb',
                'person': {
                  'id': 5,
                  'tmdb_person_id': 6193,
                  'name': '莱昂纳多·迪卡普里奥',
                  'profile_path': 'persons/person_6193',
                },
              },
            ],
            'collection': {
              'id': 1,
              'tmdb_collection_id': 99,
              'name': '诺兰合集',
            },
            'user_data': {
              'user_id': 2,
              'media_item_id': 1,
              'position_sec': 120,
              'duration_sec': 8880,
              'is_watched': false,
              'is_favorite': true,
            },
          });
        }
        if (req.url.path == '/api/v1/sources/10/playback-token') {
          return _jsonResponse({
            'token': 'abc64hex',
            'expires_at': '2026-12-01T16:25:00Z',
            'stream_url': '/api/v1/stream/10?token=abc64hex',
          });
        }
        if (req.url.path == '/api/v1/stream/11') {
          return _jsonResponse({
            'source_id': 11,
            'source_type': 'bdmv',
            'rel_path': 'Avatar.2009.BDMV',
            'files': [
              {
                'rel_path': 'BDMV/index.bdmv',
                'size': 120,
                'url': '/api/v1/stream/11/bdmv/BDMV/index.bdmv?token=abc',
              },
              {
                'rel_path': 'BDMV/STREAM/00001.m2ts',
                'size': 32100000000,
                'url': '/api/v1/stream/11/bdmv/BDMV/STREAM/00001.m2ts?token=abc',
              },
            ],
          });
        }
        if (req.url.path == '/api/v1/playback/progress') {
          return _jsonResponse({
            'user_id': 2,
            'media_item_id': 1,
            'position_sec': 640,
            'duration_sec': 8880,
            'is_watched': false,
            'is_favorite': true,
          });
        }
        return http.Response('not found', 404);
      });

      final api = DockApiClient(
        baseUrl: 'http://localhost:8090',
        accessToken: 'jwt',
        httpClient: client,
      );

      final detail = await api.getItemDetail(1);
      expect(detail.item.title, '盗梦空间');
      expect(detail.primarySource?.resolutionLabel, '4K');
      expect(detail.primarySource?.externalSubtitles.length, 1);
      expect(detail.credits.first.roleDisplay, '饰 Dom Cobb');
      expect(detail.collection?.name, '诺兰合集');
      expect(detail.userData?.isFavorite, isTrue);

      final tok = await api.issuePlaybackToken(10);
      expect(tok.token, 'abc64hex');
      expect(tok.streamUrl, '/api/v1/stream/10?token=abc64hex');

      final bdmv = await api.getBdmvManifest(11, 'abc');
      expect(bdmv.videoStreams.length, 1);
      expect(bdmv.videoStreams.first.relPath, 'BDMV/STREAM/00001.m2ts');

      final ud = await api.reportProgress(
        itemId: 1,
        positionSec: 640,
        durationSec: 8880,
      );
      expect(ud.positionSec, 640);
    });

    test('401 invokes onUnauthorized callback and throws ApiException', () async {
      var unauthorizedCalled = false;
      final client = MockClient((_) async {
        return _jsonResponse({'error': 'invalid or expired token'}, 401);
      });
      final api = DockApiClient(
        baseUrl: 'http://localhost:8090',
        accessToken: 'expired',
        httpClient: client,
        onUnauthorized: () => unauthorizedCalled = true,
      );

      await expectLater(
        () => api.getLibraries(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.isUnauthorized, 'isUnauthorized', true)
              .having((e) => e.message, 'message', 'invalid or expired token')
              .having((e) => e.toString(), 'toString', 'invalid or expired token'),
        ),
      );
      expect(unauthorizedCalled, isTrue);
    });

    test('parses user_data with progress and episode counts on listItems', () async {
      final client = MockClient((req) async {
        if (req.url.path == '/api/v1/items') {
          return _jsonResponse({
            'items': [
              {
                'id': 1,
                'library_id': 1,
                'item_type': 'movie',
                'title': '星际穿越',
                'year': 2014,
                'user_data': {
                  'position_sec': 1800,
                  'duration_sec': 3600,
                  'is_watched': false,
                  'is_favorite': true,
                },
              },
              {
                'id': 2,
                'library_id': 2,
                'item_type': 'series',
                'title': '葬送的芙莉莲',
                'year': 2023,
                'user_data': {
                  'is_watched': false,
                  'watched_episodes': 5,
                  'total_episodes': 28,
                },
              },
            ],
            'total': 2,
          });
        }
        return http.Response('not found', 404);
      });

      final api = DockApiClient(
        baseUrl: 'http://localhost:8090',
        accessToken: 'jwt',
        httpClient: client,
      );

      final page = await api.listItems();
      expect(page.total, 2);
      expect(page.items[0].userData?.progressRatio, closeTo(0.5, 0.001));
      expect(page.items[0].userData?.isFavorite, isTrue);
      expect(page.items[1].userData?.watchedEpisodes, 5);
      expect(page.items[1].userData?.totalEpisodes, 28);
      expect(page.items[1].userData?.episodeProgressLabel, '5/28 集');
      expect(page.items[1].userData?.progressRatio, closeTo(5 / 28, 0.001));
    });

    test('passes watch_status and favorite query parameters in listItems', () async {
      Uri? capturedUri;
      final client = MockClient((req) async {
        capturedUri = req.url;
        return _jsonResponse({'items': [], 'total': 0});
      });

      final api = DockApiClient(
        baseUrl: 'http://localhost:8090',
        accessToken: 'jwt',
        httpClient: client,
      );

      await api.listItems(
        watchStatus: 'unwatched',
        favoriteOnly: true,
        sort: 'rating',
      );
      expect(capturedUri?.queryParameters['watch_status'], 'unwatched');
      expect(capturedUri?.queryParameters['favorite'], 'true');
      expect(capturedUri?.queryParameters['sort'], 'rating');
    });

    test('parses ISO disc manifest with .vob and .m2ts ordering', () async {
      final client = MockClient((req) async {
        expect(req.url.path, '/api/v1/stream/25');
        return _jsonResponse({
          'source_id': 25,
          'source_type': 'iso',
          'rel_path': 'Concert.iso',
          'files': [
            {
              'rel_path': 'VIDEO_TS/VIDEO_TS.IFO',
              'size': 12288,
              'url': '/api/v1/stream/25/iso/VIDEO_TS/VIDEO_TS.IFO?token=tok',
            },
            {
              'rel_path': 'VIDEO_TS/VTS_01_2.VOB',
              'size': 1073739776,
              'url': '/api/v1/stream/25/iso/VIDEO_TS/VTS_01_2.VOB?token=tok',
            },
            {
              'rel_path': 'VIDEO_TS/VTS_01_1.VOB',
              'size': 1073739776,
              'url': '/api/v1/stream/25/iso/VIDEO_TS/VTS_01_1.VOB?token=tok',
            },
          ],
        });
      });

      final api = DockApiClient(
        baseUrl: 'http://localhost:8090',
        accessToken: 'jwt',
        httpClient: client,
      );
      final manifest = await api.getBdmvManifest(25, 'tok');
      expect(manifest.sourceType, 'iso');
      expect(manifest.videoStreams.map((f) => f.relPath).toList(), [
        'VIDEO_TS/VTS_01_1.VOB',
        'VIDEO_TS/VTS_01_2.VOB',
      ]);

      final isoSource = MediaSource.fromJson({
        'id': 25,
        'media_item_id': 1,
        'mount_id': 1,
        'rel_path': 'Concert.iso',
        'source_type': 'iso',
      });
      expect(isoSource.isIso, isTrue);
      expect(isoSource.isDiscImage, isTrue);
    });

    test('parses admin downloads overview and PT RSS feeds', () async {
      final client = MockClient((req) async {
        if (req.url.path == '/api/v1/admin/downloads/overview') {
          return _jsonResponse({
            'qb_configured': true,
            'qb_error': '',
            'torrents': [
              {
                'hash': 'abc123',
                'name': 'Movie.2026.2160p',
                'size': 2147483648,
                'progress': 0.75,
                'dlspeed': 1048576,
                'upspeed': 0,
                'eta': 1024,
                'state': 'downloading',
                'category': 'movies',
                'tags': 'qingzhou',
                'save_path': '/downloads/movies',
                'job_id': 9,
                'library_id': 2,
                'job_status': 'downloading',
              }
            ],
            'jobs': [
              {
                'id': 9,
                'feed_id': 1,
                'library_id': 2,
                'title': 'Movie.2026.2160p',
                'torrent_hash': 'abc123',
                'total_size': 2147483648,
                'progress': 0.75,
                'status': 'downloading',
              }
            ],
            'total_jobs': 1,
          });
        }
        if (req.url.path == '/api/v1/admin/rss/feeds') {
          return _jsonResponse([
            {
              'id': 1,
              'name': 'PT Bookmarks',
              'enabled': true,
              'library_id': 2,
              'qb_category': 'movies',
              'qb_tags': 'qingzhou',
              'poll_interval_min': 5,
              'last_error': '',
            }
          ]);
        }
        return _jsonResponse({}, 404);
      });

      final api = DockApiClient(
        baseUrl: 'http://localhost:8090',
        accessToken: 'jwt',
        httpClient: client,
      );
      final ov = await api.getDownloadsOverview();
      expect(ov.qbConfigured, isTrue);
      expect(ov.torrents, hasLength(1));
      expect(ov.torrents.first.progress, 0.75);
      expect(ov.torrents.first.isSeeding, isFalse);
      expect(ov.torrents.first.jobId, 9);
      expect(ov.jobs.first.status, 'downloading');

      final seedingTorrent = LiveTorrent.fromJson({
        'hash': 'def456',
        'name': 'Seed.2026',
        'progress': 1.0,
        'state': 'stalledUP',
      });
      expect(seedingTorrent.isSeeding, isTrue);

      final partialWithoutDuration = UserMediaData.fromJson({
        'user_id': 1,
        'media_item_id': 9,
        'position_sec': 45,
        'duration_sec': 0,
        'is_watched': false,
      });
      expect(partialWithoutDuration.hasPartialProgress, isTrue);

      final feeds = await api.listRssFeeds();
      expect(feeds, hasLength(1));
      expect(feeds.first.name, 'PT Bookmarks');
      expect(feeds.first.libraryId, 2);
    });
  });
}
