import 'package:flutter/painting.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'mpv_tuning_types.dart';

bool shouldEnableLibass() => false;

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

VideoControllerConfiguration buildVideoControllerConfig({
  HwdecMode hwdecMode = HwdecMode.copySafe,
}) {
  return const VideoControllerConfiguration();
}

Future<void> configurePlayerAvSync(
  Player player, {
  AndroidAudioOut androidAudioOut = AndroidAudioOut.opensles,
  double audioDelaySec = 0.0,
  bool stereoDownmix = false,
  HwdecMode hwdecMode = HwdecMode.copySafe,
}) async {}

Future<void> setMpvAndroidAudioOut(
  Player player,
  AndroidAudioOut mode, {
  bool reload = false,
}) async {}

Future<void> reloadMpvAudio(Player player) async {}

Future<void> setMpvAudioDelay(Player player, double seconds) async {}

Future<void> setMpvHwdecMode(Player player, HwdecMode mode) async {}

Future<void> setMpvHardwareDecoding(Player player, bool enabled) async {}

Future<void> setMpvStereoDownmix(
  Player player,
  bool enabled, {
  bool reload = false,
}) async {}

Future<String?> getMpvProperty(Player player, String name) async => null;

Future<void> setMpvSubVisibility(Player player, bool visible) async {}
