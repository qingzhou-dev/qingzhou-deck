package dev.qingzhou.dock

import android.content.Context
import android.graphics.Color
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.TrackGroup
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.Extractor
import androidx.media3.extractor.ExtractorInput
import androidx.media3.extractor.ExtractorOutput
import androidx.media3.extractor.ExtractorsFactory
import androidx.media3.extractor.PositionHolder
import androidx.media3.extractor.SeekMap
import androidx.media3.extractor.TrackOutput
import androidx.media3.extractor.mkv.MatroskaExtractor
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.CaptionStyleCompat
import androidx.media3.ui.PlayerView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class ExoPlayerViewFactory(
    private val messenger: BinaryMessenger,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        return ExoPlayerPlatformView(context, viewId, messenger)
    }
}

@OptIn(UnstableApi::class)
class ExoPlayerPlatformView(
    private val context: Context,
    viewId: Int,
    messenger: BinaryMessenger,
) : PlatformView, MethodChannel.MethodCallHandler, EventChannel.StreamHandler, Player.Listener {

    private val methodChannel = MethodChannel(messenger, "dev.qingzhou.dock/exoplayer_$viewId")
    private val eventChannel = EventChannel(messenger, "dev.qingzhou.dock/exoplayer_events_$viewId")
    private var eventSink: EventChannel.EventSink? = null

    private val mainHandler = Handler(Looper.getMainLooper())
    private var disposed = false

    private val trackSelector = DefaultTrackSelector(context).apply {
        parameters = buildUponParameters()
            .setPreferredTextLanguages("zh", "chi", "zho", "zh-Hans", "zh-CN", "zh-Hant")
            .build()
    }

    private val userAgent = "QingzhouDeck/ExoPlayer"

    private val httpFactory = DefaultHttpDataSource.Factory()
        .setAllowCrossProtocolRedirects(true)
        .setConnectTimeoutMs(15_000)
        .setReadTimeoutMs(30_000)
        .setUserAgent(userAgent)

    private val extractorsFactory = ExtractorsFactory {
        DefaultExtractorsFactory().createExtractors().map { ext ->
            if (ext is MatroskaExtractor) {
                ChainedSeekHeadMatroskaWrapper(ext, { currentUrl }, userAgent)
            } else {
                ext
            }
        }.toTypedArray()
    }

    private var lastError: String? = null

    private val renderersFactory = DefaultRenderersFactory(context)
        .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_OFF)
        .setEnableDecoderFallback(true)

    private val exoPlayer: ExoPlayer = ExoPlayer.Builder(context, renderersFactory)
        .setMediaSourceFactory(DefaultMediaSourceFactory(httpFactory, extractorsFactory))
        .setTrackSelector(trackSelector)
        .build()
        .apply {
            setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(C.USAGE_MEDIA)
                    .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
                    .build(),
                true,
            )
            addListener(this@ExoPlayerPlatformView)
        }

    private fun inflatePlayerView(ctx: Context): PlayerView {
        return try {
            LayoutInflater.from(ctx)
                .inflate(R.layout.qingzhou_exo_player_view, null, false) as PlayerView
        } catch (t: Throwable) {
            Log.e("ExoPlayerView", "Failed to inflate qingzhou_exo_player_view.xml; falling back", t)
            lastError = "PlayerView inflate failed: ${t.localizedMessage ?: t.javaClass.simpleName}"
            PlayerView(ctx)
        }
    }

    private val playerView: PlayerView = inflatePlayerView(context).apply {
        useController = false
        setShowBuffering(PlayerView.SHOW_BUFFERING_NEVER)
        resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
        setBackgroundColor(Color.BLACK)
        keepScreenOn = true
        subtitleView?.apply {
            setStyle(
                CaptionStyleCompat(
                    Color.WHITE,
                    Color.TRANSPARENT,
                    Color.TRANSPARENT,
                    CaptionStyleCompat.EDGE_TYPE_DROP_SHADOW,
                    Color.BLACK,
                    null,
                ),
            )
            setApplyEmbeddedStyles(true)
            setApplyEmbeddedFontSizes(true)
        }
        player = exoPlayer
    }

    private val rootView: FrameLayout = FrameLayout(context).apply {
        setBackgroundColor(Color.BLACK)
        layoutParams = ViewGroup.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT,
        )
        addView(
            playerView,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            ),
        )
    }

    @Volatile
    private var currentUrl: String? = null
    private var currentExternalSubs: MutableList<MediaItem.SubtitleConfiguration> = mutableListOf()
    private var currentTracks: Tracks = Tracks.EMPTY

    private val tickRunnable = object : Runnable {
        override fun run() {
            if (disposed) return
            emitState()
            mainHandler.postDelayed(this, 250L)
        }
    }

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
        mainHandler.post(tickRunnable)
    }

    override fun getView(): View = rootView

    override fun dispose() {
        if (disposed) return
        disposed = true
        mainHandler.removeCallbacksAndMessages(null)
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        eventSink = null
        playerView.player = null
        exoPlayer.removeListener(this)
        exoPlayer.release()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        emitState()
        emitTracks(currentTracks)
        lastError?.let { err ->
            events?.success(mapOf("type" to "error", "message" to err))
        }
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (disposed) {
            result.error("DISPOSED", "ExoPlayer view is disposed", null)
            return
        }
        when (call.method) {
            "open" -> {
                val url = call.argument<String>("url") ?: ""
                if (url.isBlank()) {
                    result.error("INVALID_URL", "Stream URL is empty", null)
                    return
                }
                val startMs = (call.argument<Number>("startMs")?.toLong() ?: 0L).coerceAtLeast(0L)
                val autoPlay = call.argument<Boolean>("play") ?: true
                val extRaw = call.argument<List<Map<String, Any?>>>("externalSubs") ?: emptyList()

                lastError = null
                currentUrl = url
                currentExternalSubs = extRaw.mapNotNull { buildSubtitleConfig(it) }.toMutableList()

                try {
                    val mediaItem = MediaItem.Builder()
                        .setUri(Uri.parse(url))
                        .setSubtitleConfigurations(currentExternalSubs)
                        .build()

                    exoPlayer.setMediaItem(mediaItem, startMs)
                    exoPlayer.prepare()
                    exoPlayer.playWhenReady = autoPlay
                    result.success(null)
                } catch (t: Throwable) {
                    val msg = t.localizedMessage ?: t.toString()
                    Log.e("ExoPlayerView", "open failed", t)
                    lastError = msg
                    eventSink?.success(mapOf("type" to "error", "message" to msg))
                    result.error("OPEN_FAILED", msg, null)
                }
            }

            "play" -> {
                exoPlayer.playWhenReady = true
                result.success(null)
            }

            "pause" -> {
                exoPlayer.playWhenReady = false
                result.success(null)
            }

            "togglePlayPause" -> {
                if (exoPlayer.playbackState == Player.STATE_ENDED) {
                    exoPlayer.seekTo(0L)
                    exoPlayer.playWhenReady = true
                } else {
                    exoPlayer.playWhenReady = !exoPlayer.playWhenReady
                }
                result.success(null)
            }

            "seekTo" -> {
                val posMs = (call.argument<Number>("positionMs")?.toLong() ?: 0L).coerceAtLeast(0L)
                Log.i(
                    "ExoPlayerView",
                    "seekTo posMs=$posMs cur=${exoPlayer.currentPosition} dur=${exoPlayer.duration} seekable=${exoPlayer.isCurrentMediaItemSeekable}",
                )
                exoPlayer.seekTo(posMs)
                emitState()
                result.success(null)
            }

            "setSpeed" -> {
                val speed = (call.argument<Number>("speed")?.toFloat() ?: 1.0f).coerceIn(0.25f, 4.0f)
                exoPlayer.playbackParameters = PlaybackParameters(speed)
                emitState()
                result.success(null)
            }

            "setVolume" -> {
                val vol = (call.argument<Number>("volume")?.toFloat() ?: 1.0f).coerceIn(0.0f, 1.0f)
                exoPlayer.volume = vol
                emitState()
                result.success(null)
            }

            "setAudioTrack" -> {
                val groupIndex = call.argument<Int>("groupIndex") ?: -1
                val trackIndex = call.argument<Int>("trackIndex") ?: -1
                selectTrack(C.TRACK_TYPE_AUDIO, groupIndex, trackIndex)
                result.success(null)
            }

            "setSubtitleTrack" -> {
                val groupIndex = call.argument<Int>("groupIndex") ?: -1
                val trackIndex = call.argument<Int>("trackIndex") ?: -1
                selectTrack(C.TRACK_TYPE_TEXT, groupIndex, trackIndex)
                result.success(null)
            }

            "addExternalSubtitle" -> {
                val url = call.argument<String>("url") ?: ""
                if (url.isBlank()) {
                    result.error("INVALID_URL", "Subtitle URL is empty", null)
                    return
                }
                val subMap = mapOf(
                    "url" to url,
                    "mimeType" to call.argument<String>("mimeType"),
                    "label" to call.argument<String>("label"),
                    "language" to call.argument<String>("language"),
                    "id" to call.argument<String>("id"),
                    "isDefault" to true,
                )
                val cfg = buildSubtitleConfig(subMap)
                if (cfg != null && currentUrl != null) {
                    currentExternalSubs.removeAll { it.uri == cfg.uri }
                    currentExternalSubs.add(cfg)
                    val curPos = exoPlayer.currentPosition.coerceAtLeast(0L)
                    val wasPlaying = exoPlayer.playWhenReady
                    val mediaItem = MediaItem.Builder()
                        .setUri(Uri.parse(currentUrl))
                        .setSubtitleConfigurations(currentExternalSubs)
                        .build()
                    exoPlayer.setMediaItem(mediaItem, curPos)
                    exoPlayer.prepare()
                    exoPlayer.playWhenReady = wasPlaying
                }
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }

    private fun buildSubtitleConfig(raw: Map<String, Any?>): MediaItem.SubtitleConfiguration? {
        val url = (raw["url"] as? String)?.trim().orEmpty()
        if (url.isEmpty()) return null
        val mimeHint = (raw["mimeType"] as? String)?.lowercase().orEmpty()
        val mimeType = when {
            mimeHint.contains("srt") || mimeHint.contains("subrip") || url.lowercase().contains(".srt") ->
                MimeTypes.APPLICATION_SUBRIP
            mimeHint.contains("vtt") || url.lowercase().contains(".vtt") ->
                MimeTypes.TEXT_VTT
            mimeHint.contains("ass") || mimeHint.contains("ssa") || url.lowercase().contains(".ass") || url.lowercase().contains(".ssa") ->
                MimeTypes.TEXT_SSA
            mimeHint.contains("pgs") || mimeHint.contains("sup") || url.lowercase().contains(".sup") ->
                MimeTypes.APPLICATION_PGS
            else -> MimeTypes.APPLICATION_SUBRIP
        }
        val builder = MediaItem.SubtitleConfiguration.Builder(Uri.parse(url))
            .setMimeType(mimeType)
        (raw["language"] as? String)?.takeIf { it.isNotBlank() }?.let { builder.setLanguage(it) }
        (raw["label"] as? String)?.takeIf { it.isNotBlank() }?.let { builder.setLabel(it) }
        (raw["id"] as? String)?.takeIf { it.isNotBlank() }?.let { builder.setId(it) }
        if (raw["isDefault"] as? Boolean == true) {
            builder.setSelectionFlags(C.SELECTION_FLAG_DEFAULT)
        }
        return builder.build()
    }

    private fun selectTrack(trackType: Int, groupIndex: Int, trackIndex: Int) {
        val builder = trackSelector.buildUponParameters()
        builder.clearOverridesOfType(trackType)
        if (groupIndex < 0 || trackIndex < 0) {
            if (trackType == C.TRACK_TYPE_TEXT) {
                builder.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
            }
            trackSelector.setParameters(builder)
            emitTracks(exoPlayer.currentTracks)
            return
        }
        val groups = exoPlayer.currentTracks.groups
        if (groupIndex in groups.indices) {
            val group = groups[groupIndex]
            if (group.type == trackType && trackIndex in 0 until group.length) {
                builder.setTrackTypeDisabled(trackType, false)
                builder.setOverrideForType(
                    TrackSelectionOverride(group.mediaTrackGroup, listOf(trackIndex)),
                )
                trackSelector.setParameters(builder)
                emitTracks(exoPlayer.currentTracks)
            }
        }
    }

    override fun onPlaybackStateChanged(playbackState: Int) {
        Log.i(
            "ExoPlayerView",
            "state=$playbackState pos=${exoPlayer.currentPosition} dur=${exoPlayer.duration} seekable=${exoPlayer.isCurrentMediaItemSeekable}",
        )
        emitState()
    }

    override fun onIsPlayingChanged(isPlaying: Boolean) {
        emitState()
    }

    override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
        emitState()
    }

    override fun onPlaybackParametersChanged(playbackParameters: PlaybackParameters) {
        emitState()
    }

    override fun onTracksChanged(tracks: Tracks) {
        currentTracks = tracks
        emitTracks(tracks)
    }

    override fun onPlayerError(error: PlaybackException) {
        val msg = "${error.errorCodeName}: ${error.localizedMessage ?: error.cause?.localizedMessage ?: "播放失败"}"
        Log.e("ExoPlayerView", msg, error)
        lastError = msg
        eventSink?.success(
            mapOf(
                "type" to "error",
                "message" to msg,
            ),
        )
    }

    private fun emitState() {
        val sink = eventSink ?: return
        val dur = exoPlayer.duration
        sink.success(
            mapOf(
                "type" to "state",
                "playing" to exoPlayer.isPlaying,
                "buffering" to (exoPlayer.playbackState == Player.STATE_BUFFERING),
                "completed" to (exoPlayer.playbackState == Player.STATE_ENDED),
                "positionMs" to exoPlayer.currentPosition.coerceAtLeast(0L),
                "durationMs" to if (dur > 0 && dur != C.TIME_UNSET) dur else 0L,
                "speed" to exoPlayer.playbackParameters.speed.toDouble(),
                "volume" to exoPlayer.volume.toDouble(),
            ),
        )
    }

    private fun emitTracks(tracks: Tracks) {
        val sink = eventSink ?: return
        val audioList = mutableListOf<Map<String, Any?>>()
        val subList = mutableListOf<Map<String, Any?>>()

        tracks.groups.forEachIndexed { groupIndex, group ->
            val mediaGroup: TrackGroup = group.mediaTrackGroup
            for (i in 0 until group.length) {
                val fmt: Format = mediaGroup.getFormat(i)
                val selected = group.isTrackSelected(i)
                val entry = hashMapOf<String, Any?>(
                    "groupIndex" to groupIndex,
                    "trackIndex" to i,
                    "id" to (fmt.id ?: "$groupIndex:$i"),
                    "label" to (fmt.label ?: ""),
                    "language" to (fmt.language ?: ""),
                    "codecs" to (fmt.codecs ?: fmt.sampleMimeType ?: ""),
                    "channels" to if (fmt.channelCount > 0) fmt.channelCount else 0,
                    "selected" to selected,
                    "isBitmap" to isBitmapSubtitleFormat(fmt),
                )
                when (group.type) {
                    C.TRACK_TYPE_AUDIO -> audioList.add(entry)
                    C.TRACK_TYPE_TEXT -> subList.add(entry)
                }
            }
        }

        sink.success(
            mapOf(
                "type" to "tracks",
                "audio" to audioList,
                "subtitle" to subList,
            ),
        )
    }

    private fun isBitmapSubtitleFormat(fmt: Format): Boolean {
        val mime = (fmt.sampleMimeType ?: "").lowercase()
        val codec = (fmt.codecs ?: "").lowercase()
        return mime == MimeTypes.APPLICATION_PGS ||
            mime == MimeTypes.APPLICATION_DVBSUBS ||
            mime == MimeTypes.APPLICATION_VOBSUB ||
            codec.contains("pgs") ||
            codec.contains("dvd") ||
            codec.contains("dvb")
    }
}

@OptIn(UnstableApi::class)
private class ChainedSeekHeadMatroskaWrapper(
    private val delegate: MatroskaExtractor,
    private val urlProvider: () -> String?,
    private val userAgent: String,
) : Extractor {
    override fun sniff(input: ExtractorInput): Boolean = delegate.sniff(input)

    override fun init(output: ExtractorOutput) {
        delegate.init(object : ExtractorOutput {
            override fun track(id: Int, type: Int): TrackOutput = output.track(id, type)

            override fun endTracks() = output.endTracks()

            override fun seekMap(seekMap: SeekMap) {
                if (!seekMap.isSeekable && seekMap.durationUs > 0L) {
                    val url = urlProvider()
                    if (!url.isNullOrBlank()) {
                        val patched = MatroskaChainedCues.fetchSeekMap(url, seekMap.durationUs, userAgent)
                        if (patched != null) {
                            output.seekMap(patched)
                            return
                        }
                    }
                }
                output.seekMap(seekMap)
            }
        })
    }

    override fun read(input: ExtractorInput, seekPosition: PositionHolder): Int =
        delegate.read(input, seekPosition)

    override fun seek(position: Long, timeUs: Long) = delegate.seek(position, timeUs)

    override fun release() = delegate.release()

    override fun getUnderlyingImplementation(): Extractor = delegate
}
