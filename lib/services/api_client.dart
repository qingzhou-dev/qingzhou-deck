import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';

class ApiException implements Exception {
  final int statusCode;
  final String message;

  const ApiException(this.statusCode, this.message);

  bool get isUnauthorized => statusCode == 401;
  bool get isForbidden => statusCode == 403;
  bool get isNotFound => statusCode == 404;

  @override
  String toString() {
    if (message.isNotEmpty) return message;
    return statusCode > 0 ? '请求失败（HTTP $statusCode）' : '网络请求失败';
  }
}

class DockApiClient {
  DockApiClient({
    required String baseUrl,
    this.accessToken,
    http.Client? httpClient,
    this.onUnauthorized,
  })  : _baseUrl = normalizeBaseUrl(baseUrl),
        _client = httpClient ?? http.Client();

  String _baseUrl;
  String? accessToken;
  final http.Client _client;
  final void Function()? onUnauthorized;

  String get baseUrl => _baseUrl;

  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  void configure({String? baseUrl, String? accessToken}) {
    if (baseUrl != null) {
      _baseUrl = normalizeBaseUrl(baseUrl);
    }
    this.accessToken = accessToken;
  }

  void setAccessToken(String? token) {
    accessToken = token;
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final parsed = Uri.parse('$_baseUrl$normalizedPath');
    if (query == null || query.isEmpty) return parsed;
    final cleanQuery = <String, String>{};
    for (final entry in query.entries) {
      if (entry.value.isNotEmpty) {
        cleanQuery[entry.key] = entry.value;
      }
    }
    if (cleanQuery.isEmpty) return parsed;
    return parsed.replace(queryParameters: cleanQuery);
  }

  Map<String, String> _headers({bool auth = true, bool jsonBody = false}) {
    final headers = <String, String>{
      'Accept': 'application/json',
    };
    if (jsonBody) {
      headers['Content-Type'] = 'application/json; charset=utf-8';
    }
    if (auth && accessToken != null && accessToken!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $accessToken';
    }
    return headers;
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool auth = true,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (_baseUrl.isEmpty) {
      throw const ApiException(0, '请先配置服务器地址');
    }
    final uri = _uri(path, query);
    final headers = _headers(auth: auth, jsonBody: body != null);
    final encodedBody = body != null ? jsonEncode(body) : null;

    http.Response response;
    try {
      switch (method) {
        case 'GET':
          response = await _client.get(uri, headers: headers).timeout(timeout);
          break;
        case 'POST':
          response = await _client
              .post(uri, headers: headers, body: encodedBody)
              .timeout(timeout);
          break;
        case 'PUT':
          response = await _client
              .put(uri, headers: headers, body: encodedBody)
              .timeout(timeout);
          break;
        default:
          throw ApiException(0, 'Unsupported method $method');
      }
    } on TimeoutException {
      throw const ApiException(0, '连接服务器超时，请检查网络或地址是否正确');
    } on http.ClientException catch (e) {
      throw ApiException(0, '无法连接到服务器: ${e.message}');
    } on FormatException {
      throw const ApiException(0, '服务器地址格式无效');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException(0, '网络请求失败: $e');
    }

    dynamic decoded;
    if (response.bodyBytes.isNotEmpty) {
      final text = utf8.decode(response.bodyBytes, allowMalformed: true);
      if (text.trim().isNotEmpty) {
        try {
          decoded = jsonDecode(text);
        } catch (_) {
          decoded = text;
        }
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded;
    }

    String errMsg = '请求失败 (${response.statusCode})';
    if (decoded is Map<String, dynamic> && decoded['error'] != null) {
      errMsg = decoded['error'].toString();
    } else if (decoded is String && decoded.trim().isNotEmpty) {
      errMsg = decoded.trim();
    }

    if (response.statusCode == 401 && auth) {
      onUnauthorized?.call();
    }
    throw ApiException(response.statusCode, errMsg);
  }

  /// Build image URL: `/api/v1/images/{category}/{key}?size=thumb|medium|orig`
  String imageUrl(String path, {String size = 'thumb'}) {
    if (path.isEmpty || _baseUrl.isEmpty) return '';
    final clean = path.startsWith('/') ? path.substring(1) : path;
    return '$_baseUrl/api/v1/images/$clean?size=$size';
  }

  /// Resolve a relative API URL (e.g. `/api/v1/stream/10?token=...`) to absolute URL.
  String resolveUrl(String relativeOrAbsolute) {
    if (relativeOrAbsolute.isEmpty) return '';
    if (relativeOrAbsolute.startsWith('http://') ||
        relativeOrAbsolute.startsWith('https://')) {
      return relativeOrAbsolute;
    }
    final p = relativeOrAbsolute.startsWith('/')
        ? relativeOrAbsolute
        : '/$relativeOrAbsolute';
    return '$_baseUrl$p';
  }

  String streamUrl(int sourceId, String playbackToken) {
    return '$_baseUrl/api/v1/stream/$sourceId?token=${Uri.encodeQueryComponent(playbackToken)}';
  }

  String subtitleUrl(int streamId, String playbackToken, {String? filename}) {
    final tok = Uri.encodeQueryComponent(playbackToken);
    if (filename != null && filename.isNotEmpty) {
      return '$_baseUrl/api/v1/subtitles/$streamId/${Uri.encodeComponent(filename)}?token=$tok';
    }
    return '$_baseUrl/api/v1/subtitles/$streamId?token=$tok';
  }

  // --- Health & Auth ---

  Future<bool> healthCheck() async {
    final res = await _request('GET', '/api/v1/health', auth: false);
    return res is Map<String, dynamic> && res['status'] == 'ok';
  }

  Future<bool> checkNeedsSetup() async {
    final res = await _request('GET', '/api/v1/auth/status', auth: false);
    if (res is Map<String, dynamic>) {
      return res['needs_setup'] == true;
    }
    return false;
  }

  Future<AuthSessionResponse> setupAdmin(
    String username,
    String password,
  ) async {
    final res = await _request(
      'POST',
      '/api/v1/auth/setup',
      auth: false,
      body: {'username': username, 'password': password},
    );
    return AuthSessionResponse.fromJson(
      (res as Map<String, dynamic>?) ?? const {},
    );
  }

  Future<AuthSessionResponse> login(String username, String password) async {
    final res = await _request(
      'POST',
      '/api/v1/auth/login',
      auth: false,
      body: {'username': username, 'password': password},
    );
    return AuthSessionResponse.fromJson(
      (res as Map<String, dynamic>?) ?? const {},
    );
  }

  Future<AuthMeResponse> getMe() async {
    final res = await _request('GET', '/api/v1/auth/me');
    return AuthMeResponse.fromJson(
      (res as Map<String, dynamic>?) ?? const {},
    );
  }

  // --- Libraries & Home ---

  Future<List<Library>> getLibraries() async {
    final res = await _request('GET', '/api/v1/libraries');
    if (res is! List) return const [];
    return res.whereType<Map<String, dynamic>>().map(Library.fromJson).toList();
  }

  Future<List<HomeItem>> getContinueWatching({int limit = 20}) async {
    final res = await _request(
      'GET',
      '/api/v1/home/continue-watching',
      query: {'limit': '$limit'},
    );
    if (res is! List) return const [];
    return res
        .whereType<Map<String, dynamic>>()
        .map(HomeItem.fromJson)
        .toList();
  }

  Future<List<HomeItem>> getNextUp({int limit = 20}) async {
    final res = await _request(
      'GET',
      '/api/v1/home/next-up',
      query: {'limit': '$limit'},
    );
    if (res is! List) return const [];
    return res
        .whereType<Map<String, dynamic>>()
        .map(HomeItem.fromJson)
        .toList();
  }

  Future<List<MediaItem>> getRecentItems({int limit = 20}) async {
    final res = await _request(
      'GET',
      '/api/v1/home/recent',
      query: {'limit': '$limit'},
    );
    if (res is! List) return const [];
    return res
        .whereType<Map<String, dynamic>>()
        .map(MediaItem.fromJson)
        .toList();
  }

  // --- Browse, Search & Detail ---

  Future<PaginatedItems<MediaItem>> listItems({
    int? libraryId,
    String? type,
    String? matchStatus,
    String? watchStatus,
    bool favoriteOnly = false,
    int? genreId,
    int? year,
    String? q,
    String sort = 'added',
    int limit = 48,
    int offset = 0,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      'offset': '$offset',
      if (libraryId != null && libraryId > 0) 'library_id': '$libraryId',
      if (type != null && type.isNotEmpty) 'type': type,
      if (matchStatus != null && matchStatus.isNotEmpty)
        'match_status': matchStatus,
      if (watchStatus != null && watchStatus.isNotEmpty)
        'watch_status': watchStatus,
      if (favoriteOnly) 'favorite': 'true',
      if (genreId != null && genreId > 0) 'genre_id': '$genreId',
      if (year != null && year > 0) 'year': '$year',
      if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
      if (sort.isNotEmpty) 'sort': sort,
    };
    final res = await _request('GET', '/api/v1/items', query: query);
    if (res is! Map<String, dynamic>) {
      return const PaginatedItems(items: [], total: 0);
    }
    final rawItems = res['items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map<String, dynamic>>()
            .map(MediaItem.fromJson)
            .toList()
        : <MediaItem>[];
    final total = (res['total'] as num?)?.toInt() ?? items.length;
    return PaginatedItems(items: items, total: total);
  }

  Future<ItemDetail> getItemDetail(int id) async {
    final res = await _request('GET', '/api/v1/items/$id');
    return ItemDetail.fromJson(
      (res as Map<String, dynamic>?) ?? const {},
    );
  }

  // --- Genres, Collections, Persons ---

  Future<List<Genre>> getGenres() async {
    final res = await _request('GET', '/api/v1/genres');
    if (res is! List) return const [];
    return res.whereType<Map<String, dynamic>>().map(Genre.fromJson).toList();
  }

  Future<List<CollectionModel>> getCollections() async {
    final res = await _request('GET', '/api/v1/collections');
    if (res is! List) return const [];
    return res
        .whereType<Map<String, dynamic>>()
        .map(CollectionModel.fromJson)
        .toList();
  }

  Future<CollectionDetail> getCollectionDetail(int id) async {
    final res = await _request('GET', '/api/v1/collections/$id');
    return CollectionDetail.fromJson(
      (res as Map<String, dynamic>?) ?? const {},
    );
  }

  Future<PaginatedItems<PersonSummary>> listPersons({
    String? q,
    int limit = 48,
    int offset = 0,
  }) async {
    final res = await _request(
      'GET',
      '/api/v1/persons',
      query: {
        'limit': '$limit',
        'offset': '$offset',
        if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
      },
    );
    if (res is! Map<String, dynamic>) {
      return const PaginatedItems(items: [], total: 0);
    }
    final rawItems = res['items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map<String, dynamic>>()
            .map(PersonSummary.fromJson)
            .toList()
        : <PersonSummary>[];
    final total = (res['total'] as num?)?.toInt() ?? items.length;
    return PaginatedItems(items: items, total: total);
  }

  Future<PersonDetail> getPersonDetail(int id) async {
    final res = await _request('GET', '/api/v1/persons/$id');
    return PersonDetail.fromJson(
      (res as Map<String, dynamic>?) ?? const {},
    );
  }

  // --- Playback & User State ---

  Future<PlaybackToken> issuePlaybackToken(int sourceId) async {
    final res = await _request(
      'POST',
      '/api/v1/sources/$sourceId/playback-token',
    );
    return PlaybackToken.fromJson(
      (res as Map<String, dynamic>?) ?? const {},
    );
  }

  Future<BdmvManifest> getBdmvManifest(
    int sourceId,
    String playbackToken,
  ) async {
    final res = await _request(
      'GET',
      '/api/v1/stream/$sourceId',
      query: {'token': playbackToken},
      auth: false,
    );
    return BdmvManifest.fromJson(
      (res as Map<String, dynamic>?) ?? const {},
    );
  }

  Future<UserMediaData> reportProgress({
    required int itemId,
    required int positionSec,
    required int durationSec,
  }) async {
    final res = await _request(
      'POST',
      '/api/v1/playback/progress',
      body: {
        'item_id': itemId,
        'position_sec': positionSec,
        'duration_sec': durationSec,
      },
    );
    return UserMediaData.fromJson(
      (res as Map<String, dynamic>?) ?? const {},
    );
  }

  Future<bool> setWatched(int itemId, bool watched) async {
    final res = await _request(
      'POST',
      '/api/v1/items/$itemId/watched',
      body: {'watched': watched},
    );
    if (res is Map<String, dynamic>) {
      return res['watched'] == true;
    }
    return watched;
  }

  Future<bool> setFavorite(int itemId, bool favorite) async {
    final res = await _request(
      'POST',
      '/api/v1/items/$itemId/favorite',
      body: {'favorite': favorite},
    );
    if (res is Map<String, dynamic>) {
      return res['favorite'] == true;
    }
    return favorite;
  }

  // --- Admin Downloads & PT RSS ---

  Future<DownloadsOverview> getDownloadsOverview({
    String? status,
    int limit = 60,
  }) async {
    final res = await _request(
      'GET',
      '/api/v1/admin/downloads/overview',
      query: {
        if (status != null && status.isNotEmpty) 'status': status,
        'limit': '$limit',
      },
    );
    return DownloadsOverview.fromJson(
      (res as Map<String, dynamic>?) ?? const {},
    );
  }

  Future<DownloadsOverview> syncDownloads() async {
    final res = await _request('POST', '/api/v1/admin/downloads/sync');
    return DownloadsOverview.fromJson(
      (res as Map<String, dynamic>?) ?? const {},
    );
  }

  Future<List<RssFeed>> listRssFeeds() async {
    final res = await _request('GET', '/api/v1/admin/rss/feeds');
    if (res is! List) return const [];
    return res
        .whereType<Map<String, dynamic>>()
        .map(RssFeed.fromJson)
        .toList();
  }

  Future<Map<String, dynamic>> pollRssFeed(int feedId) async {
    final res = await _request(
      'POST',
      '/api/v1/admin/rss/feeds/$feedId/poll',
      timeout: const Duration(seconds: 45),
    );
    return (res as Map<String, dynamic>?) ?? const {};
  }

  Future<DownloadJob> addManualDownload({
    required String url,
    String title = '',
    int? libraryId,
    String category = '',
    String savePath = '',
    String tags = 'qingzhou',
  }) async {
    final res = await _request(
      'POST',
      '/api/v1/admin/downloads/add',
      body: {
        'url': url,
        'title': title,
        if (libraryId != null && libraryId > 0) 'library_id': libraryId,
        'category': category,
        'save_path': savePath,
        'tags': tags,
      },
      timeout: const Duration(seconds: 30),
    );
    return DownloadJob.fromJson((res as Map<String, dynamic>?) ?? const {});
  }

  Future<void> pauseTorrents(List<String> hashes) async {
    await _request(
      'POST',
      '/api/v1/admin/downloads/torrents/pause',
      body: {'hashes': hashes},
    );
  }

  Future<void> resumeTorrents(List<String> hashes) async {
    await _request(
      'POST',
      '/api/v1/admin/downloads/torrents/resume',
      body: {'hashes': hashes},
    );
  }

  Future<void> scanDownloadJob(int jobId) async {
    await _request('POST', '/api/v1/admin/downloads/jobs/$jobId/scan');
  }
}
