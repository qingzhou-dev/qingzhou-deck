import 'dart:convert';

int _asInt(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

int? _asNullableInt(dynamic v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}

double _asDouble(dynamic v, [double fallback = 0.0]) {
  if (v is double) return v;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? fallback;
  return fallback;
}

bool _asBool(dynamic v, [bool fallback = false]) {
  if (v is bool) return v;
  if (v is int) return v != 0;
  return fallback;
}

String _asString(dynamic v, [String fallback = '']) {
  if (v == null) return fallback;
  return v.toString();
}

DateTime? _asDateTime(dynamic v) {
  if (v == null) return null;
  if (v is String && v.isNotEmpty) {
    return DateTime.tryParse(v);
  }
  return null;
}

List<T> _parseList<T>(dynamic v, T Function(Map<String, dynamic>) fromJson) {
  if (v is! List) return const [];
  return v
      .whereType<Map<String, dynamic>>()
      .map(fromJson)
      .toList(growable: false);
}

class User {
  final int id;
  final String username;
  final String role;
  final bool isActive;

  const User({
    required this.id,
    required this.username,
    required this.role,
    required this.isActive,
  });

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: _asInt(json['id']),
      username: _asString(json['username']),
      role: _asString(json['role'], 'user'),
      isActive: _asBool(json['is_active'], true),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'role': role,
        'is_active': isActive,
      };
}

class AuthSessionResponse {
  final String accessToken;
  final User user;

  const AuthSessionResponse({
    required this.accessToken,
    required this.user,
  });

  factory AuthSessionResponse.fromJson(Map<String, dynamic> json) {
    return AuthSessionResponse(
      accessToken: _asString(json['access_token']),
      user: User.fromJson(
        (json['user'] as Map<String, dynamic>?) ?? const {},
      ),
    );
  }
}

class AuthMeResponse {
  final User user;
  final bool isAdmin;
  final List<int> allowedLibraryIds;

  const AuthMeResponse({
    required this.user,
    required this.isAdmin,
    required this.allowedLibraryIds,
  });

  factory AuthMeResponse.fromJson(Map<String, dynamic> json) {
    final rawIds = json['allowed_library_ids'];
    final ids = rawIds is List
        ? rawIds.map((e) => _asInt(e)).toList(growable: false)
        : const <int>[];
    return AuthMeResponse(
      user: User.fromJson(
        (json['user'] as Map<String, dynamic>?) ?? const {},
      ),
      isAdmin: _asBool(json['is_admin']),
      allowedLibraryIds: ids,
    );
  }
}

class Library {
  final int id;
  final String name;
  final String mediaType;
  final int mountId;
  final List<String> rootPaths;
  final DateTime? lastScannedAt;

  const Library({
    required this.id,
    required this.name,
    required this.mediaType,
    required this.mountId,
    required this.rootPaths,
    this.lastScannedAt,
  });

  String get mediaTypeLabel {
    switch (mediaType) {
      case 'movie':
        return '电影';
      case 'tv':
        return '剧集';
      case 'anime':
        return '番剧';
      case 'mixed':
        return '混合';
      default:
        return mediaType;
    }
  }

  factory Library.fromJson(Map<String, dynamic> json) {
    final rawRoots = json['root_paths'];
    final roots = rawRoots is List
        ? rawRoots.map((e) => e.toString()).toList(growable: false)
        : const <String>[];
    return Library(
      id: _asInt(json['id']),
      name: _asString(json['name']),
      mediaType: _asString(json['media_type'], 'movie'),
      mountId: _asInt(json['mount_id']),
      rootPaths: roots,
      lastScannedAt: _asDateTime(json['last_scanned_at']),
    );
  }
}

class MediaItem {
  final int id;
  final int libraryId;
  final String itemType; // movie | series | season | episode
  final int? parentId;
  final int seasonNumber;
  final int episodeNumber;
  final String title;
  final String originalTitle;
  final String sortTitle;
  final String overview;
  final String tagline;
  final String releaseDate;
  final int year;
  final int runtimeSec;
  final double rating;
  final int? tmdbId;
  final String imdbId;
  final String posterPath;
  final String backdropPath;
  final String matchStatus;
  final UserMediaData? userData;

  const MediaItem({
    required this.id,
    required this.libraryId,
    required this.itemType,
    this.parentId,
    required this.seasonNumber,
    required this.episodeNumber,
    required this.title,
    required this.originalTitle,
    required this.sortTitle,
    required this.overview,
    required this.tagline,
    required this.releaseDate,
    required this.year,
    required this.runtimeSec,
    required this.rating,
    this.tmdbId,
    required this.imdbId,
    required this.posterPath,
    required this.backdropPath,
    required this.matchStatus,
    this.userData,
  });

  bool get isMovie => itemType == 'movie';
  bool get isSeries => itemType == 'series';
  bool get isSeason => itemType == 'season';
  bool get isEpisode => itemType == 'episode';

  String get episodeCode {
    final s = seasonNumber.toString().padLeft(2, '0');
    final e = episodeNumber.toString().padLeft(2, '0');
    return 'S${s}E$e';
  }

  String get itemTypeLabel {
    switch (itemType) {
      case 'movie':
        return '电影';
      case 'series':
        return '剧集';
      case 'season':
        return '季';
      case 'episode':
        return '单集';
      default:
        return itemType;
    }
  }

  MediaItem copyWith({
    UserMediaData? userData,
  }) {
    return MediaItem(
      id: id,
      libraryId: libraryId,
      itemType: itemType,
      parentId: parentId,
      seasonNumber: seasonNumber,
      episodeNumber: episodeNumber,
      title: title,
      originalTitle: originalTitle,
      sortTitle: sortTitle,
      overview: overview,
      tagline: tagline,
      releaseDate: releaseDate,
      year: year,
      runtimeSec: runtimeSec,
      rating: rating,
      tmdbId: tmdbId,
      imdbId: imdbId,
      posterPath: posterPath,
      backdropPath: backdropPath,
      matchStatus: matchStatus,
      userData: userData ?? this.userData,
    );
  }

  factory MediaItem.fromJson(Map<String, dynamic> json) {
    return MediaItem(
      id: _asInt(json['id']),
      libraryId: _asInt(json['library_id']),
      itemType: _asString(json['item_type'], 'movie'),
      parentId: _asNullableInt(json['parent_id']),
      seasonNumber: _asInt(json['season_number']),
      episodeNumber: _asInt(json['episode_number']),
      title: _asString(json['title']),
      originalTitle: _asString(json['original_title']),
      sortTitle: _asString(json['sort_title']),
      overview: _asString(json['overview']),
      tagline: _asString(json['tagline']),
      releaseDate: _asString(json['release_date']),
      year: _asInt(json['year']),
      runtimeSec: _asInt(json['runtime_sec']),
      rating: _asDouble(json['rating']),
      tmdbId: _asNullableInt(json['tmdb_id']),
      imdbId: _asString(json['imdb_id']),
      posterPath: _asString(json['poster_path']),
      backdropPath: _asString(json['backdrop_path']),
      matchStatus: _asString(json['match_status']),
      userData: json['user_data'] is Map<String, dynamic>
          ? UserMediaData.fromJson(json['user_data'] as Map<String, dynamic>)
          : null,
    );
  }
}

class BdmvFile {
  final String relPath;
  final int size;
  final String url;

  const BdmvFile({
    required this.relPath,
    required this.size,
    required this.url,
  });

  bool get isM2ts => relPath.toLowerCase().endsWith('.m2ts');
  bool get isVob => relPath.toLowerCase().endsWith('.vob');
  bool get isMpls => relPath.toLowerCase().endsWith('.mpls');

  bool get isPlayableDiscVideo {
    final lower = relPath.toLowerCase();
    return lower.endsWith('.m2ts') ||
        lower.endsWith('.vob') ||
        lower.endsWith('.ts') ||
        lower.endsWith('.mkv') ||
        lower.endsWith('.mp4') ||
        lower.endsWith('.m4v') ||
        lower.endsWith('.mpg') ||
        lower.endsWith('.mpeg') ||
        lower.endsWith('.avi') ||
        lower.endsWith('.mov');
  }

  factory BdmvFile.fromJson(Map<String, dynamic> json) {
    return BdmvFile(
      relPath: _asString(json['rel_path']),
      size: _asInt(json['size']),
      url: _asString(json['url']),
    );
  }
}

class BdmvManifest {
  final int sourceId;
  final String sourceType;
  final String relPath;
  final List<BdmvFile> files;

  const BdmvManifest({
    required this.sourceId,
    required this.sourceType,
    required this.relPath,
    required this.files,
  });

  List<BdmvFile> get videoStreams {
    final streams = files.where((f) => f.isPlayableDiscVideo).toList();
    streams.sort((a, b) {
      final cmp = b.size.compareTo(a.size);
      return cmp != 0 ? cmp : a.relPath.compareTo(b.relPath);
    });
    return streams;
  }

  factory BdmvManifest.fromJson(Map<String, dynamic> json) {
    return BdmvManifest(
      sourceId: _asInt(json['source_id']),
      sourceType: _asString(json['source_type'], 'bdmv'),
      relPath: _asString(json['rel_path']),
      files: _parseList(json['files'], BdmvFile.fromJson),
    );
  }
}

class MediaStream {
  final int id;
  final int sourceId;
  final int streamIndex;
  final String streamType; // video | audio | subtitle
  final String codec;
  final String language;
  final String title;
  final int channels;
  final bool isDefault;
  final bool isExternal;
  final String relPath;

  const MediaStream({
    required this.id,
    required this.sourceId,
    required this.streamIndex,
    required this.streamType,
    required this.codec,
    required this.language,
    required this.title,
    required this.channels,
    required this.isDefault,
    required this.isExternal,
    required this.relPath,
  });

  String get fileName {
    final normalized = relPath.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }

  String get displayLabel {
    final parts = <String>[];
    if (title.isNotEmpty) parts.add(title);
    if (language.isNotEmpty) parts.add(language.toUpperCase());
    if (codec.isNotEmpty) parts.add(codec.toUpperCase());
    if (streamType == 'audio' && channels > 0) {
      parts.add('${channels}ch');
    }
    if (isExternal) parts.add('外挂');
    if (parts.isEmpty) return '轨道 #$streamIndex';
    return parts.join(' · ');
  }

  factory MediaStream.fromJson(Map<String, dynamic> json) {
    return MediaStream(
      id: _asInt(json['id']),
      sourceId: _asInt(json['source_id']),
      streamIndex: _asInt(json['stream_index']),
      streamType: _asString(json['stream_type']),
      codec: _asString(json['codec']),
      language: _asString(json['language']),
      title: _asString(json['title']),
      channels: _asInt(json['channels']),
      isDefault: _asBool(json['is_default']),
      isExternal: _asBool(json['is_external']),
      relPath: _asString(json['rel_path']),
    );
  }
}

class MediaSource {
  final int id;
  final int mediaItemId;
  final int mountId;
  final String relPath;
  final String sourceType; // file | bdmv | iso
  final String sourceRole; // main | extra | sample | trailer
  final String edition;
  final int fileSize;
  final String container;
  final int durationSec;
  final int bitrate;
  final int width;
  final int height;
  final String videoCodec;
  final String hdrType;
  final List<BdmvFile> bdmvFiles;
  final bool isMissing;
  final List<MediaStream> streams;

  const MediaSource({
    required this.id,
    required this.mediaItemId,
    required this.mountId,
    required this.relPath,
    required this.sourceType,
    required this.sourceRole,
    required this.edition,
    required this.fileSize,
    required this.container,
    required this.durationSec,
    required this.bitrate,
    required this.width,
    required this.height,
    required this.videoCodec,
    required this.hdrType,
    required this.bdmvFiles,
    required this.isMissing,
    required this.streams,
  });

  bool get isBdmv => sourceType == 'bdmv';
  bool get isIso => sourceType == 'iso';
  bool get isDiscImage => isBdmv || isIso;

  String get resolutionLabel {
    if (width >= 3800 || height >= 2000) return '4K';
    if (width >= 1900 || height >= 1000) return '1080P';
    if (width >= 1200 || height >= 700) return '720P';
    if (height > 0) return '${height}P';
    return '';
  }

  String get fileName {
    final normalized = relPath.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }

  String get displayTitle {
    final parts = <String>[];
    if (edition.isNotEmpty) {
      parts.add(edition);
    } else if (sourceRole != 'main' && sourceRole.isNotEmpty) {
      parts.add(roleLabel);
    }
    if (resolutionLabel.isNotEmpty) parts.add(resolutionLabel);
    if (hdrType.isNotEmpty) parts.add(hdrType);
    if (videoCodec.isNotEmpty) parts.add(videoCodec.toUpperCase());
    if (isBdmv) parts.add('BDMV原盘');
    if (isIso) parts.add('ISO镜像');
    if (parts.isEmpty) return fileName.isNotEmpty ? fileName : '片源 #$id';
    return parts.join(' · ');
  }

  String get roleLabel {
    switch (sourceRole) {
      case 'main':
        return '正片';
      case 'extra':
        return '花絮';
      case 'sample':
        return '样片';
      case 'trailer':
        return '预告片';
      default:
        return sourceRole;
    }
  }

  List<MediaStream> get externalSubtitles => streams
      .where((s) => s.streamType == 'subtitle' && s.isExternal)
      .toList(growable: false);

  List<MediaStream> get audioStreams =>
      streams.where((s) => s.streamType == 'audio').toList(growable: false);

  List<MediaStream> get subtitleStreams =>
      streams.where((s) => s.streamType == 'subtitle').toList(growable: false);

  factory MediaSource.fromJson(Map<String, dynamic> json) {
    return MediaSource(
      id: _asInt(json['id']),
      mediaItemId: _asInt(json['media_item_id']),
      mountId: _asInt(json['mount_id']),
      relPath: _asString(json['rel_path']),
      sourceType: _asString(json['source_type'], 'file'),
      sourceRole: _asString(json['source_role'], 'main'),
      edition: _asString(json['edition']),
      fileSize: _asInt(json['file_size']),
      container: _asString(json['container']),
      durationSec: _asInt(json['duration_sec']),
      bitrate: _asInt(json['bitrate']),
      width: _asInt(json['width']),
      height: _asInt(json['height']),
      videoCodec: _asString(json['video_codec']),
      hdrType: _asString(json['hdr_type']),
      bdmvFiles: _parseList(json['bdmv_files'], BdmvFile.fromJson),
      isMissing: _asBool(json['is_missing']),
      streams: _parseList(json['streams'], MediaStream.fromJson),
    );
  }
}

class Genre {
  final int id;
  final int? tmdbGenreId;
  final String name;

  const Genre({
    required this.id,
    this.tmdbGenreId,
    required this.name,
  });

  factory Genre.fromJson(Map<String, dynamic> json) {
    return Genre(
      id: _asInt(json['id']),
      tmdbGenreId: _asNullableInt(json['tmdb_genre_id']),
      name: _asString(json['name']),
    );
  }
}

class Person {
  final int id;
  final int tmdbPersonId;
  final String name;
  final String originalName;
  final String profilePath;
  final String biography;
  final String birthday;
  final String placeOfBirth;

  const Person({
    required this.id,
    required this.tmdbPersonId,
    required this.name,
    required this.originalName,
    required this.profilePath,
    required this.biography,
    required this.birthday,
    required this.placeOfBirth,
  });

  factory Person.fromJson(Map<String, dynamic> json) {
    return Person(
      id: _asInt(json['id']),
      tmdbPersonId: _asInt(json['tmdb_person_id']),
      name: _asString(json['name']),
      originalName: _asString(json['original_name']),
      profilePath: _asString(json['profile_path']),
      biography: _asString(json['biography']),
      birthday: _asString(json['birthday']),
      placeOfBirth: _asString(json['place_of_birth']),
    );
  }
}

class PersonSummary {
  final Person person;
  final int mediaCount;

  const PersonSummary({
    required this.person,
    required this.mediaCount,
  });

  factory PersonSummary.fromJson(Map<String, dynamic> json) {
    return PersonSummary(
      person: Person.fromJson(json),
      mediaCount: _asInt(json['media_count']),
    );
  }
}

class MediaCredit {
  final int id;
  final int mediaItemId;
  final int personId;
  final String creditType; // actor | director | writer
  final String characterName;
  final int sortOrder;
  final Person? person;

  const MediaCredit({
    required this.id,
    required this.mediaItemId,
    required this.personId,
    required this.creditType,
    required this.characterName,
    required this.sortOrder,
    this.person,
  });

  String get roleDisplay {
    if (creditType == 'director') return '导演';
    if (creditType == 'writer') return '编剧';
    if (characterName.isNotEmpty) return '饰 $characterName';
    return '演员';
  }

  factory MediaCredit.fromJson(Map<String, dynamic> json) {
    final personJson = json['person'];
    return MediaCredit(
      id: _asInt(json['id']),
      mediaItemId: _asInt(json['media_item_id']),
      personId: _asInt(json['person_id']),
      creditType: _asString(json['credit_type'], 'actor'),
      characterName: _asString(json['character_name']),
      sortOrder: _asInt(json['sort_order']),
      person: personJson is Map<String, dynamic>
          ? Person.fromJson(personJson)
          : null,
    );
  }
}

class CollectionModel {
  final int id;
  final int tmdbCollectionId;
  final String name;
  final String overview;
  final String posterPath;
  final String backdropPath;

  const CollectionModel({
    required this.id,
    required this.tmdbCollectionId,
    required this.name,
    required this.overview,
    required this.posterPath,
    required this.backdropPath,
  });

  factory CollectionModel.fromJson(Map<String, dynamic> json) {
    return CollectionModel(
      id: _asInt(json['id']),
      tmdbCollectionId: _asInt(json['tmdb_collection_id']),
      name: _asString(json['name']),
      overview: _asString(json['overview']),
      posterPath: _asString(json['poster_path']),
      backdropPath: _asString(json['backdrop_path']),
    );
  }
}

class UserMediaData {
  final int userId;
  final int mediaItemId;
  final int positionSec;
  final int durationSec;
  final bool isWatched;
  final int watchCount;
  final bool isFavorite;
  final int watchedEpisodes;
  final int totalEpisodes;
  final DateTime? lastPlayedAt;

  const UserMediaData({
    this.userId = 0,
    this.mediaItemId = 0,
    this.positionSec = 0,
    this.durationSec = 0,
    this.isWatched = false,
    this.watchCount = 0,
    this.isFavorite = false,
    this.watchedEpisodes = 0,
    this.totalEpisodes = 0,
    this.lastPlayedAt,
  });

  double get progressRatio {
    if (isWatched) return 1.0;
    if (durationSec > 0 && positionSec > 0) {
      return (positionSec / durationSec).clamp(0.0, 1.0);
    }
    if (totalEpisodes > 0 && watchedEpisodes > 0) {
      return (watchedEpisodes / totalEpisodes).clamp(0.0, 1.0);
    }
    return 0.0;
  }

  bool get hasPartialProgress =>
      !isWatched && (progressRatio > 0 || positionSec > 0 || watchedEpisodes > 0);

  String get episodeProgressLabel =>
      totalEpisodes > 0 ? '$watchedEpisodes/$totalEpisodes 集' : '';

  UserMediaData copyWith({
    int? positionSec,
    int? durationSec,
    bool? isWatched,
    int? watchCount,
    bool? isFavorite,
    int? watchedEpisodes,
    int? totalEpisodes,
    DateTime? lastPlayedAt,
  }) {
    return UserMediaData(
      userId: userId,
      mediaItemId: mediaItemId,
      positionSec: positionSec ?? this.positionSec,
      durationSec: durationSec ?? this.durationSec,
      isWatched: isWatched ?? this.isWatched,
      watchCount: watchCount ?? this.watchCount,
      isFavorite: isFavorite ?? this.isFavorite,
      watchedEpisodes: watchedEpisodes ?? this.watchedEpisodes,
      totalEpisodes: totalEpisodes ?? this.totalEpisodes,
      lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
    );
  }

  factory UserMediaData.fromJson(Map<String, dynamic> json) {
    return UserMediaData(
      userId: _asInt(json['user_id']),
      mediaItemId: _asInt(json['media_item_id']),
      positionSec: _asInt(json['position_sec']),
      durationSec: _asInt(json['duration_sec']),
      isWatched: _asBool(json['is_watched']),
      watchCount: _asInt(json['watch_count']),
      isFavorite: _asBool(json['is_favorite']),
      watchedEpisodes: _asInt(json['watched_episodes']),
      totalEpisodes: _asInt(json['total_episodes']),
      lastPlayedAt: _asDateTime(json['last_played_at']),
    );
  }
}

class HomeItem {
  final MediaItem item;
  final MediaItem? series;
  final UserMediaData userData;

  const HomeItem({
    required this.item,
    this.series,
    required this.userData,
  });

  String get displayTitle {
    if (item.isEpisode && series != null && series!.title.isNotEmpty) {
      return series!.title;
    }
    return item.title;
  }

  String get displaySubtitle {
    if (item.isEpisode) {
      return item.title.isNotEmpty
          ? '${item.episodeCode} · ${item.title}'
          : item.episodeCode;
    }
    return item.year > 0 ? '${item.year}' : '';
  }

  String get preferredPosterPath {
    if (item.posterPath.isNotEmpty) return item.posterPath;
    if (series != null && series!.posterPath.isNotEmpty) {
      return series!.posterPath;
    }
    return '';
  }

  String get preferredBackdropPath {
    if (item.backdropPath.isNotEmpty) return item.backdropPath;
    if (series != null && series!.backdropPath.isNotEmpty) {
      return series!.backdropPath;
    }
    return preferredPosterPath;
  }

  factory HomeItem.fromJson(Map<String, dynamic> json) {
    final seriesJson = json['series'];
    final udJson = json['user_data'];
    return HomeItem(
      item: MediaItem.fromJson(
        (json['item'] as Map<String, dynamic>?) ?? const {},
      ),
      series: seriesJson is Map<String, dynamic>
          ? MediaItem.fromJson(seriesJson)
          : null,
      userData: udJson is Map<String, dynamic>
          ? UserMediaData.fromJson(udJson)
          : const UserMediaData(),
    );
  }
}

class ItemDetail {
  final MediaItem item;
  final List<MediaSource> sources;
  final List<MediaItem> children;
  final List<Genre> genres;
  final List<MediaCredit> credits;
  final CollectionModel? collection;
  final UserMediaData? userData;

  const ItemDetail({
    required this.item,
    required this.sources,
    required this.children,
    required this.genres,
    required this.credits,
    this.collection,
    this.userData,
  });

  List<MediaSource> get playableSources {
    final active = sources.where((s) => !s.isMissing).toList();
    if (active.isNotEmpty) return active;
    return sources;
  }

  MediaSource? get primarySource {
    final list = playableSources;
    if (list.isEmpty) return null;
    for (final s in list) {
      if (s.sourceRole == 'main') return s;
    }
    return list.first;
  }

  ItemDetail copyWith({UserMediaData? userData}) {
    return ItemDetail(
      item: item,
      sources: sources,
      children: children,
      genres: genres,
      credits: credits,
      collection: collection,
      userData: userData ?? this.userData,
    );
  }

  factory ItemDetail.fromJson(Map<String, dynamic> json) {
    final colJson = json['collection'];
    final udJson = json['user_data'];
    return ItemDetail(
      item: MediaItem.fromJson(
        (json['item'] as Map<String, dynamic>?) ?? const {},
      ),
      sources: _parseList(json['sources'], MediaSource.fromJson),
      children: _parseList(json['children'], MediaItem.fromJson),
      genres: _parseList(json['genres'], Genre.fromJson),
      credits: _parseList(json['credits'], MediaCredit.fromJson),
      collection: colJson is Map<String, dynamic>
          ? CollectionModel.fromJson(colJson)
          : null,
      userData: udJson is Map<String, dynamic>
          ? UserMediaData.fromJson(udJson)
          : null,
    );
  }
}

class CollectionDetail {
  final CollectionModel collection;
  final List<MediaItem> items;

  const CollectionDetail({
    required this.collection,
    required this.items,
  });

  factory CollectionDetail.fromJson(Map<String, dynamic> json) {
    return CollectionDetail(
      collection: CollectionModel.fromJson(
        (json['collection'] as Map<String, dynamic>?) ?? const {},
      ),
      items: _parseList(json['items'], MediaItem.fromJson),
    );
  }
}

class PersonDetail {
  final Person person;
  final List<MediaItem> items;

  const PersonDetail({
    required this.person,
    required this.items,
  });

  factory PersonDetail.fromJson(Map<String, dynamic> json) {
    return PersonDetail(
      person: Person.fromJson(
        (json['person'] as Map<String, dynamic>?) ?? const {},
      ),
      items: _parseList(json['items'], MediaItem.fromJson),
    );
  }
}

class PaginatedItems<T> {
  final List<T> items;
  final int total;

  const PaginatedItems({
    required this.items,
    required this.total,
  });
}

class PlaybackToken {
  final String token;
  final DateTime? expiresAt;
  final String streamUrl;

  const PlaybackToken({
    required this.token,
    this.expiresAt,
    required this.streamUrl,
  });

  factory PlaybackToken.fromJson(Map<String, dynamic> json) {
    return PlaybackToken(
      token: _asString(json['token']),
      expiresAt: _asDateTime(json['expires_at']),
      streamUrl: _asString(json['stream_url']),
    );
  }
}

class RssFeed {
  final int id;
  final String name;
  final bool enabled;
  final int? libraryId;
  final String qbCategory;
  final String qbTags;
  final int pollIntervalMin;
  final DateTime? lastPolledAt;
  final String lastError;

  const RssFeed({
    required this.id,
    required this.name,
    required this.enabled,
    this.libraryId,
    required this.qbCategory,
    required this.qbTags,
    required this.pollIntervalMin,
    this.lastPolledAt,
    required this.lastError,
  });

  factory RssFeed.fromJson(Map<String, dynamic> json) {
    return RssFeed(
      id: _asInt(json['id']),
      name: _asString(json['name']),
      enabled: _asBool(json['enabled']),
      libraryId: _asNullableInt(json['library_id']),
      qbCategory: _asString(json['qb_category']),
      qbTags: _asString(json['qb_tags']),
      pollIntervalMin: _asInt(json['poll_interval_min'], 5),
      lastPolledAt: _asDateTime(json['last_polled_at']),
      lastError: _asString(json['last_error']),
    );
  }
}

class DownloadJob {
  final int id;
  final int? feedId;
  final int? libraryId;
  final String title;
  final String torrentHash;
  final String qbCategory;
  final int totalSize;
  final double progress;
  final int dlSpeed;
  final int upSpeed;
  final int etaSec;
  final String qbState;
  final String status;
  final String errorMessage;
  final int? scanTaskId;
  final DateTime? createdAt;

  const DownloadJob({
    required this.id,
    this.feedId,
    this.libraryId,
    required this.title,
    required this.torrentHash,
    required this.qbCategory,
    required this.totalSize,
    required this.progress,
    required this.dlSpeed,
    required this.upSpeed,
    required this.etaSec,
    required this.qbState,
    required this.status,
    required this.errorMessage,
    this.scanTaskId,
    this.createdAt,
  });

  factory DownloadJob.fromJson(Map<String, dynamic> json) {
    return DownloadJob(
      id: _asInt(json['id']),
      feedId: _asNullableInt(json['feed_id']),
      libraryId: _asNullableInt(json['library_id']),
      title: _asString(json['title']),
      torrentHash: _asString(json['torrent_hash']),
      qbCategory: _asString(json['qb_category']),
      totalSize: _asInt(json['total_size']),
      progress: _asDouble(json['progress']),
      dlSpeed: _asInt(json['dl_speed']),
      upSpeed: _asInt(json['up_speed']),
      etaSec: _asInt(json['eta_sec']),
      qbState: _asString(json['qb_state']),
      status: _asString(json['status']),
      errorMessage: _asString(json['error_message']),
      scanTaskId: _asNullableInt(json['scan_task_id']),
      createdAt: _asDateTime(json['created_at']),
    );
  }
}

class LiveTorrent {
  final String hash;
  final String name;
  final int size;
  final double progress;
  final int dlSpeed;
  final int upSpeed;
  final int eta;
  final String state;
  final String category;
  final String tags;
  final String savePath;
  final int? jobId;
  final int? libraryId;
  final String jobStatus;
  final int? scanTaskId;

  const LiveTorrent({
    required this.hash,
    required this.name,
    required this.size,
    required this.progress,
    required this.dlSpeed,
    required this.upSpeed,
    required this.eta,
    required this.state,
    required this.category,
    required this.tags,
    required this.savePath,
    this.jobId,
    this.libraryId,
    required this.jobStatus,
    this.scanTaskId,
  });

  bool get isPaused =>
      state == 'pausedDL' ||
      state == 'stoppedDL' ||
      state == 'pausedUP' ||
      state == 'stoppedUP';

  bool get isCompleted => progress >= 0.9999;

  bool get isSeeding {
    const seedingStates = {
      'uploading',
      'stalledUP',
      'queuedUP',
      'pausedUP',
      'stoppedUP',
      'forcedUP',
      'checkingUP',
    };
    return seedingStates.contains(state) && isCompleted;
  }

  factory LiveTorrent.fromJson(Map<String, dynamic> json) {
    return LiveTorrent(
      hash: _asString(json['hash']),
      name: _asString(json['name']),
      size: _asInt(json['size']),
      progress: _asDouble(json['progress']),
      dlSpeed: _asInt(json['dlspeed']),
      upSpeed: _asInt(json['upspeed']),
      eta: _asInt(json['eta']),
      state: _asString(json['state']),
      category: _asString(json['category']),
      tags: _asString(json['tags']),
      savePath: _asString(json['save_path']),
      jobId: _asNullableInt(json['job_id']),
      libraryId: _asNullableInt(json['library_id']),
      jobStatus: _asString(json['job_status']),
      scanTaskId: _asNullableInt(json['scan_task_id']),
    );
  }
}

class DownloadsOverview {
  final bool qbConfigured;
  final String qbError;
  final List<LiveTorrent> torrents;
  final List<DownloadJob> jobs;
  final int totalJobs;

  const DownloadsOverview({
    required this.qbConfigured,
    required this.qbError,
    required this.torrents,
    required this.jobs,
    required this.totalJobs,
  });

  factory DownloadsOverview.fromJson(Map<String, dynamic> json) {
    return DownloadsOverview(
      qbConfigured: _asBool(json['qb_configured']),
      qbError: _asString(json['qb_error']),
      torrents: _parseList(json['torrents'], LiveTorrent.fromJson),
      jobs: _parseList(json['jobs'], DownloadJob.fromJson),
      totalJobs: _asInt(json['total_jobs']),
    );
  }
}

String formatDurationSec(int seconds) {
  if (seconds <= 0) return '00:00';
  final d = Duration(seconds: seconds);
  final hours = d.inHours;
  final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:$mins:$secs';
  }
  return '$mins:$secs';
}

String formatRuntimeMinutes(int seconds) {
  if (seconds <= 0) return '';
  final mins = (seconds / 60).round();
  if (mins >= 60) {
    final h = mins ~/ 60;
    final m = mins % 60;
    return m > 0 ? '$h小时$m分钟' : '$h小时';
  }
  return '$mins分钟';
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  double size = bytes.toDouble();
  int idx = 0;
  while (size >= 1024 && idx < units.length - 1) {
    size /= 1024;
    idx++;
  }
  return '${size.toStringAsFixed(idx >= 2 ? 2 : 0)} ${units[idx]}';
}

String prettyJsonEncode(Object value) => jsonEncode(value);
