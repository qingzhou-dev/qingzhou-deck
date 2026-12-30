import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'mpv_tuning_types.dart';

/// Enable libass on desktop and iOS where system fonts are natively available.
/// On Android, keep Flutter's SubtitleView for text subtitles so CJK fonts always render reliably,
/// while selectively toggling mpv's `sub-visibility` for bitmap subtitles (PGS/DVD).
bool shouldEnableLibass() => !Platform.isAndroid;

SubtitleViewConfiguration buildSubtitleViewConfig() {
  return const SubtitleViewConfiguration(
    style: TextStyle(
      height: 1.35,
      fontSize: 34.0,
      color: Color(0xFFFFFFFF),
      fontWeight: FontWeight.w600,
      backgroundColor: Color(0x00000000),
      shadows: [
        Shadow(offset: Offset(0, 1.5), blurRadius: 4.0, color: Color(0xE6000000)),
        Shadow(offset: Offset(1.0, 0), blurRadius: 3.0, color: Color(0xCC000000)),
        Shadow(offset: Offset(-1.0, 0), blurRadius: 3.0, color: Color(0xCC000000)),
      ],
    ),
    padding: EdgeInsets.fromLTRB(20.0, 0.0, 20.0, 28.0),
  );
}

String _hwdecStringForMode(HwdecMode mode) {
  if (!Platform.isAndroid) {
    return switch (mode) {
      HwdecMode.copySafe => 'auto-safe',
      HwdecMode.zeroCopy => 'auto',
      HwdecMode.software => 'no',
    };
  }
  return switch (mode) {
    HwdecMode.copySafe => 'mediacodec-copy,mediacodec,no',
    HwdecMode.zeroCopy => 'mediacodec,mediacodec-copy,no',
    HwdecMode.software => 'no',
  };
}

VideoControllerConfiguration buildVideoControllerConfig({
  HwdecMode hwdecMode = HwdecMode.copySafe,
}) {
  if (Platform.isAndroid) {
    return VideoControllerConfiguration(
      hwdec: _hwdecStringForMode(hwdecMode),
    );
  }
  return const VideoControllerConfiguration();
}

Future<void> configurePlayerAvSync(
  Player player, {
  AndroidAudioOut androidAudioOut = AndroidAudioOut.opensles,
  double audioDelaySec = 0.0,
  bool stereoDownmix = false,
  HwdecMode hwdecMode = HwdecMode.copySafe,
}) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  await platform.setProperty('video-sync', 'audio');
  // Smooth averaging window (30) avoids frame-pacing jitter from Android audio clock noise.
  await platform.setProperty('autosync', '30');
  await platform.setProperty('video-latency-hacks', 'no');
  await platform.setProperty('framedrop', 'vo');
  await platform.setProperty('hr-seek-framedrop', 'no');
  await platform.setProperty('demuxer-readahead-secs', '30');
  await platform.setProperty('cache-secs', '60');
  await platform.setProperty('sub-codepage', 'auto');
  await platform.setProperty('hwdec', _hwdecStringForMode(hwdecMode));
  await platform.setProperty('audio-channels', stereoDownmix ? 'stereo' : 'auto-safe');
  await platform.setProperty('audio-delay', audioDelaySec.toStringAsFixed(2));
  if (Platform.isAndroid) {
    await setMpvAndroidAudioOut(player, androidAudioOut);
  }
}

Future<void> setMpvAndroidAudioOut(
  Player player,
  AndroidAudioOut mode, {
  bool reload = false,
}) async {
  if (!Platform.isAndroid) return;
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  final ao = switch (mode) {
    AndroidAudioOut.opensles => 'opensles,audiotrack',
    AndroidAudioOut.audiotrack => 'audiotrack,opensles',
  };
  await platform.setProperty('ao', ao);
  if (reload) {
    await reloadMpvAudio(player);
  }
}

Future<void> reloadMpvAudio(Player player) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  try {
    await platform.command(['ao-reload']);
  } catch (_) {
    // Ignore if active stream has not opened an audio output yet.
  }
}

Future<void> setMpvAudioDelay(Player player, double seconds) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  await platform.setProperty('audio-delay', seconds.toStringAsFixed(2));
}

Future<void> setMpvHwdecMode(Player player, HwdecMode mode) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  await platform.setProperty('hwdec', _hwdecStringForMode(mode));
}

Future<void> setMpvHardwareDecoding(Player player, bool enabled) async {
  await setMpvHwdecMode(
    player,
    enabled ? HwdecMode.copySafe : HwdecMode.software,
  );
}

Future<void> setMpvStereoDownmix(
  Player player,
  bool enabled, {
  bool reload = false,
}) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  await platform.setProperty('audio-channels', enabled ? 'stereo' : 'auto-safe');
  if (reload) {
    await reloadMpvAudio(player);
  }
}

Future<String?> getMpvProperty(Player player, String name) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return null;
  try {
    final val = (await platform.getProperty(name)).trim();
    return val.isEmpty ? null : val;
  } catch (_) {
    return null;
  }
}

Future<void> setMpvSubVisibility(Player player, bool visible) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  try {
    // On Android, blend bitmap subtitles (PGS/DVD) into the video output texture
    // because media_kit_video's SurfaceTexture pipeline can drop unblended OSD overlays.
    if (Platform.isAndroid) {
      await platform.setProperty('blend-subtitles', visible ? 'yes' : 'no');
    }
    await platform.setProperty('sub-visibility', visible ? 'yes' : 'no');
  } catch (_) {}
}
