import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'mpv_tuning_types.dart';

VideoControllerConfiguration buildVideoControllerConfig({
  HwdecMode hwdecMode = HwdecMode.copySafe,
}) {
  return const VideoControllerConfiguration();
}

Future<void> configurePlayerAvSync(
  Player player, {
  AndroidAudioOut androidAudioOut = AndroidAudioOut.opensles,
}) async {}

Future<void> setMpvAndroidAudioOut(Player player, AndroidAudioOut mode) async {}

Future<void> setMpvAudioDelay(Player player, double seconds) async {}

Future<void> setMpvHwdecMode(Player player, HwdecMode mode) async {}

Future<void> setMpvHardwareDecoding(Player player, bool enabled) async {}

Future<void> setMpvStereoDownmix(Player player, bool enabled) async {}
