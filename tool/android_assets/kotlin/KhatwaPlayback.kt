%PACKAGE%

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.CommandButton
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import androidx.media3.session.SessionCommand
import androidx.media3.session.SessionResult
import com.google.common.collect.ImmutableList
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * The app's one Android media session, built on the current Media3
 * `MediaSessionService` + `ExoPlayer` standard (not the legacy
 * `audio_service`/`just_audio_background` bridge). The service owns the
 * ExoPlayer that actually produces sound, so Android always has a real media
 * session, a mediaPlayback foreground service and a MediaStyle notification
 * with play/pause + stop — audio can never play "invisibly" on another path.
 */
object KhatwaPlaybackBridge {
    private var methodChannel: MethodChannel? = null
    private var eventSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val pending = ArrayDeque<(KhatwaPlaybackService) -> Unit>()
    @Volatile
    private var service: KhatwaPlaybackService? = null

    fun attach(activity: Activity, engine: FlutterEngine) {
        val messenger = engine.dartExecutor.binaryMessenger
        EventChannel(messenger, "khatwa/media_events").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            },
        )
        val channel = MethodChannel(messenger, "khatwa/media")
        methodChannel = channel
        channel.setMethodCallHandler { call, result ->
            handle(activity, call, result)
        }
    }

    fun emit(event: Map<String, Any?>) {
        mainHandler.post {
            try {
                eventSink?.success(event)
            } catch (_: Exception) {}
        }
    }

    fun onServiceCreated(instance: KhatwaPlaybackService) {
        service = instance
        val queued = pending.toList()
        pending.clear()
        for (block in queued) {
            try {
                block(instance)
            } catch (_: Exception) {}
        }
    }

    fun onServiceDestroyed(instance: KhatwaPlaybackService) {
        if (service === instance) service = null
    }

    private fun withService(
        activity: Activity,
        result: MethodChannel.Result,
        block: (KhatwaPlaybackService, MethodChannel.Result) -> Unit,
    ) {
        val existing = service
        if (existing != null) {
            block(existing, result)
            return
        }
        var answered = false
        val queued: (KhatwaPlaybackService) -> Unit = { svc ->
            if (!answered) {
                answered = true
                block(svc, result)
            }
        }
        pending.addLast(queued)
        val timeout = Runnable {
            if (!answered) {
                answered = true
                pending.remove(queued)
                result.success(false)
            }
        }
        mainHandler.postDelayed(timeout, 3000L)
        try {
            activity.startService(Intent(activity, KhatwaPlaybackService::class.java))
        } catch (_: Exception) {
            mainHandler.removeCallbacks(timeout)
            if (!answered) {
                answered = true
                pending.remove(queued)
                result.success(false)
            }
        }
    }

    private fun handle(activity: Activity, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "load" -> {
                val uri = call.argument<String>("uri") ?: ""
                val startMs = (call.argument<Number>("startMs") ?: 0).toLong()
                val title = call.argument<String>("title") ?: ""
                val artist = call.argument<String>("artist") ?: ""
                val album = call.argument<String>("album") ?: "خطوة"
                val mediaId = call.argument<String>("mediaId") ?: uri
                val autoPlay = call.argument<Boolean>("autoPlay") ?: true
                val volume = (call.argument<Number>("volume") ?: 1.0).toFloat()
                val owner = call.argument<String>("owner") ?: "recitation"
                if (uri.isEmpty()) {
                    result.success(false)
                    return
                }
                withService(activity, result) { svc, res ->
                    res.success(
                        svc.load(
                            uri = uri,
                            startMs = startMs,
                            title = title,
                            artist = artist,
                            album = album,
                            mediaId = mediaId,
                            autoPlay = autoPlay,
                            volume = volume,
                            owner = owner,
                        ),
                    )
                }
            }
            "play" -> withService(activity, result) { svc, res ->
                svc.play()
                res.success(true)
            }
            "pause" -> {
                val svc = service
                if (svc == null) {
                    result.success(true)
                } else {
                    svc.pause()
                    result.success(true)
                }
            }
            "stop" -> {
                val owner = call.argument<String>("owner")
                val svc = service
                if (svc == null) {
                    result.success(true)
                } else {
                    svc.stop(owner)
                    result.success(true)
                }
            }
            "seek" -> {
                val startMs = (call.argument<Number>("positionMs") ?: 0).toLong()
                val svc = service
                if (svc == null) {
                    result.success(false)
                } else {
                    svc.seek(startMs)
                    result.success(true)
                }
            }
            "setVolume" -> {
                val volume = (call.argument<Number>("volume") ?: 1.0).toFloat()
                service?.setVolume(volume)
                result.success(true)
            }
            "updateMetadata" -> {
                val title = call.argument<String>("title") ?: ""
                val artist = call.argument<String>("artist") ?: ""
                val album = call.argument<String>("album") ?: "خطوة"
                service?.updateMetadata(title, artist, album)
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }
}

/**
 * A Media3 notification provider whose channel is created with DEFAULT
 * importance and public lock-screen visibility, and whose two actions are
 * previous, play/pause, next and stop. media3's default provider creates
 * its channel at IMPORTANCE_LOW; Samsung One UI suppresses such a channel
 * from the status bar, lock screen and media panel. The channel id is a
 * fresh one on purpose: a channel's importance is immutable once created,
 * and the old shared `default_channel_id` (also the local-notifications
 * default) may already exist on a member's phone at LOW from an earlier
 * build — pre-creating it again could never raise it.
 */
private class KhatwaNotificationProvider(context: Context) :
    DefaultMediaNotificationProvider(
        context,
        { DefaultMediaNotificationProvider.DEFAULT_NOTIFICATION_ID },
        KhatwaPlaybackService.CHANNEL_ID,
        androidx.media3.session.R.string.default_notification_channel_name,
    ) {
    init {
        setSmallIcon(R.drawable.ic_notification)
    }

    protected override fun getMediaButtons(
        session: MediaSession,
        playerCommands: Player.Commands,
        mediaButtonPreferences: ImmutableList<CommandButton>,
        showPauseButton: Boolean,
    ): ImmutableList<CommandButton> {
        fun custom(icon: Int, action: String, name: String, compact: Int?) =
            CommandButton.Builder(icon)
                .setSessionCommand(SessionCommand(action, Bundle.EMPTY))
                .setDisplayName(name)
                .apply {
                    if (compact != null) {
                        setExtras(Bundle().apply {
                            putInt(
                                DefaultMediaNotificationProvider
                                    .COMMAND_KEY_COMPACT_VIEW_INDEX,
                                compact,
                            )
                        })
                    }
                }
                .build()
        // Previous/next are ayah skips inside the surah's one file, which
        // only Dart knows (timings), so they travel back as custom commands.
        val previous = custom(
            CommandButton.ICON_PREVIOUS,
            KhatwaPlaybackService.ACTION_PREVIOUS,
            "الآية السابقة",
            0,
        )
        val toggle = CommandButton.Builder(
            if (showPauseButton) CommandButton.ICON_PAUSE else CommandButton.ICON_PLAY,
        )
            .setPlayerCommand(Player.COMMAND_PLAY_PAUSE)
            .setDisplayName(if (showPauseButton) "إيقاف مؤقت" else "تشغيل")
            .setExtras(Bundle().apply {
                putInt(DefaultMediaNotificationProvider.COMMAND_KEY_COMPACT_VIEW_INDEX, 1)
            })
            .build()
        val next = custom(
            CommandButton.ICON_NEXT,
            KhatwaPlaybackService.ACTION_NEXT,
            "الآية التالية",
            2,
        )
        val stop = custom(
            CommandButton.ICON_STOP,
            KhatwaPlaybackService.ACTION_STOP,
            "إيقاف",
            null,
        )
        return ImmutableList.of(previous, toggle, next, stop)
    }
}

class KhatwaPlaybackService : MediaSessionService() {
    companion object {
        const val ACTION_STOP = "khatwa.playback.STOP"
        const val ACTION_NEXT = "khatwa.playback.NEXT"
        const val ACTION_PREVIOUS = "khatwa.playback.PREVIOUS"
        const val CHANNEL_ID = "khatwa_media_playback"
        private const val TICK_MS = 250L
    }

    private lateinit var player: ExoPlayer
    private lateinit var session: MediaSession
    private val mainHandler = Handler(Looper.getMainLooper())
    private var owner: String? = null

    private val ticker = object : Runnable {
        override fun run() {
            emitState()
            mainHandler.postDelayed(this, TICK_MS)
        }
    }

    override fun onCreate() {
        super.onCreate()
        ensureChannel()
        val attrs = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_SPEECH)
            .build()
        player = ExoPlayer.Builder(this)
            .setAudioAttributes(attrs, true)
            .setHandleAudioBecomingNoisy(true)
            .build()
        val openApp = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val sessionActivity = PendingIntent.getActivity(
            this,
            0,
            openApp,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val callback = object : MediaSession.Callback {
            override fun onConnect(
                session: MediaSession,
                controller: MediaSession.ControllerInfo,
            ): MediaSession.ConnectionResult {
                val commands = MediaSession.ConnectionResult.DEFAULT_SESSION_COMMANDS
                    .buildUpon()
                    .add(SessionCommand(ACTION_STOP, Bundle.EMPTY))
                    .add(SessionCommand(ACTION_NEXT, Bundle.EMPTY))
                    .add(SessionCommand(ACTION_PREVIOUS, Bundle.EMPTY))
                    .build()
                return MediaSession.ConnectionResult.AcceptedResultBuilder(session)
                    .setAvailableSessionCommands(commands)
                    .build()
            }

            override fun onCustomCommand(
                session: MediaSession,
                controller: MediaSession.ControllerInfo,
                customCommand: SessionCommand,
                args: Bundle,
            ): ListenableFuture<SessionResult> {
                when (customCommand.customAction) {
                    ACTION_STOP -> mainHandler.post { stopAndFinish() }
                    ACTION_NEXT -> KhatwaPlaybackBridge.emit(
                        mapOf("type" to "command", "command" to "next", "owner" to owner),
                    )
                    ACTION_PREVIOUS -> KhatwaPlaybackBridge.emit(
                        mapOf(
                            "type" to "command",
                            "command" to "previous",
                            "owner" to owner,
                        ),
                    )
                }
                return Futures.immediateFuture(SessionResult(SessionResult.RESULT_SUCCESS))
            }
        }
        session = MediaSession.Builder(this, player)
            .setSessionActivity(sessionActivity)
            .setCallback(callback)
            .build()
        setMediaNotificationProvider(KhatwaNotificationProvider(this))
        // THE fix for the missing media card (owner, Samsung One UI, three
        // earlier attempts): a MediaSessionService only tracks — and only
        // posts a MediaStyle notification / promotes itself to a
        // mediaPlayback foreground service for — sessions that were added
        // to it, either by a MediaController binding (onGetSession) or by
        // addSession(). This app drives the player directly over the Dart
        // bridge and never creates a MediaController, so without this call
        // the session was invisible to the service: audio played from a
        // plain started service with no notification, no lock-screen or
        // One UI media-panel controls, and nothing in the shade.
        addSession(session)
        // A stopped/cleared player must take the card down, not leave a
        // dead play button behind (paused is STATE_READY, so the paused
        // card with its resume button is unaffected).
        setShowNotificationForIdlePlayer(
            MediaSessionService.SHOW_NOTIFICATION_FOR_IDLE_PLAYER_NEVER,
        )
        player.addListener(object : Player.Listener {
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                emitState()
            }

            override fun onPlaybackStateChanged(playbackState: Int) {
                emitState()
            }

            override fun onPlayerError(error: androidx.media3.common.PlaybackException) {
                KhatwaPlaybackBridge.emit(
                    mapOf(
                        "type" to "error",
                        "owner" to owner,
                        "message" to (error.message ?: "playback_error"),
                    ),
                )
            }
        })
        mainHandler.post(ticker)
        KhatwaPlaybackBridge.onServiceCreated(this)
    }

    override fun onGetSession(
        controllerInfo: MediaSession.ControllerInfo,
    ): MediaSession? = session

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Swiping the app away while reciting keeps the foreground media
        // service (and its shade/lock-screen controls, including stop)
        // alive — that is the point of background playback. Swiping away
        // while paused/idle stops and takes the card down.
        val keepPlaying = player.playWhenReady &&
            player.mediaItemCount > 0 &&
            player.playbackState != Player.STATE_IDLE &&
            player.playbackState != Player.STATE_ENDED
        if (!keepPlaying) {
            stopAndFinish()
            super.onTaskRemoved(rootIntent)
        }
    }

    override fun onDestroy() {
        mainHandler.removeCallbacksAndMessages(null)
        try {
            player.release()
        } catch (_: Exception) {}
        try {
            session.release()
        } catch (_: Exception) {}
        KhatwaPlaybackBridge.onServiceDestroyed(this)
        super.onDestroy()
    }

    fun load(
        uri: String,
        startMs: Long,
        title: String,
        artist: String,
        album: String,
        mediaId: String,
        autoPlay: Boolean,
        volume: Float,
        owner: String,
    ): Boolean {
        return try {
            this.owner = owner
            // stopAndFinish() removes the session so the card comes down;
            // if a bound system controller kept this service instance
            // alive, the next load must re-add it or the card never returns.
            if (!isSessionAdded(session)) addSession(session)
            player.setVolume(volume.coerceIn(0f, 1f))
            val parsed = parseUri(uri)
            val metadata = mediaMetadata(title, artist, album)
            val item = MediaItem.Builder()
                .setUri(parsed)
                .setMediaId(mediaId)
                .setMediaMetadata(metadata)
                .build()
            // No player.stop() first: setMediaItem replaces the item, and
            // stopping would drop the player to STATE_IDLE and flicker the
            // media card away and back on every surah change.
            player.setMediaItem(item, startMs.coerceAtLeast(0L))
            player.prepare()
            if (autoPlay) {
                player.playWhenReady = true
                player.play()
            } else {
                player.playWhenReady = false
            }
            emitState()
            true
        } catch (_: Exception) {
            false
        }
    }

    fun play() {
        if (!isSessionAdded(session)) addSession(session)
        player.playWhenReady = true
        player.play()
        emitState()
    }

    fun pause() {
        player.pause()
        emitState()
    }

    fun seek(positionMs: Long) {
        player.seekTo(positionMs.coerceAtLeast(0L))
        emitState()
    }

    fun setVolume(volume: Float) {
        player.setVolume(volume.coerceIn(0f, 1f))
    }

    fun updateMetadata(title: String, artist: String, album: String) {
        try {
            val current = player.currentMediaItem ?: return
            val updated = current.buildUpon()
                .setMediaMetadata(mediaMetadata(title, artist, album))
                .build()
            player.replaceMediaItem(player.currentMediaItemIndex, updated)
        } catch (_: Exception) {}
    }

    fun stop(requestedOwner: String?) {
        if (requestedOwner != null && owner != null && requestedOwner != owner) return
        stopAndFinish()
    }

    private fun mediaMetadata(
        title: String,
        artist: String,
        album: String,
    ): MediaMetadata = MediaMetadata.Builder()
        .setTitle(title)
        .setDisplayTitle(title)
        .setArtist(artist)
        .setDisplaySubtitle(artist)
        .setAlbumTitle(album)
        .setIsPlayable(true)
        .build()

    private fun stopAndFinish() {
        owner = null
        try {
            player.stop()
            player.clearMediaItems()
        } catch (_: Exception) {}
        emitState()
        // Removing the session is what makes MediaSessionService cancel
        // the media notification and demote itself from the foreground;
        // stopForeground/stopSelf alone leave the card up while a system
        // controller is still bound.
        try {
            if (isSessionAdded(session)) removeSession(session)
        } catch (_: Exception) {}
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {}
        stopSelf()
    }

    private fun parseUri(raw: String): Uri {
        return if (raw.startsWith("http://") ||
            raw.startsWith("https://") ||
            raw.startsWith("file:") ||
            raw.startsWith("content:")
        ) {
            Uri.parse(raw)
        } else {
            Uri.fromFile(File(raw))
        }
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        try {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (manager.getNotificationChannel(CHANNEL_ID) != null) return
            val channel = NotificationChannel(
                CHANNEL_ID,
                "تشغيل الصوت — خطوة",
                NotificationManager.IMPORTANCE_DEFAULT,
            )
            channel.description = "التحكم في تلاوة القرآن"
            channel.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            channel.setShowBadge(false)
            channel.setSound(null, null)
            channel.enableVibration(false)
            manager.createNotificationChannel(channel)
        } catch (_: Exception) {}
    }

    private fun emitState() {
        val processing = when (player.playbackState) {
            Player.STATE_IDLE -> "idle"
            Player.STATE_BUFFERING -> "buffering"
            Player.STATE_READY -> "ready"
            Player.STATE_ENDED -> "ended"
            else -> "idle"
        }
        val duration = try {
            player.duration.let { if (it <= 0L) 0L else it }
        } catch (_: Exception) {
            0L
        }
        KhatwaPlaybackBridge.emit(
            mapOf(
                "type" to "state",
                "owner" to owner,
                "playing" to player.isPlaying,
                "processing" to processing,
                "positionMs" to player.currentPosition.coerceAtLeast(0L),
                "durationMs" to duration,
                "volume" to player.volume,
            ),
        )
    }
}
