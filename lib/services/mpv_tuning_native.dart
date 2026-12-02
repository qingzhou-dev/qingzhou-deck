import 'dart:io';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

VideoControllerConfiguration buildVideoControllerConfig() {
  if (Platform.isAndroid) {
    return const VideoControllerConfiguration(
      hwdec: 'mediacodec,mediacodec-copy,no',
    );
  }
  return const VideoControllerConfiguration();
}

Future<void> configurePlayerAvSync(Player player) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;

  try {
    if (Platform.isAndroid) {
      // Prefer AudioTrack over OpenSL ES for accurate hardware clock A/V sync.
      await platform.setProperty('ao', 'audiotrack,opensles');
    }
    // Safely negotiate / downmix multi-channel tracks to hardware-supported channels.
    await platform.setProperty('audio-channels', 'auto-safe');
    await platform.setProperty('video-sync', 'audio');
    await platform.setProperty('autosync', '30');
    await platform.setProperty('hr-seek-framedrop', 'yes');
    await platform.setProperty('framedrop', 'vo');
  } catch (_) {
    // Ignore unsupported mpv properties on older builds.
  }
}

Future<void> setMpvAudioDelay(Player player, double delaySeconds) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  try {
    await platform.setProperty(
      'audio-delay',
      delaySeconds.toStringAsFixed(2),
    );
  } catch (_) {}
}

Future<void> setMpvHardwareDecoding(Player player, bool enabled) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  try {
    final value = enabled
        ? (Platform.isAndroid ? 'mediacodec,mediacodec-copy,no' : 'auto')
        : 'no';
    await platform.setProperty('hwdec', value);
  } catch (_) {}
}

Future<void> setMpvStereoDownmix(Player player, bool stereoOnly) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  try {
    await platform.setProperty(
      'audio-channels',
      stereoOnly ? 'stereo' : 'auto-safe',
    );
  } catch (_) {}
}
