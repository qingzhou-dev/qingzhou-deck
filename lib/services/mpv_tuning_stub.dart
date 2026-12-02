import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

VideoControllerConfiguration buildVideoControllerConfig() =>
    const VideoControllerConfiguration();

Future<void> configurePlayerAvSync(Player player) async {}

Future<void> setMpvAudioDelay(Player player, double delaySeconds) async {}

Future<void> setMpvHardwareDecoding(Player player, bool enabled) async {}

Future<void> setMpvStereoDownmix(Player player, bool stereoOnly) async {}
