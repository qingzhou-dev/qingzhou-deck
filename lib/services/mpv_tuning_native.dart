import 'dart:io';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'mpv_tuning_types.dart';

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
  if (Platform.isAndroid) {
    await setMpvAndroidAudioOut(player, androidAudioOut);
  }
}

Future<void> setMpvAndroidAudioOut(Player player, AndroidAudioOut mode) async {
  if (!Platform.isAndroid) return;
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  final ao = switch (mode) {
    AndroidAudioOut.opensles => 'opensles,audiotrack',
    AndroidAudioOut.audiotrack => 'audiotrack,opensles',
  };
  await platform.setProperty('ao', ao);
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

Future<void> setMpvStereoDownmix(Player player, bool enabled) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  await platform.setProperty('audio-channels', enabled ? 'stereo' : 'auto-safe');
}
