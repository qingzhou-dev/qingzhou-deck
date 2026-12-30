import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../services/exo_player_view.dart';
import '../services/mpv_tuning.dart';
import '../state/session_controller.dart';
import '../theme/app_theme.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.session,
    required this.detail,
    required this.initialSource,
    this.initialBdmvFile,
    this.initialPositionSec = 0,
    this.siblingEpisodes = const [],
  });

  final SessionController session;
  final ItemDetail detail;
  final MediaSource initialSource;
  final BdmvFile? initialBdmvFile;
  final int initialPositionSec;
  final List<MediaItem> siblingEpisodes;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final Player _player;
  late final VideoController _videoController;
  final FocusNode _focusNode = FocusNode();

  late ItemDetail _detail;
  late MediaSource _activeSource;
  BdmvManifest? _bdmvManifest;
  BdmvFile? _activeBdmvFile;
  String? _playbackToken;
  int? _activeExternalSubtitleId;
  String? _resolvedAudioTrackId;
  String? _resolvedSubtitleTrackId;
  final Map<int, String> _externalSubMpvIds = {};
  final Set<String> _loadedExternalMpvIds = {};
  int _openGeneration = 0;

  bool _initializing = true;
  String? _error;
  String? _warningBanner;
  Timer? _warningDismissTimer;
  String? _lastWarningKey;
  DateTime? _lastWarningAt;
  Offset? _doubleTapLocalPos;
  int _doubleTapSeekDelta = 0;
  Timer? _doubleTapFeedbackTimer;
  bool _screenLocked = false;
  bool _lockButtonVisible = true;
  Timer? _lockHintTimer;
  bool? _forcedLandscape;
  bool _controlsVisible = true;
  Timer? _hideControlsTimer;
  Timer? _heartbeatTimer;

  static const _prefAudioDelay = 'dock_player_audio_delay';
  static const _prefHwdecMode = 'dock_player_hwdec_mode';
  static const _prefAndroidAo = 'dock_player_android_ao';
  static const _prefStereoDownmix = 'dock_player_stereo_downmix';
  static const _prefAndroidEngine = 'dock_player_android_engine';

  bool _didInitialSeek = false;
  int _pendingSeekSec = 0;
  int _lastReportedSec = -1;
  bool _reportedProgress = false;
  bool _prefsLoaded = false;
  double _audioDelaySec = 0.0;
  HwdecMode _hwdecMode = HwdecMode.copySafe;
  AndroidAudioOut _androidAudioOut = AndroidAudioOut.opensles;
  AndroidPlayerEngine _androidEngine = AndroidPlayerEngine.auto;
  bool _stereoDownmix = false;

  // Android ExoPlayer (Media3) engine state
  bool _useExoPlayer = false;
  ExoPlayerController? _exoController;
  final List<StreamSubscription<dynamic>> _exoSubs = [];
  List<ExoTrack> _exoAudioTracks = const [];
  List<ExoTrack> _exoSubtitleTracks = const [];
  ({String url, Duration start, List<ExoExternalSubtitleSpec> externalSubs})?
      _pendingExoOpen;

  // Horizontal swipe-to-seek gesture state
  double _dragStartX = 0;
  int _dragBaseSec = 0;
  int _dragSeekDeltaSec = 0;
  int? _dragSeekTargetSec;

  final ValueNotifier<Duration> _positionNotifier =
      ValueNotifier(Duration.zero);
  final ValueNotifier<int> _positionSecNotifier = ValueNotifier(0);
  final ValueNotifier<double?> _scrubSecNotifier = ValueNotifier(null);
  late final Listenable _timeListenable = Listenable.merge([
    _positionSecNotifier,
    _scrubSecNotifier,
  ]);
  late final Listenable _sliderListenable = Listenable.merge([
    _positionNotifier,
    _scrubSecNotifier,
  ]);
  DateTime? _ignorePositionUntil;
  int? _seekLockTargetSec;
  int _seekToken = 0;
  bool _seekInFlight = false;
  Timer? _relativeSeekDebounceTimer;
  Duration get _position => _positionNotifier.value;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _buffering = true;
  double _volume = 100.0;
  double _rate = 1.0;
  Tracks _tracks = const Tracks();
  Track _activeTrack = const Track();

  final List<StreamSubscription<dynamic>> _subs = [];

  @override
  void initState() {
    super.initState();
    _enterImmersiveMode();
    _detail = widget.detail;
    _activeSource = widget.initialSource;
    _activeBdmvFile = widget.initialBdmvFile;
    _pendingSeekSec = widget.initialPositionSec;

    _player = Player(
      configuration: PlayerConfiguration(
        title: _detail.item.title,
        bufferSize: 64 * 1024 * 1024,
        libass: shouldEnableLibass(),
      ),
    );
    _videoController = VideoController(
      _player,
      configuration: buildVideoControllerConfig(),
    );

    _subs.addAll([
      _player.stream.position.listen((pos) {
        if (!mounted || _scrubSecNotifier.value != null) return;

        final lockTarget = _seekLockTargetSec;
        if (lockTarget != null) {
          if (_seekInFlight) return;
          final withinTarget = (pos.inSeconds - lockTarget).abs() <= 1 &&
              (pos > Duration.zero || lockTarget == 0);
          if (withinTarget) {
            _seekLockTargetSec = null;
            _ignorePositionUntil = null;
          } else if (_buffering) {
            // Pause post-seek timeout while network/demuxer is still buffering.
            return;
          } else {
            final until = _ignorePositionUntil;
            if (until == null) {
              _ignorePositionUntil = DateTime.now().add(
                const Duration(milliseconds: 1800),
              );
              return;
            }
            if (DateTime.now().isBefore(until)) {
              return;
            }
            _seekLockTargetSec = null;
            _ignorePositionUntil = null;
          }
        }

        // Ignore transient 0s glitches emitted during mid-stream seeks/buffering.
        if (pos == Duration.zero &&
            _positionNotifier.value.inSeconds >= 2 &&
            _duration.inSeconds > 5 &&
            _buffering) {
          return;
        }

        final prevPos = _positionNotifier.value;
        _positionNotifier.value = pos;

        final nextSec = pos.inSeconds;
        final prevSec = _positionSecNotifier.value;
        // Avoid whole-second flicker when libmpv A/V sync nudges time-pos backward slightly.
        final isTinyBackwardJitter = _playing &&
            !_buffering &&
            nextSec < prevSec &&
            (prevPos - pos).inMilliseconds < 950;
        if (!isTinyBackwardJitter && nextSec != prevSec) {
          _positionSecNotifier.value = nextSec;
        }
      }),
      _player.stream.duration.listen((dur) {
        if (!mounted) return;
        if (dur > Duration.zero && dur != _duration) {
          setState(() => _duration = dur);
        }
        if (!_didInitialSeek && _pendingSeekSec > 0 && dur.inSeconds > 5) {
          _didInitialSeek = true;
          final target = _pendingSeekSec.clamp(0, dur.inSeconds - 2);
          if (target > 0) {
            final token = _beginSeekLock(target);
            _dispatchSeek(target, token, reportProgress: false);
          }
        }
      }),
      _player.stream.playing.listen((playing) {
        if (!mounted || playing == _playing) return;
        final wasPlaying = _playing;
        setState(() => _playing = playing);
        if (wasPlaying && !playing) {
          _sendProgressReport();
        }
      }),
      _player.stream.buffering.listen((buf) {
        if (!mounted || buf == _buffering) return;
        setState(() => _buffering = buf);
      }),
      _player.stream.volume.listen((v) {
        if (!mounted || (v - _volume).abs() < 0.01) return;
        setState(() => _volume = v);
      }),
      _player.stream.rate.listen((r) {
        if (!mounted || (r - _rate).abs() < 0.001) return;
        setState(() => _rate = r);
      }),
      _player.stream.tracks.listen((tracks) {
        if (!mounted) return;
        setState(() => _tracks = tracks);
        _syncActiveMpvTrackIds();
      }),
      _player.stream.track.listen((track) {
        if (!mounted) return;
        setState(() => _activeTrack = track);
        _syncActiveMpvTrackIds();
      }),
      _player.stream.completed.listen((completed) {
        if (!mounted || !completed) return;
        _sendProgressReport(forceComplete: true);
      }),
      _player.stream.error.listen(_handlePlayerWarning),
    ]);

    _heartbeatTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) {
        if (_playing) {
          _sendProgressReport();
        }
      },
    );

    _openSource(_activeSource, bdmvFile: _activeBdmvFile);
    _scheduleHideControls();
  }

  bool _shouldIgnoreWarning(String raw) {
    final lower = raw.toLowerCase();
    // Ignore high-frequency non-fatal demux/decoder packet noise so broken frames don't interrupt playback.
    const benignFragments = [
      'error submitting packet to decoder',
      'invalid data found when processing input',
      'channel element',
      'could not find ref with poc',
      'non-existing pps',
      'non-existing sps',
      'decode_slice_header error',
      'no frame!',
      'concealing ',
      'header missing',
      'corrupt',
      'frame sync',
      'reference picture missing',
      'co located pocs unavailable',
    ];
    return benignFragments.any(lower.contains);
  }

  String _normalizeWarningKey(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower.contains('ao/') ||
        lower.contains('audiotrack') ||
        lower.contains('opensles') ||
        lower.contains('audio')) {
      return 'audio_warning';
    }
    if (lower.contains('hwdec') || lower.contains('mediacodec')) {
      return 'hwdec_warning';
    }
    return lower.replaceAll(RegExp(r'\d+'), '#');
  }

  void _showWarningMessage(String key, String message) {
    if (!mounted) return;
    _lastWarningKey = key;
    _lastWarningAt = DateTime.now();
    _warningDismissTimer?.cancel();
    setState(() => _warningBanner = message);
    _warningDismissTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        setState(() => _warningBanner = null);
      }
    });
  }

  void _handlePlayerWarning(String raw) {
    final msg = raw.trim();
    if (!mounted || msg.isEmpty || _shouldIgnoreWarning(msg)) return;

    final now = DateTime.now();
    final key = _normalizeWarningKey(msg);
    if (_lastWarningAt != null) {
      final elapsed = now.difference(_lastWarningAt!);
      if (key == _lastWarningKey && elapsed < const Duration(seconds: 15)) {
        return;
      }
      if (elapsed < const Duration(seconds: 4)) {
        return;
      }
    }

    _lastWarningKey = key;
    _lastWarningAt = now;
    _warningDismissTimer?.cancel();
    final friendlyText = key == 'audio_warning'
        ? '音频输出异常（可在底栏「音轨」开启立体声兼容模式）：$msg'
        : '播放器提示：$msg';
    setState(() => _warningBanner = friendlyText);
    _warningDismissTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _warningBanner = null);
      }
    });
  }

  void _enterImmersiveMode() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  void _exitImmersiveMode() {
    SystemChrome.setPreferredOrientations(const []);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    _exitImmersiveMode();
    _lockHintTimer?.cancel();
    _doubleTapFeedbackTimer?.cancel();
    _warningDismissTimer?.cancel();
    _hideControlsTimer?.cancel();
    _relativeSeekDebounceTimer?.cancel();
    _heartbeatTimer?.cancel();
    _sendProgressReport();
    for (final s in _subs) {
      s.cancel();
    }
    _disposeExoController();
    _positionNotifier.dispose();
    _positionSecNotifier.dispose();
    _scrubSecNotifier.dispose();
    _focusNode.dispose();
    _player.dispose();
    super.dispose();
  }

  void _disposeExoController() {
    for (final s in _exoSubs) {
      s.cancel();
    }
    _exoSubs.clear();
    _exoController?.dispose();
    _exoController = null;
    _exoAudioTracks = const [];
    _exoSubtitleTracks = const [];
    _pendingExoOpen = null;
  }

  bool _sourceHasOnlyBitmapSubtitles(MediaSource source) {
    final textExtSubs = source.externalSubtitles.where(
      (s) => !_isBitmapSubtitleCodec(s.codec),
    );
    if (textExtSubs.isNotEmpty) return false;
    final embSubs = source.streams
        .where((s) => s.streamType == 'subtitle' && !s.isExternal)
        .toList();
    if (embSubs.isEmpty) return false;
    return embSubs.every((s) => _isBitmapSubtitleCodec(s.codec));
  }

  bool _shouldUseExoForSource(MediaSource source) {
    if (!isAndroidExoSupported()) return false;
    return switch (_androidEngine) {
      AndroidPlayerEngine.exo => true,
      AndroidPlayerEngine.mpv => false,
      AndroidPlayerEngine.auto => _sourceHasOnlyBitmapSubtitles(source),
    };
  }

  void _attachExoController(ExoPlayerController controller) {
    if (identical(_exoController, controller)) return;
    // Capture pending open BEFORE _disposeExoController() clears it.
    final pending = _pendingExoOpen;
    _disposeExoController();
    _exoController = controller;
    _exoSubs.addAll([
      controller.stateStream.listen((st) {
        if (!mounted || !_useExoPlayer) return;
        if (st.duration > Duration.zero && st.duration != _duration) {
          setState(() => _duration = st.duration);
        }
        if (_scrubSecNotifier.value == null && _dragSeekTargetSec == null) {
          final lockTarget = _seekLockTargetSec;
          if (lockTarget != null) {
            if (_seekInFlight) return;
            final withinTarget = (st.position.inSeconds - lockTarget).abs() <= 2;
            if (withinTarget) {
              _seekLockTargetSec = null;
              _ignorePositionUntil = null;
            } else {
              final until = _ignorePositionUntil;
              if (until == null) {
                _ignorePositionUntil = DateTime.now().add(
                  const Duration(milliseconds: 1200),
                );
              } else if (DateTime.now().isAfter(until)) {
                _seekLockTargetSec = null;
                _ignorePositionUntil = null;
              }
            }
          }
          if (_seekLockTargetSec == null) {
            _positionNotifier.value = st.position;
            if (st.position.inSeconds != _positionSecNotifier.value) {
              _positionSecNotifier.value = st.position.inSeconds;
            }
          }
        }
        if (st.playing != _playing ||
            st.buffering != _buffering ||
            (st.speed - _rate).abs() > 0.001) {
          final wasPlaying = _playing;
          setState(() {
            _playing = st.playing;
            _buffering = st.buffering;
            _rate = st.speed;
            _volume = (st.volume * 100.0).clamp(0.0, 100.0);
          });
          if (wasPlaying && !st.playing) {
            _sendProgressReport();
          }
        }
        if (st.completed) {
          _sendProgressReport(forceComplete: true);
        }
      }),
      controller.audioTracksStream.listen((tracks) {
        if (!mounted || !_useExoPlayer) return;
        setState(() => _exoAudioTracks = tracks);
      }),
      controller.subtitleTracksStream.listen((tracks) {
        if (!mounted || !_useExoPlayer) return;
        setState(() => _exoSubtitleTracks = tracks);
      }),
      controller.errorStream.listen((msg) {
        if (!mounted || !_useExoPlayer) return;
        if (_duration == Duration.zero && !_playing) {
          setState(() {
            _error = 'ExoPlayer 播放失败：$msg';
            _buffering = false;
            _initializing = false;
          });
        } else {
          _showWarningMessage('exo_error', 'ExoPlayer 播放异常：$msg');
        }
      }),
    ]);

    if (pending != null) {
      unawaited(
        controller.open(
          pending.url,
          start: pending.start,
          play: true,
          externalSubs: pending.externalSubs,
        ),
      );
    }
  }

  List<ExoExternalSubtitleSpec> _buildExoExternalSubs(
    MediaSource source,
    String playbackToken,
  ) {
    final api = widget.session.api;
    final preferred = source.externalSubtitles.isNotEmpty
        ? _pickPreferredExternalSubtitle(source.externalSubtitles)
        : null;
    return source.externalSubtitles.map((sub) {
      final lower = sub.codec.toLowerCase();
      final mimeType = switch (lower) {
        'vtt' => 'vtt',
        'ass' || 'ssa' => 'ass',
        'sup' => 'pgs',
        _ => 'srt',
      };
      return ExoExternalSubtitleSpec(
        url: api.subtitleUrl(sub.id, playbackToken, filename: sub.fileName),
        mimeType: mimeType,
        label: sub.title.isNotEmpty ? sub.title : sub.displayLabel,
        language: sub.language,
        id: 'ext_${sub.id}',
        isDefault: preferred != null && sub.id == preferred.id,
      );
    }).toList();
  }

  Future<void> _enginePlayOrPause() async {
    if (_useExoPlayer) {
      await _exoController?.playOrPause();
    } else {
      await _player.playOrPause();
    }
  }

  Future<void> _engineSetVolume(double vol0to100) async {
    if (_useExoPlayer) {
      await _exoController?.setVolume(vol0to100);
    } else {
      await _player.setVolume(vol0to100);
    }
  }

  Future<void> _engineSetRate(double rate) async {
    if (_useExoPlayer) {
      await _exoController?.setSpeed(rate);
    } else {
      await _player.setRate(rate);
    }
  }

  int _beginSeekLock(int targetSec) {
    final token = ++_seekToken;
    _seekInFlight = true;
    _seekLockTargetSec = targetSec;
    _ignorePositionUntil = null;
    _positionNotifier.value = Duration(seconds: targetSec);
    _positionSecNotifier.value = targetSec;
    return token;
  }

  Future<void> _dispatchSeek(
    int targetSec,
    int token, {
    bool reportProgress = true,
  }) async {
    try {
      if (_useExoPlayer) {
        await _exoController?.seekTo(Duration(seconds: targetSec));
      } else {
        await _player.seek(Duration(seconds: targetSec));
      }
    } finally {
      if (mounted && token == _seekToken) {
        _seekInFlight = false;
        _ignorePositionUntil = _buffering
            ? null
            : DateTime.now().add(const Duration(milliseconds: 1800));
        _scrubSecNotifier.value = null;
      }
    }
    if (mounted && reportProgress && token == _seekToken) {
      _sendProgressReport();
    }
  }

  void _handleScrubStart(double value) {
    _relativeSeekDebounceTimer?.cancel();
    ++_seekToken;
    _seekInFlight = false;
    _scrubSecNotifier.value = value;
    _scheduleHideControls();
  }

  Future<void> _commitScrubSeek(int targetSec) async {
    _relativeSeekDebounceTimer?.cancel();
    final token = _beginSeekLock(targetSec);
    await _dispatchSeek(targetSec, token);
  }

  Future<void> _ensureSyncPrefsLoaded() async {
    if (_prefsLoaded) return;
    _prefsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final delay = prefs.getDouble(_prefAudioDelay);
      final hwName = prefs.getString(_prefHwdecMode);
      final aoName = prefs.getString(_prefAndroidAo);
      final downmix = prefs.getBool(_prefStereoDownmix);
      final engineName = prefs.getString(_prefAndroidEngine);
      if (!mounted) return;
      setState(() {
        if (delay != null) _audioDelaySec = delay.clamp(-3.0, 3.0);
        if (hwName != null) {
          _hwdecMode = HwdecMode.values.firstWhere(
            (e) => e.name == hwName,
            orElse: () => HwdecMode.copySafe,
          );
        }
        if (aoName != null) {
          _androidAudioOut = AndroidAudioOut.values.firstWhere(
            (e) => e.name == aoName,
            orElse: () => AndroidAudioOut.opensles,
          );
        }
        if (engineName != null) {
          _androidEngine = AndroidPlayerEngine.values.firstWhere(
            (e) => e.name == engineName,
            orElse: () => AndroidPlayerEngine.auto,
          );
        }
        if (downmix != null) _stereoDownmix = downmix;
      });
    } catch (_) {
      // Ignore preference read errors and keep defaults.
    }
  }

  Future<void> _saveAudioSyncPref({
    double? audioDelay,
    HwdecMode? hwdecMode,
    AndroidAudioOut? androidAudioOut,
    AndroidPlayerEngine? androidEngine,
    bool? stereoDownmix,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (audioDelay != null) {
        await prefs.setDouble(_prefAudioDelay, audioDelay);
      }
      if (hwdecMode != null) {
        await prefs.setString(_prefHwdecMode, hwdecMode.name);
      }
      if (androidAudioOut != null) {
        await prefs.setString(_prefAndroidAo, androidAudioOut.name);
      }
      if (androidEngine != null) {
        await prefs.setString(_prefAndroidEngine, androidEngine.name);
      }
      if (stereoDownmix != null) {
        await prefs.setBool(_prefStereoDownmix, stereoDownmix);
      }
    } catch (_) {
      // Ignore preference write errors.
    }
  }

  Future<void> _openSource(
    MediaSource source, {
    BdmvFile? bdmvFile,
    int? seekSec,
  }) async {
    final openGen = ++_openGeneration;
    setState(() {
      _initializing = true;
      _error = null;
      _activeSource = source;
      _activeBdmvFile = bdmvFile;
      _activeExternalSubtitleId = null;
      _resolvedAudioTrackId = null;
      _resolvedSubtitleTrackId = null;
      _externalSubMpvIds.clear();
      _loadedExternalMpvIds.clear();
      _duration = Duration.zero;
      if (seekSec != null) {
        _pendingSeekSec = seekSec;
        _didInitialSeek = false;
      }
    });
    final initialSec = seekSec != null && seekSec > 0 ? seekSec : 0;
    _relativeSeekDebounceTimer?.cancel();
    ++_seekToken;
    _seekInFlight = false;
    _seekLockTargetSec = null;
    _ignorePositionUntil = null;
    _scrubSecNotifier.value = null;
    _positionNotifier.value = Duration(seconds: initialSec);
    _positionSecNotifier.value = initialSec;

    try {
      final api = widget.session.api;
      final tokenResp = await api.issuePlaybackToken(source.id);
      if (!mounted || openGen != _openGeneration) return;
      _playbackToken = tokenResp.token;

      String streamUrl;
      if (source.isDiscImage) {
        final manifest = await api.getBdmvManifest(source.id, tokenResp.token);
        if (!mounted || openGen != _openGeneration) return;
        _bdmvManifest = manifest;
        BdmvFile? chosen = bdmvFile;
        if (chosen == null && manifest.videoStreams.isNotEmpty) {
          chosen = manifest.videoStreams.first;
        }
        if (chosen == null) {
          throw Exception(
            source.isIso
                ? '该 ISO 镜像中未找到可播放的视频流（.m2ts / .vob）'
                : '该 BDMV 原盘中未找到可播放的 .m2ts 视频流',
          );
        }
        _activeBdmvFile = chosen;
        streamUrl = api.resolveUrl(chosen.url);
      } else {
        streamUrl = tokenResp.streamUrl.isNotEmpty
            ? api.resolveUrl(tokenResp.streamUrl)
            : api.streamUrl(source.id, tokenResp.token);
      }

      await _ensureSyncPrefsLoaded();
      if (!mounted || openGen != _openGeneration) return;

      final nextUseExo = _shouldUseExoForSource(source);
      final startDur = _pendingSeekSec > 0
          ? Duration(seconds: _pendingSeekSec)
          : Duration.zero;
      _didInitialSeek = startDur > Duration.zero;
      _pendingSeekSec = 0;

      if (nextUseExo) {
        if (!_useExoPlayer) {
          await _player.pause();
        }
        final extSpecs = _buildExoExternalSubs(source, tokenResp.token);
        setState(() {
          _useExoPlayer = true;
          _buffering = true;
          _exoAudioTracks = const [];
          _exoSubtitleTracks = const [];
          _initializing = false;
        });
        final ctrl = _exoController;
        if (ctrl != null) {
          await ctrl.open(
            streamUrl,
            start: startDur,
            play: true,
            externalSubs: extSpecs,
          );
        } else {
          _pendingExoOpen = (
            url: streamUrl,
            start: startDur,
            externalSubs: extSpecs,
          );
        }
        return;
      }

      if (_useExoPlayer) {
        await _exoController?.pause();
        _disposeExoController();
        setState(() => _useExoPlayer = false);
      }

      await configurePlayerAvSync(
        _player,
        androidAudioOut: _androidAudioOut,
        audioDelaySec: _audioDelaySec,
        stereoDownmix: _stereoDownmix,
        hwdecMode: _hwdecMode,
      );
      if (!shouldEnableLibass()) {
        await setMpvSubVisibility(_player, false);
      }

      // Subscribe before open so we don't miss the initial track-list emission.
      final initialTracksFuture = _player.stream.tracks
          .firstWhere(
            (t) =>
                t.video.length > 2 ||
                t.audio.length > 2 ||
                t.subtitle.length > 2,
          )
          .timeout(const Duration(milliseconds: 1800))
          .catchError((_) => const Tracks());

      await _player.open(
        Media(streamUrl, start: startDur > Duration.zero ? startDur : null),
        play: true,
      );
      if (!mounted || openGen != _openGeneration) return;

      setState(() => _initializing = false);

      // Load default/preferred external subtitle after initial demux without blocking or failing playback.
      unawaited(_autoLoadPreferredSubtitle(source, openGen, initialTracksFuture));
    } catch (e) {
      if (!mounted || openGen != _openGeneration) return;
      setState(() {
        _error = e.toString();
        _initializing = false;
      });
    }
  }

  MediaStream _pickPreferredExternalSubtitle(List<MediaStream> extSubs) {
    final explicitDefault = extSubs.where((s) => s.isDefault).toList();
    if (explicitDefault.isNotEmpty) return explicitDefault.first;

    const langPriority = ['zh-hans', 'zh', 'chi', 'zho', 'zh-hant'];
    for (final lang in langPriority) {
      for (final sub in extSubs) {
        if (sub.language.toLowerCase() == lang) {
          return sub;
        }
      }
    }
    return extSubs.first;
  }

  Future<void> _autoLoadPreferredSubtitle(
    MediaSource source,
    int openGen,
    Future<Tracks> initialTracksFuture,
  ) async {
    await initialTracksFuture;
    if (!mounted || openGen != _openGeneration) return;

    final extSubs = source.externalSubtitles;
    if (extSubs.isEmpty) {
      // Ensure mpv `sub-visibility` is synced for embedded bitmap (PGS/DVD) tracks
      // even when no external subtitles are attached.
      await _syncSubtitleVisibility();
      return;
    }

    final preferred = _pickPreferredExternalSubtitle(extSubs);
    try {
      await _selectExternalSubtitle(preferred);
    } catch (e) {
      _showWarningMessage(
        'ext_sub_error',
        '外挂字幕加载失败（可在「字幕」中重试或切换）：$e',
      );
    }
  }

  Future<void> _syncActiveMpvTrackIds() async {
    final aid = await getMpvProperty(_player, 'aid');
    final sid = await getMpvProperty(_player, 'sid');
    if (!mounted) return;

    var nextExtId = _activeExternalSubtitleId;
    if (sid == 'no') {
      nextExtId = null;
    } else if (sid != null && sid != 'auto') {
      final matched = _externalSubMpvIds.entries
          .where((e) => e.value == sid)
          .map((e) => e.key)
          .firstOrNull;
      if (matched != null) {
        nextExtId = matched;
      } else if (!_loadedExternalMpvIds.contains(sid)) {
        nextExtId = null;
      }
    }

    if (aid != _resolvedAudioTrackId ||
        sid != _resolvedSubtitleTrackId ||
        nextExtId != _activeExternalSubtitleId) {
      setState(() {
        _resolvedAudioTrackId = aid;
        _resolvedSubtitleTrackId = sid;
        _activeExternalSubtitleId = nextExtId;
      });
    }
    await _syncSubtitleVisibility();
  }

  bool _isBitmapSubtitleCodec(String? codec) {
    final c = (codec ?? '').toLowerCase();
    return c.contains('pgs') ||
        c.contains('dvd') ||
        c.contains('dvb') ||
        c.contains('vob') ||
        c.contains('xsub') ||
        c == 'sup' ||
        c == 'idx' ||
        c == 'sub';
  }

  bool _isBitmapSubtitleTrack(SubtitleTrack? track) {
    if (track == null) return false;
    if (track.image == true) return true;
    return _isBitmapSubtitleCodec(track.codec);
  }

  String _effectiveAudioTrackId() {
    if (_activeTrack.audio.id != 'auto') {
      return _activeTrack.audio.id;
    }
    return _resolvedAudioTrackId ?? 'auto';
  }

  String _effectiveSubtitleTrackId() {
    if (_activeTrack.subtitle.id != 'auto' && !_activeTrack.subtitle.uri) {
      return _activeTrack.subtitle.id;
    }
    return _resolvedSubtitleTrackId ?? 'auto';
  }

  Future<void> _syncSubtitleVisibility() async {
    if (shouldEnableLibass()) return;
    var sid = _effectiveSubtitleTrackId();
    if (sid == 'auto') {
      sid = await getMpvProperty(_player, 'sid') ?? 'auto';
    }
    if (sid == 'no') {
      await setMpvSubVisibility(_player, false);
      return;
    }
    bool isBitmap = false;
    final extId = _activeExternalSubtitleId;
    if (extId != null) {
      final ext = _activeSource.externalSubtitles
          .where((s) => s.id == extId)
          .firstOrNull;
      isBitmap = _isBitmapSubtitleCodec(ext?.codec);
    } else if (sid != 'auto') {
      final emb = _tracks.subtitle.where((t) => t.id == sid).firstOrNull ??
          (_activeTrack.subtitle.id == sid ? _activeTrack.subtitle : null);
      if (emb != null) {
        isBitmap = _isBitmapSubtitleTrack(emb);
      } else {
        // Track list may not have emitted yet; query mpv's active subtitle metadata directly.
        final isImg = await getMpvProperty(_player, 'current-tracks/sub/image');
        final codec = await getMpvProperty(_player, 'current-tracks/sub/codec');
        isBitmap = isImg == 'yes' || _isBitmapSubtitleCodec(codec);
      }
    }
    await setMpvSubVisibility(_player, isBitmap);
  }

  Future<void> _selectExternalSubtitle(MediaStream sub) async {
    final lowerCodec = sub.codec.toLowerCase();
    if (lowerCodec == 'idx' || lowerCodec == 'sub') {
      _showWarningMessage(
        'vobsub_external',
        '外挂 VobSub (.idx/.sub) 在远程直链模式下可能无法完整显示，建议使用内封字幕或 .srt/.ass',
      );
    }

    final existingMpvId = _externalSubMpvIds[sub.id];
    if (existingMpvId != null) {
      final existingTrack =
          _tracks.subtitle.where((t) => t.id == existingMpvId).firstOrNull;
      if (existingTrack != null) {
        await _player.setSubtitleTrack(existingTrack);
        if (mounted) {
          setState(() {
            _activeExternalSubtitleId = sub.id;
            _resolvedSubtitleTrackId = existingMpvId;
          });
        }
        await _syncSubtitleVisibility();
        return;
      }
    }

    var tok = _playbackToken;
    if (tok == null || tok.isEmpty) {
      final refreshed = await widget.session.api.issuePlaybackToken(_activeSource.id);
      tok = refreshed.token;
      _playbackToken = tok;
    }

    Future<void> loadWithToken(String token) async {
      final url = widget.session.api.subtitleUrl(
        sub.id,
        token,
        filename: sub.fileName,
      );
      await _player.setSubtitleTrack(
        SubtitleTrack.uri(
          url,
          title: sub.title.isNotEmpty ? sub.title : sub.displayLabel,
          language: sub.language.isNotEmpty ? sub.language : null,
        ),
      );
    }

    try {
      await loadWithToken(tok);
    } catch (_) {
      // Refresh playback token once in case a paused session exceeded token TTL.
      final refreshed = await widget.session.api.issuePlaybackToken(_activeSource.id);
      _playbackToken = refreshed.token;
      await loadWithToken(refreshed.token);
    }

    String? assignedSid;
    for (var attempt = 0; attempt < 6; attempt++) {
      assignedSid = await getMpvProperty(_player, 'sid');
      if (assignedSid != null &&
          assignedSid != 'no' &&
          assignedSid != 'auto' &&
          !_loadedExternalMpvIds.contains(assignedSid)) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }

    if (!mounted) return;
    setState(() {
      _activeExternalSubtitleId = sub.id;
      if (assignedSid != null && assignedSid != 'no' && assignedSid != 'auto') {
        _externalSubMpvIds[sub.id] = assignedSid;
        _loadedExternalMpvIds.add(assignedSid);
        _resolvedSubtitleTrackId = assignedSid;
      }
    });
    await _syncSubtitleVisibility();
  }

  Future<void> _sendProgressReport({bool forceComplete = false}) async {
    final itemId = _detail.item.id;
    final dur = _duration.inSeconds > 0
        ? _duration.inSeconds
        : (_activeSource.durationSec > 0
            ? _activeSource.durationSec
            : _detail.item.runtimeSec);
    final pos = forceComplete && dur > 0 ? dur : _position.inSeconds;
    if (pos <= 0 && !forceComplete) return;
    if (!forceComplete && pos == _lastReportedSec) return;

    _lastReportedSec = pos;
    _reportedProgress = true;
    try {
      await widget.session.api.reportProgress(
        itemId: itemId,
        positionSec: pos,
        durationSec: dur,
      );
    } catch (_) {
      // Ignore transient heartbeat errors during playback.
    }
  }

  MediaItem? get _nextEpisode {
    final eps = widget.siblingEpisodes;
    if (eps.isEmpty) return null;
    final idx = eps.indexWhere((e) => e.id == _detail.item.id);
    if (idx < 0 || idx + 1 >= eps.length) return null;
    return eps[idx + 1];
  }

  Future<void> _playNextEpisode() async {
    final nextEp = _nextEpisode;
    if (nextEp == null) return;
    await _sendProgressReport();
    setState(() => _initializing = true);
    try {
      final nextDetail = await widget.session.api.getItemDetail(nextEp.id);
      final src = nextDetail.primarySource;
      if (src == null) {
        throw Exception('下一集暂无可用片源');
      }
      _detail = nextDetail;
      await _openSource(
        src,
        seekSec: nextDetail.userData?.isWatched == true
            ? 0
            : (nextDetail.userData?.positionSec ?? 0),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _initializing = false;
      });
    }
  }

  void _scheduleHideControls() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _playing) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _scheduleHideLockButton() {
    _lockHintTimer?.cancel();
    _lockHintTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _screenLocked) {
        setState(() => _lockButtonVisible = false);
      }
    });
  }

  void _revealLockButtonBriefly() {
    setState(() => _lockButtonVisible = true);
    _scheduleHideLockButton();
  }

  Future<void> _applyOrientationPreference({bool? targetLandscape}) async {
    final pref = targetLandscape ?? _forcedLandscape;
    try {
      if (pref == null) {
        await SystemChrome.setPreferredOrientations(const []);
      } else if (pref) {
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      } else {
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.portraitUp,
        ]);
      }
    } catch (_) {}
  }

  Future<void> _toggleOrientation() async {
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final targetLandscape = !isLandscape;
    _forcedLandscape = targetLandscape;
    await _applyOrientationPreference(targetLandscape: targetLandscape);
    _scheduleHideControls();
  }

  Future<void> _toggleScreenLock() async {
    if (!_screenLocked) {
      final isLandscape =
          MediaQuery.orientationOf(context) == Orientation.landscape;
      await _applyOrientationPreference(targetLandscape: isLandscape);
      _hideControlsTimer?.cancel();
      setState(() {
        _screenLocked = true;
        _controlsVisible = false;
        _lockButtonVisible = true;
      });
      _scheduleHideLockButton();
    } else {
      _lockHintTimer?.cancel();
      await _applyOrientationPreference();
      setState(() {
        _screenLocked = false;
        _controlsVisible = true;
        _lockButtonVisible = true;
      });
      _scheduleHideControls();
    }
  }

  void _toggleControls() {
    if (_screenLocked) {
      if (_lockButtonVisible) {
        _lockHintTimer?.cancel();
        setState(() => _lockButtonVisible = false);
      } else {
        _revealLockButtonBriefly();
      }
      return;
    }
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) {
      _scheduleHideControls();
    }
  }

  void _seekRelative(int deltaSec) {
    final maxSec = _duration.inSeconds;
    final target = (_position.inSeconds + deltaSec).clamp(0, maxSec > 0 ? maxSec : 1 << 30);
    _relativeSeekDebounceTimer?.cancel();
    final token = _beginSeekLock(target);
    _relativeSeekDebounceTimer = Timer(
      const Duration(milliseconds: 180),
      () {
        if (!mounted || token != _seekToken) return;
        _dispatchSeek(target, token);
      },
    );
    _scheduleHideControls();
  }

  void _handleDoubleTap(double viewportWidth) {
    if (_screenLocked) {
      _revealLockButtonBriefly();
      return;
    }
    final dx = _doubleTapLocalPos?.dx ?? (viewportWidth / 2);
    final width = viewportWidth > 0 ? viewportWidth : MediaQuery.sizeOf(context).width;
    if (dx < width / 3) {
      _triggerDoubleTapSeek(-10);
    } else if (dx > width * 2 / 3) {
      _triggerDoubleTapSeek(10);
    } else {
      _doubleTapFeedbackTimer?.cancel();
      setState(() => _doubleTapSeekDelta = 0);
      _enginePlayOrPause();
      _scheduleHideControls();
    }
  }

  void _handleHorizontalDragStart(DragStartDetails details) {
    if (_screenLocked || _initializing || _duration <= Duration.zero) return;
    _dragStartX = details.localPosition.dx;
    _dragBaseSec = _position.inSeconds;
    _relativeSeekDebounceTimer?.cancel();
    ++_seekToken;
    _seekInFlight = false;
    setState(() {
      _dragSeekDeltaSec = 0;
      _dragSeekTargetSec = _dragBaseSec;
    });
    _scheduleHideControls();
  }

  void _handleHorizontalDragUpdate(
    DragUpdateDetails details,
    double viewportWidth,
  ) {
    if (_screenLocked || _initializing || _duration <= Duration.zero) return;
    final durSec = _duration.inSeconds;
    if (durSec <= 0) return;
    final width = viewportWidth > 0 ? viewportWidth : MediaQuery.sizeOf(context).width;
    final dx = details.localPosition.dx - _dragStartX;
    final fullSwipeSec = (durSec * 0.25).clamp(30.0, 180.0);
    final rawDelta = ((dx / width) * fullSwipeSec).round();
    final target = (_dragBaseSec + rawDelta).clamp(0, durSec);
    final actualDelta = target - _dragBaseSec;
    _scrubSecNotifier.value = target.toDouble();
    if (actualDelta != _dragSeekDeltaSec || target != _dragSeekTargetSec) {
      setState(() {
        _dragSeekDeltaSec = actualDelta;
        _dragSeekTargetSec = target;
      });
    }
    _scheduleHideControls();
  }

  Future<void> _handleHorizontalDragEnd(DragEndDetails details) async {
    final target = _dragSeekTargetSec;
    final delta = _dragSeekDeltaSec;
    setState(() {
      _dragSeekDeltaSec = 0;
      _dragSeekTargetSec = null;
    });
    if (target == null || delta == 0) {
      _scrubSecNotifier.value = null;
      return;
    }
    await _commitScrubSeek(target);
  }

  void _handleHorizontalDragCancel() {
    if (_dragSeekTargetSec == null && _dragSeekDeltaSec == 0) return;
    setState(() {
      _dragSeekDeltaSec = 0;
      _dragSeekTargetSec = null;
    });
    _scrubSecNotifier.value = null;
  }

  void _triggerDoubleTapSeek(int stepSec) {
    _seekRelative(stepSec);
    _doubleTapFeedbackTimer?.cancel();
    setState(() {
      if ((_doubleTapSeekDelta > 0 && stepSec < 0) ||
          (_doubleTapSeekDelta < 0 && stepSec > 0)) {
        _doubleTapSeekDelta = stepSec;
      } else {
        _doubleTapSeekDelta += stepSec;
      }
    });
    _doubleTapFeedbackTimer = Timer(const Duration(milliseconds: 850), () {
      if (mounted) {
        setState(() => _doubleTapSeekDelta = 0);
      }
    });
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.space) {
      _enginePlayOrPause();
      _scheduleHideControls();
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      _seekRelative(-10);
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.arrowRight) {
      _seekRelative(10);
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _engineSetVolume((_volume + 10).clamp(0, 100));
      _scheduleHideControls();
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.arrowDown) {
      _engineSetVolume((_volume - 10).clamp(0, 100));
      _scheduleHideControls();
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.keyM) {
      _engineSetVolume(_volume > 0 ? 0 : 100);
      _scheduleHideControls();
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.escape) {
      _exitPlayer();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _exitPlayer() async {
    await _sendProgressReport();
    if (mounted) {
      Navigator.of(context).pop(_reportedProgress);
    }
  }

  String _formatAudioTrackTitle(AudioTrack track) {
    final parts = <String>[
      if (track.title != null && track.title!.isNotEmpty) track.title!,
      if (track.language != null && track.language!.isNotEmpty)
        track.language!.toUpperCase(),
      if (track.codec != null && track.codec!.isNotEmpty)
        track.codec!.toUpperCase(),
      if (track.channels != null && track.channels!.isNotEmpty)
        track.channels!
      else if ((track.channelscount ?? 0) > 0)
        '${track.channelscount}ch',
    ];
    return parts.isEmpty ? '音轨 ${track.id}' : parts.join(' · ');
  }

  String _formatSubtitleTrackTitle(SubtitleTrack track) {
    final parts = <String>[
      if (track.title != null && track.title!.isNotEmpty) track.title!,
      if (track.language != null && track.language!.isNotEmpty)
        track.language!.toUpperCase(),
      if (track.codec != null && track.codec!.isNotEmpty)
        track.codec!.toUpperCase(),
    ];
    return parts.isEmpty ? '字幕 ${track.id}' : parts.join(' · ');
  }

  void _showAudioSheet() {
    if (_useExoPlayer) {
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: AppColors.surface,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Text(
                  '选择音轨 (ExoPlayer)',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (_exoAudioTracks.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    '暂无可切换音轨',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                )
              else
                for (final track in _exoAudioTracks)
                  ListTile(
                    leading: Icon(
                      track.selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: track.selected
                          ? AppColors.primary
                          : AppColors.textSecondary,
                    ),
                    title: Text(
                      track.displayLabel,
                      style: const TextStyle(color: AppColors.textPrimary),
                    ),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      await _exoController?.setAudioTrack(
                        track.groupIndex,
                        track.trackIndex,
                      );
                    },
                  ),
            ],
          ),
        ),
      );
      return;
    }
    final embedded = _tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final activeAudioId = _effectiveAudioTrackId();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Text(
                  '选择音轨与音频设置',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (embedded.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    '暂无可切换音轨',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                )
              else
                for (final track in embedded)
                  ListTile(
                    leading: Icon(
                      activeAudioId == track.id
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: activeAudioId == track.id
                          ? AppColors.primary
                          : AppColors.textSecondary,
                    ),
                    title: Text(
                      _formatAudioTrackTitle(track),
                      style: const TextStyle(color: AppColors.textPrimary),
                    ),
                    onTap: () {
                      setState(() => _resolvedAudioTrackId = track.id);
                      _player.setAudioTrack(track);
                      Navigator.of(ctx).pop();
                    },
                  ),
              const Divider(height: 16, color: Colors.white12),
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                title: const Text(
                  '立体声兼容输出',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: const Text(
                  '播放 5.1/7.1 多声道片源时若出现音频告警或无声，可开启强制混音为双声道',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                ),
                value: _stereoDownmix,
                onChanged: (v) async {
                  setState(() => _stereoDownmix = v);
                  setSheetState(() {});
                  await setMpvStereoDownmix(_player, v, reload: true);
                  await _saveAudioSyncPref(stereoDownmix: v);
                },
              ),
              if (Theme.of(context).platform == TargetPlatform.android) ...[
                const Divider(height: 16, color: Colors.white12),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '安卓音频输出驱动',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        '默认 OpenSL ES 更稳；若个别设备无声或仍存在固定延迟，可切换 AudioTrack 对比',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final option in const [
                            (AndroidAudioOut.opensles, 'OpenSL ES（默认）'),
                            (AndroidAudioOut.audiotrack, 'AudioTrack（备用）'),
                          ])
                            ChoiceChip(
                              label: Text(option.$2),
                              selected: _androidAudioOut == option.$1,
                              onSelected: (_) async {
                                final mode = option.$1;
                                setState(() => _androidAudioOut = mode);
                                setSheetState(() {});
                                await setMpvAndroidAudioOut(
                                  _player,
                                  mode,
                                  reload: true,
                                );
                                await _saveAudioSyncPref(androidAudioOut: mode);
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _showSubtitleSheet() {
    if (_useExoPlayer) {
      final hasSelected = _exoSubtitleTracks.any((t) => t.selected);
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: AppColors.surface,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Text(
                  '选择字幕 (ExoPlayer)',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ListTile(
                leading: Icon(
                  !hasSelected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: !hasSelected
                      ? AppColors.primary
                      : AppColors.textSecondary,
                ),
                title: const Text(
                  '关闭字幕',
                  style: TextStyle(color: AppColors.textPrimary),
                ),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await _exoController?.setSubtitleTrack(-1, -1);
                },
              ),
              if (_exoSubtitleTracks.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    '暂无可切换字幕',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                )
              else
                for (final track in _exoSubtitleTracks)
                  ListTile(
                    leading: Icon(
                      track.selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: track.selected
                          ? AppColors.primary
                          : AppColors.textSecondary,
                    ),
                    title: Text(
                      track.displayLabel,
                      style: const TextStyle(color: AppColors.textPrimary),
                    ),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      await _exoController?.setSubtitleTrack(
                        track.groupIndex,
                        track.trackIndex,
                      );
                    },
                  ),
            ],
          ),
        ),
      );
      return;
    }
    final external = _activeSource.externalSubtitles;
    final embedded = _tracks.subtitle
        .where(
          (t) =>
              t.id != 'auto' &&
              t.id != 'no' &&
              !t.uri &&
              !_loadedExternalMpvIds.contains(t.id),
        )
        .toList();
    final activeSubId = _effectiveSubtitleTrackId();

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Text(
                '选择字幕',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            ListTile(
              leading: Icon(
                activeSubId == 'no'
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
                color: activeSubId == 'no'
                    ? AppColors.primary
                    : AppColors.textSecondary,
              ),
              title: const Text('关闭字幕', style: TextStyle(color: AppColors.textPrimary)),
              onTap: () async {
                Navigator.of(ctx).pop();
                setState(() {
                  _activeExternalSubtitleId = null;
                  _resolvedSubtitleTrackId = 'no';
                });
                await _player.setSubtitleTrack(SubtitleTrack.no());
                await _syncSubtitleVisibility();
              },
            ),
            if (external.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 10, 20, 4),
                child: Text(
                  '外挂字幕',
                  style: TextStyle(color: AppColors.primary, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              for (final sub in external)
                ListTile(
                  leading: Icon(
                    _activeExternalSubtitleId == sub.id ||
                            (_externalSubMpvIds[sub.id] != null &&
                                activeSubId == _externalSubMpvIds[sub.id])
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: _activeExternalSubtitleId == sub.id ||
                            (_externalSubMpvIds[sub.id] != null &&
                                activeSubId == _externalSubMpvIds[sub.id])
                        ? AppColors.primary
                        : AppColors.textSecondary,
                  ),
                  title: Text(
                    sub.displayLabel,
                    style: const TextStyle(color: AppColors.textPrimary),
                  ),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    try {
                      await _selectExternalSubtitle(sub);
                    } catch (e) {
                      _showWarningMessage('ext_sub_error', '外挂字幕加载失败：$e');
                    }
                  },
                ),
            ],
            if (embedded.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 10, 20, 4),
                child: Text(
                  '内封字幕',
                  style: TextStyle(color: AppColors.primary, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              for (final track in embedded)
                ListTile(
                  leading: Icon(
                    _activeExternalSubtitleId == null && activeSubId == track.id
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: _activeExternalSubtitleId == null &&
                            activeSubId == track.id
                        ? AppColors.primary
                        : AppColors.textSecondary,
                  ),
                  title: Text(
                    _formatSubtitleTrackTitle(track),
                    style: const TextStyle(color: AppColors.textPrimary),
                  ),
                  onTap: () async {
                    final isBitmap = _isBitmapSubtitleTrack(track);
                    Navigator.of(ctx).pop();
                    setState(() {
                      _activeExternalSubtitleId = null;
                      _resolvedSubtitleTrackId = track.id;
                    });
                    await _player.setSubtitleTrack(track);
                    if (!shouldEnableLibass()) {
                      await setMpvSubVisibility(_player, isBitmap);
                    }
                    await _syncSubtitleVisibility();
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }

  void _showSourceAndRateSheet() {
    final sources = _detail.playableSources;
    const rates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                '播放倍速',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final r in rates)
                    ChoiceChip(
                      label: Text('${r}x'),
                      selected: (_rate - r).abs() < 0.01,
                      onSelected: (_) {
                        _engineSetRate(r);
                        Navigator.of(ctx).pop();
                      },
                    ),
                ],
              ),
              if (isAndroidExoSupported()) ...[
                const SizedBox(height: 20),
                Text(
                  '播放内核 (Android) · 当前：${_useExoPlayer ? "ExoPlayer (Media3)" : "mpv (media_kit)"}',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  '自动模式在遇到蓝光 PGS/DVD 位图字幕时会自动切换到 ExoPlayer 以正常渲染字幕',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final opt in const [
                      (AndroidPlayerEngine.auto, '自动（推荐）'),
                      (AndroidPlayerEngine.exo, 'ExoPlayer (支持 PGS)'),
                      (AndroidPlayerEngine.mpv, 'mpv (media_kit)'),
                    ])
                      ChoiceChip(
                        label: Text(opt.$2),
                        selected: _androidEngine == opt.$1,
                        onSelected: (_) async {
                          final next = opt.$1;
                          final curSec = _position.inSeconds;
                          setState(() => _androidEngine = next);
                          await _saveAudioSyncPref(androidEngine: next);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          await _openSource(
                            _activeSource,
                            bdmvFile: _activeBdmvFile,
                            seekSec: curSec,
                          );
                        },
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  const Text(
                    '音画同步微调',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${_audioDelaySec >= 0 ? '+' : ''}${_audioDelaySec.toStringAsFixed(2)}s',
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                '声音比画面快请点「+」（如 +0.1s/+0.2s），调整会自动保存',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final delta in const [-0.2, -0.05, 0.0, 0.05, 0.1, 0.2])
                    OutlinedButton(
                      onPressed: () async {
                        final raw = delta == 0.0
                            ? 0.0
                            : (_audioDelaySec + delta).clamp(-3.0, 3.0);
                        final next = (raw * 100).round() / 100;
                        setState(() => _audioDelaySec = next);
                        setSheetState(() {});
                        await setMpvAudioDelay(_player, next);
                        await _saveAudioSyncPref(audioDelay: next);
                      },
                      child: Text(
                        delta == 0.0
                            ? '归零'
                            : '${delta > 0 ? '+' : ''}${delta.abs() < 0.09 ? delta.toStringAsFixed(2) : delta.toStringAsFixed(1)}s',
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                '视频解码模式',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '默认「同步优先」避免硬解画面滞后；若 4K 高码率卡顿可切「直通高性能」',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in const [
                    (HwdecMode.copySafe, '同步优先（推荐）'),
                    (HwdecMode.zeroCopy, '直通高性能'),
                    (HwdecMode.software, '软件解码'),
                  ])
                    ChoiceChip(
                      label: Text(option.$2),
                      selected: _hwdecMode == option.$1,
                      onSelected: (_) async {
                        final mode = option.$1;
                        setState(() => _hwdecMode = mode);
                        setSheetState(() {});
                        await setMpvHwdecMode(_player, mode);
                        await _saveAudioSyncPref(hwdecMode: mode);
                      },
                    ),
                ],
              ),
            if (sources.length > 1) ...[
              const SizedBox(height: 20),
              const Text(
                '切换片源版本',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              for (final src in sources)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    src.id == _activeSource.id
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: src.id == _activeSource.id
                        ? AppColors.primary
                        : AppColors.textSecondary,
                  ),
                  title: Text(
                    src.displayTitle,
                    style: const TextStyle(color: AppColors.textPrimary),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _openSource(src, seekSec: _position.inSeconds);
                  },
                ),
            ],
            if (_bdmvManifest != null &&
                _bdmvManifest!.videoStreams.length > 1) ...[
              const SizedBox(height: 20),
              Text(
                _activeSource.isIso ? 'ISO 镜像内部视频流' : 'BDMV 原盘流 (.m2ts)',
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              for (final f in _bdmvManifest!.videoStreams.take(8))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    f.relPath == _activeBdmvFile?.relPath
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: f.relPath == _activeBdmvFile?.relPath
                        ? AppColors.primary
                        : AppColors.textSecondary,
                  ),
                  title: Text(
                    f.relPath,
                    style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
                  ),
                  subtitle: Text(
                    formatBytes(f.size),
                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _openSource(_activeSource, bdmvFile: f, seekSec: 0);
                  },
                ),
            ],
          ],
        ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = _detail.item;
    final title = item.isEpisode
        ? '${item.episodeCode} · ${item.title}'
        : item.title;

    final maxSec = _duration.inSeconds > 0 ? _duration.inSeconds.toDouble() : 1.0;
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_screenLocked) {
          _revealLockButtonBriefly();
          return;
        }
        _exitPlayer();
      },
      child: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: MouseRegion(
            onHover: (_) {
              if (_screenLocked) {
                _revealLockButtonBriefly();
                return;
              }
              if (!_controlsVisible) {
                setState(() => _controlsVisible = true);
              }
              _scheduleHideControls();
            },
            child: LayoutBuilder(
              builder: (context, constraints) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggleControls,
                onDoubleTapDown: (details) {
                  _doubleTapLocalPos = details.localPosition;
                },
                onDoubleTap: () => _handleDoubleTap(constraints.maxWidth),
                onHorizontalDragStart: _handleHorizontalDragStart,
                onHorizontalDragUpdate: (details) =>
                    _handleHorizontalDragUpdate(details, constraints.maxWidth),
                onHorizontalDragEnd: _handleHorizontalDragEnd,
                onHorizontalDragCancel: _handleHorizontalDragCancel,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned.fill(
                      child: _useExoPlayer
                          ? IgnorePointer(
                              child: ExoPlayerSurface(
                                key: const ValueKey('exo_player_surface'),
                                onControllerCreated: _attachExoController,
                              ),
                            )
                          : Center(
                              child: RepaintBoundary(
                                child: Video(
                                  controller: _videoController,
                                  controls: NoVideoControls,
                                  subtitleViewConfiguration:
                                      buildSubtitleViewConfig(),
                                ),
                              ),
                            ),
                    ),
                    if (_dragSeekTargetSec != null &&
                        _dragSeekDeltaSec != 0 &&
                        _error == null)
                      IgnorePointer(
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.68),
                              borderRadius: BorderRadius.circular(28),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.18),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _dragSeekDeltaSec > 0
                                      ? Icons.fast_forward_rounded
                                      : Icons.fast_rewind_rounded,
                                  color: Colors.white,
                                  size: 24,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${_dragSeekDeltaSec > 0 ? "+" : ""}${_dragSeekDeltaSec}s · ${formatDurationSec(_dragSeekTargetSec!)} / ${formatDurationSec(_duration.inSeconds)}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (_initializing || (_buffering && _error == null))
                      const Center(
                        child: CircularProgressIndicator(color: AppColors.primary),
                      ),
                    if (_doubleTapSeekDelta != 0 && _error == null)
                      Positioned(
                        left: _doubleTapSeekDelta < 0 ? 36 : null,
                        right: _doubleTapSeekDelta > 0 ? 36 : null,
                        top: 0,
                        bottom: 0,
                        child: IgnorePointer(
                          child: Center(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 160),
                              child: Container(
                                key: ValueKey(_doubleTapSeekDelta),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.62),
                                  borderRadius: BorderRadius.circular(28),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.16),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_doubleTapSeekDelta < 0) ...[
                                      const Icon(
                                        Icons.fast_rewind_rounded,
                                        color: Colors.white,
                                        size: 24,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        '快退 ${_doubleTapSeekDelta.abs()} 秒',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ] else ...[
                                      Text(
                                        '快进 $_doubleTapSeekDelta 秒',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      const Icon(
                                        Icons.fast_forward_rounded,
                                        color: Colors.white,
                                        size: 24,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  if (_warningBanner != null && _error == null)
                    Positioned(
                      top: MediaQuery.paddingOf(context).top + 56,
                      left: 20,
                      right: 20,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Material(
                            color: Colors.transparent,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xD91A1D26),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: Colors.amberAccent.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.warning_amber_rounded,
                                    color: Colors.amberAccent,
                                    size: 16,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      _warningBanner!,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  InkWell(
                                    onTap: () {
                                      _warningDismissTimer?.cancel();
                                      setState(() => _warningBanner = null);
                                    },
                                    child: const Padding(
                                      padding: EdgeInsets.all(2),
                                      child: Icon(
                                        Icons.close_rounded,
                                        color: Colors.white70,
                                        size: 15,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_error != null)
                    Center(
                      child: Container(
                        margin: const EdgeInsets.all(24),
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: AppColors.surface.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.danger),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              color: AppColors.danger,
                              size: 42,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: AppColors.textPrimary),
                            ),
                            const SizedBox(height: 16),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                OutlinedButton(
                                  onPressed: _exitPlayer,
                                  child: const Text('返回'),
                                ),
                                const SizedBox(width: 12),
                                FilledButton(
                                  onPressed: () => _openSource(
                                    _activeSource,
                                    bdmvFile: _activeBdmvFile,
                                  ),
                                  child: const Text('重试播放'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  RepaintBoundary(
                    child: AnimatedOpacity(
                      opacity: _controlsVisible ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 220),
                    child: IgnorePointer(
                      ignoring: !_controlsVisible,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withValues(alpha: 0.72),
                              Colors.transparent,
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.82),
                            ],
                          ),
                        ),
                        child: SafeArea(
                          child: Column(
                            children: [
                              // Top bar
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                child: Row(
                                  children: [
                                    IconButton(
                                      onPressed: _exitPlayer,
                                      icon: const Icon(
                                        Icons.arrow_back_rounded,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 16,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Text(
                                            _activeSource.displayTitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white70,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (_nextEpisode != null)
                                      TextButton.icon(
                                        onPressed: _playNextEpisode,
                                        icon: const Icon(
                                          Icons.skip_next_rounded,
                                          color: Colors.white,
                                        ),
                                        label: Text(
                                          '下一集 (${_nextEpisode!.episodeCode})',
                                          style: const TextStyle(
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const Spacer(),
                              // Bottom controls
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  0,
                                  16,
                                  12,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    RepaintBoundary(
                                      child: _PlaybackProgressBar(
                                        maxSec: maxSec,
                                        durationSec: _duration.inSeconds,
                                        positionNotifier: _positionNotifier,
                                        positionSecNotifier:
                                            _positionSecNotifier,
                                        scrubSecNotifier: _scrubSecNotifier,
                                        timeListenable: _timeListenable,
                                        sliderListenable: _sliderListenable,
                                        onScrubStart: _handleScrubStart,
                                        onScrubActivity: _scheduleHideControls,
                                        onSeekCommit: _commitScrubSeek,
                                      ),
                                    ),
                                    Row(
                                      children: [
                                        IconButton(
                                          tooltip: _playing ? '暂停' : '播放',
                                          onPressed: () {
                                            _enginePlayOrPause();
                                            _scheduleHideControls();
                                          },
                                          icon: Icon(
                                            _playing
                                                ? Icons.pause_rounded
                                                : Icons.play_arrow_rounded,
                                            color: Colors.white,
                                            size: 30,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: '快退 10 秒',
                                          onPressed: () => _seekRelative(-10),
                                          icon: const Icon(
                                            Icons.replay_10_rounded,
                                            color: Colors.white,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: '快进 10 秒',
                                          onPressed: () => _seekRelative(10),
                                          icon: const Icon(
                                            Icons.forward_10_rounded,
                                            color: Colors.white,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: _volume > 0 ? '静音' : '取消静音',
                                          onPressed: () {
                                            _engineSetVolume(
                                              _volume > 0 ? 0 : 100,
                                            );
                                            _scheduleHideControls();
                                          },
                                          icon: Icon(
                                            _volume <= 0
                                                ? Icons.volume_off_rounded
                                                : Icons.volume_up_rounded,
                                            color: Colors.white,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Align(
                                            alignment: Alignment.centerRight,
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: Alignment.centerRight,
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  TextButton.icon(
                                                    style: TextButton.styleFrom(
                                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                                      minimumSize: Size.zero,
                                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                    ),
                                                    onPressed: _showAudioSheet,
                                                    icon: const Icon(
                                                      Icons.audiotrack_rounded,
                                                      color: Colors.white,
                                                      size: 18,
                                                    ),
                                                    label: const Text(
                                                      '音轨',
                                                      style: TextStyle(color: Colors.white),
                                                    ),
                                                  ),
                                                  TextButton.icon(
                                                    style: TextButton.styleFrom(
                                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                                      minimumSize: Size.zero,
                                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                    ),
                                                    onPressed: _showSubtitleSheet,
                                                    icon: const Icon(
                                                      Icons.subtitles_outlined,
                                                      color: Colors.white,
                                                      size: 18,
                                                    ),
                                                    label: const Text(
                                                      '字幕',
                                                      style: TextStyle(color: Colors.white),
                                                    ),
                                                  ),
                                                  TextButton.icon(
                                                    style: TextButton.styleFrom(
                                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                                      minimumSize: Size.zero,
                                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                    ),
                                                    onPressed: _showSourceAndRateSheet,
                                                    icon: const Icon(
                                                      Icons.tune_rounded,
                                                      color: Colors.white,
                                                      size: 18,
                                                    ),
                                                    label: Text(
                                                      '${_rate}x',
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                      ),
                                                    ),
                                                  ),
                                                  IconButton(
                                                    tooltip: isLandscape ? '切换为竖屏' : '切换为横屏',
                                                    onPressed: _toggleOrientation,
                                                    icon: Icon(
                                                      isLandscape
                                                          ? Icons.stay_current_portrait_rounded
                                                          : Icons.stay_current_landscape_rounded,
                                                      color: Colors.white,
                                                      size: 20,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      ),
                    ),
                  ),
                  if ((_controlsVisible || (_screenLocked && _lockButtonVisible)) &&
                      _error == null)
                    Positioned(
                      left: 16,
                      top: 0,
                      bottom: 0,
                      child: SafeArea(
                        child: Center(
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(24),
                              onTap: _toggleScreenLock,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                padding: EdgeInsets.symmetric(
                                  horizontal: _screenLocked ? 12 : 10,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.56),
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(
                                    color: _screenLocked
                                        ? AppColors.primary.withValues(alpha: 0.8)
                                        : Colors.white.withValues(alpha: 0.22),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _screenLocked
                                          ? Icons.lock_rounded
                                          : Icons.lock_open_rounded,
                                      color: _screenLocked
                                          ? AppColors.primary
                                          : Colors.white,
                                      size: 20,
                                    ),
                                    if (_screenLocked) ...[
                                      const SizedBox(width: 6),
                                      const Text(
                                        '已锁屏 · 点击解锁',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
    );
  }
}

/// Isolated progress bar + timecode row so sub-second slider ticks and second
/// labels repaint independently from the video surface and overlay chrome.
class _PlaybackProgressBar extends StatelessWidget {
  const _PlaybackProgressBar({
    required this.maxSec,
    required this.durationSec,
    required this.positionNotifier,
    required this.positionSecNotifier,
    required this.scrubSecNotifier,
    required this.timeListenable,
    required this.sliderListenable,
    required this.onScrubStart,
    required this.onScrubActivity,
    required this.onSeekCommit,
  });

  final double maxSec;
  final int durationSec;
  final ValueNotifier<Duration> positionNotifier;
  final ValueNotifier<int> positionSecNotifier;
  final ValueNotifier<double?> scrubSecNotifier;
  final Listenable timeListenable;
  final Listenable sliderListenable;
  final ValueChanged<double> onScrubStart;
  final VoidCallback onScrubActivity;
  final Future<void> Function(int targetSec) onSeekCommit;

  @override
  Widget build(BuildContext context) {
    final canSeek = durationSec > 0;
    final safeMaxSec = canSeek ? maxSec : 1.0;
    final maxTextSec = canSeek ? durationSec : 1 << 30;
    return Row(
      children: [
        ListenableBuilder(
          listenable: timeListenable,
          builder: (context, _) {
            final scrub = scrubSecNotifier.value;
            final shownSec = (scrub != null
                    ? scrub.round()
                    : positionSecNotifier.value)
                .clamp(0, maxTextSec);
            return Text(
              formatDurationSec(shownSec),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            );
          },
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: AppColors.primary,
              inactiveTrackColor: Colors.white24,
              thumbColor: AppColors.primary,
              trackHeight: 3.5,
            ),
            child: ListenableBuilder(
              listenable: sliderListenable,
              builder: (context, _) {
                final rawPos = scrubSecNotifier.value ??
                    (positionNotifier.value.inMilliseconds / 1000.0);
                final posSec = canSeek ? rawPos.clamp(0.0, safeMaxSec) : 0.0;
                return Slider(
                  value: posSec,
                  min: 0,
                  max: safeMaxSec,
                  onChangeStart: canSeek ? onScrubStart : null,
                  onChanged: canSeek
                      ? (v) {
                          scrubSecNotifier.value = v;
                          onScrubActivity();
                        }
                      : null,
                  onChangeEnd:
                      canSeek ? (v) => onSeekCommit(v.round()) : null,
                );
              },
            ),
          ),
        ),
        Text(
          formatDurationSec(durationSec),
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 12,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
