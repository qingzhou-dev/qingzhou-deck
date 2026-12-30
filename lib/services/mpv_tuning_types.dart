enum HwdecMode {
  /// Default sync-friendly hardware decode (`mediacodec-copy` on Android) so frames
  /// pass through mpv's standard video queue without SurfaceTexture buffer lag.
  copySafe,

  /// Zero-copy Surface hardware decode (`mediacodec` first) for lower power / 4K,
  /// though some SoCs add 100-300ms display pipeline lag.
  zeroCopy,

  /// Pure software decoding (`no`).
  software,
}

enum AndroidAudioOut {
  /// OpenSL ES first (media_kit's stable Android default, avoids early AudioTrack clock drift/errors).
  opensles,

  /// AudioTrack first (lower hardware latency on some devices).
  audiotrack,
}

enum AndroidPlayerEngine {
  /// Auto-select: use ExoPlayer (Media3) when the source only has embedded bitmap subtitles (PGS/DVD),
  /// otherwise use mpv (media_kit).
  auto,

  /// Always use mpv (media_kit).
  mpv,

  /// Always use AndroidX Media3 (ExoPlayer) with native PGS bitmap subtitle rendering.
  exo,
}
