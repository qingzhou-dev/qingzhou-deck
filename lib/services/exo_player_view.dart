import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

bool isAndroidExoSupported() =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class ExoTrack {
  const ExoTrack({
    required this.groupIndex,
    required this.trackIndex,
    required this.id,
    required this.label,
    required this.language,
    required this.codecs,
    required this.channels,
    required this.selected,
    required this.isBitmap,
  });

  final int groupIndex;
  final int trackIndex;
  final String id;
  final String label;
  final String language;
  final String codecs;
  final int channels;
  final bool selected;
  final bool isBitmap;

  factory ExoTrack.fromMap(Map<Object?, Object?> map) {
    return ExoTrack(
      groupIndex: (map['groupIndex'] as int?) ?? -1,
      trackIndex: (map['trackIndex'] as int?) ?? -1,
      id: (map['id'] as String?) ?? '',
      label: (map['label'] as String?) ?? '',
      language: (map['language'] as String?) ?? '',
      codecs: (map['codecs'] as String?) ?? '',
      channels: (map['channels'] as int?) ?? 0,
      selected: (map['selected'] as bool?) ?? false,
      isBitmap: (map['isBitmap'] as bool?) ?? false,
    );
  }

  String get displayLabel {
    final parts = <String>[
      if (label.isNotEmpty) label,
      if (language.isNotEmpty) language.toUpperCase(),
      if (codecs.isNotEmpty) _shortCodec(codecs),
      if (channels > 0) '${channels}ch',
    ];
    return parts.isEmpty ? '轨道 $groupIndex:$trackIndex' : parts.join(' · ');
  }

  static String _shortCodec(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('pgs')) return 'PGS';
    if (lower.contains('dvd') || lower.contains('vobsub')) return 'VOBSUB';
    if (lower.contains('dvb')) return 'DVBSUB';
    if (lower.contains('subrip') || lower.contains('srt')) return 'SRT';
    if (lower.contains('ssa') || lower.contains('ass')) return 'ASS';
    if (lower.contains('vtt')) return 'VTT';
    if (lower.contains('eac3') || lower.contains('ec-3')) return 'EAC3';
    if (lower.contains('ac3') || lower.contains('ac-3')) return 'AC3';
    if (lower.contains('dts')) return 'DTS';
    if (lower.contains('truehd') || lower.contains('mlpa')) return 'TRUEHD';
    if (lower.contains('flac')) return 'FLAC';
    if (lower.contains('opus')) return 'OPUS';
    if (lower.contains('aac') || lower.contains('mp4a')) return 'AAC';
    return raw.toUpperCase();
  }
}

class ExoPlayerState {
  const ExoPlayerState({
    this.playing = false,
    this.buffering = false,
    this.completed = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.speed = 1.0,
    this.volume = 1.0,
  });

  final bool playing;
  final bool buffering;
  final bool completed;
  final Duration position;
  final Duration duration;
  final double speed;
  final double volume;
}

class ExoExternalSubtitleSpec {
  const ExoExternalSubtitleSpec({
    required this.url,
    required this.mimeType,
    required this.label,
    required this.language,
    required this.id,
    this.isDefault = false,
  });

  final String url;
  final String mimeType;
  final String label;
  final String language;
  final String id;
  final bool isDefault;

  Map<String, Object?> toMap() => {
        'url': url,
        'mimeType': mimeType,
        'label': label,
        'language': language,
        'id': id,
        'isDefault': isDefault,
      };
}

class ExoPlayerController {
  ExoPlayerController(int viewId)
      : _method = MethodChannel('dev.qingzhou.dock/exoplayer_$viewId'),
        _events = EventChannel('dev.qingzhou.dock/exoplayer_events_$viewId') {
    _eventSub = _events.receiveBroadcastStream().listen(
      _onEvent,
      onError: (Object err) {
        if (!_errorController.isClosed) {
          _errorController.add(err.toString());
        }
      },
    );
  }

  final MethodChannel _method;
  final EventChannel _events;
  StreamSubscription<dynamic>? _eventSub;
  bool _disposed = false;

  final _stateController = StreamController<ExoPlayerState>.broadcast();
  final _audioTracksController = StreamController<List<ExoTrack>>.broadcast();
  final _subtitleTracksController = StreamController<List<ExoTrack>>.broadcast();
  final _errorController = StreamController<String>.broadcast();

  Stream<ExoPlayerState> get stateStream => _stateController.stream;
  Stream<List<ExoTrack>> get audioTracksStream => _audioTracksController.stream;
  Stream<List<ExoTrack>> get subtitleTracksStream => _subtitleTracksController.stream;
  Stream<String> get errorStream => _errorController.stream;

  void _onEvent(dynamic raw) {
    if (_disposed || raw is! Map) return;
    final type = raw['type'] as String?;
    switch (type) {
      case 'state':
        _stateController.add(
          ExoPlayerState(
            playing: (raw['playing'] as bool?) ?? false,
            buffering: (raw['buffering'] as bool?) ?? false,
            completed: (raw['completed'] as bool?) ?? false,
            position: Duration(milliseconds: (raw['positionMs'] as int?) ?? 0),
            duration: Duration(milliseconds: (raw['durationMs'] as int?) ?? 0),
            speed: (raw['speed'] as num?)?.toDouble() ?? 1.0,
            volume: (raw['volume'] as num?)?.toDouble() ?? 1.0,
          ),
        );
        break;
      case 'tracks':
        final audioRaw = (raw['audio'] as List?) ?? const [];
        final subRaw = (raw['subtitle'] as List?) ?? const [];
        _audioTracksController.add(
          audioRaw
              .whereType<Map<Object?, Object?>>()
              .map(ExoTrack.fromMap)
              .toList(),
        );
        _subtitleTracksController.add(
          subRaw
              .whereType<Map<Object?, Object?>>()
              .map(ExoTrack.fromMap)
              .toList(),
        );
        break;
      case 'error':
        final msg = (raw['message'] as String?) ?? 'ExoPlayer playback error';
        _errorController.add(msg);
        break;
    }
  }

  Future<void> open(
    String url, {
    Duration start = Duration.zero,
    bool play = true,
    List<ExoExternalSubtitleSpec> externalSubs = const [],
  }) async {
    if (_disposed) return;
    await _method.invokeMethod<void>('open', {
      'url': url,
      'startMs': start.inMilliseconds,
      'play': play,
      'externalSubs': externalSubs.map((s) => s.toMap()).toList(),
    });
  }

  Future<void> play() async {
    if (_disposed) return;
    await _method.invokeMethod<void>('play');
  }

  Future<void> pause() async {
    if (_disposed) return;
    await _method.invokeMethod<void>('pause');
  }

  Future<void> playOrPause() async {
    if (_disposed) return;
    await _method.invokeMethod<void>('togglePlayPause');
  }

  Future<void> seekTo(Duration position) async {
    if (_disposed) return;
    await _method.invokeMethod<void>('seekTo', {
      'positionMs': position.inMilliseconds,
    });
  }

  Future<void> setSpeed(double speed) async {
    if (_disposed) return;
    await _method.invokeMethod<void>('setSpeed', {'speed': speed});
  }

  Future<void> setVolume(double volume0to100) async {
    if (_disposed) return;
    await _method.invokeMethod<void>('setVolume', {
      'volume': (volume0to100 / 100.0).clamp(0.0, 1.0),
    });
  }

  Future<void> setAudioTrack(int groupIndex, int trackIndex) async {
    if (_disposed) return;
    await _method.invokeMethod<void>('setAudioTrack', {
      'groupIndex': groupIndex,
      'trackIndex': trackIndex,
    });
  }

  Future<void> setSubtitleTrack(int groupIndex, int trackIndex) async {
    if (_disposed) return;
    await _method.invokeMethod<void>('setSubtitleTrack', {
      'groupIndex': groupIndex,
      'trackIndex': trackIndex,
    });
  }

  Future<void> addExternalSubtitle(ExoExternalSubtitleSpec sub) async {
    if (_disposed) return;
    await _method.invokeMethod<void>('addExternalSubtitle', sub.toMap());
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _eventSub?.cancel();
    _stateController.close();
    _audioTracksController.close();
    _subtitleTracksController.close();
    _errorController.close();
  }
}

class ExoPlayerSurface extends StatelessWidget {
  const ExoPlayerSurface({
    super.key,
    required this.onControllerCreated,
  });

  final ValueChanged<ExoPlayerController> onControllerCreated;

  @override
  Widget build(BuildContext context) {
    if (!isAndroidExoSupported()) {
      return const SizedBox.shrink();
    }
    // Use standard AndroidView (Virtual Display) paired with PlayerView(surface_type=texture_view).
    // TextureView renders both video frames and Media3 PGS bitmap subtitles into the Virtual Display
    // without SurfaceView black-screen issues or Hybrid Composition freezes/crashes.
    return AndroidView(
      viewType: 'dev.qingzhou.dock/exoplayer_view',
      onPlatformViewCreated: (int id) {
        onControllerCreated(ExoPlayerController(id));
      },
    );
  }
}
