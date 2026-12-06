package com.orbitblade.orbit_blade_client

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.SoundPool
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File

class MainActivity : FlutterActivity() {
    private var sfx: SfxEngine? = null
    private var music: MusicEngine? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val engine = SfxEngine(applicationContext)
        sfx = engine
        val musicEngine = MusicEngine(applicationContext)
        music = musicEngine

        // Handled on a background task queue: audio calls can block for
        // hundreds of ms on some devices, and on the main thread that froze
        // rendering and touch input.
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val channel = MethodChannel(
            messenger,
            "orbitblade/sfx",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        )
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "load" -> result.success(engine.load(call.argument<String>("asset")!!))
                    "play" -> {
                        engine.play(call.argument<Int>("id")!!, (call.argument<Double>("volume") ?: 1.0).toFloat())
                        result.success(null)
                    }
                    "musicLoad" -> result.success(musicEngine.load(call.argument<String>("asset")!!))
                    "musicPlay" -> {
                        musicEngine.play((call.argument<Double>("volume") ?: 1.0).toFloat())
                        result.success(null)
                    }
                    "musicStop" -> {
                        musicEngine.stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("sfx", e.message, null)
            }
        }
    }

    override fun onPause() {
        super.onPause()
        music?.pauseForBackground()
    }

    override fun onResume() {
        super.onResume()
        music?.resumeFromBackground()
    }

    override fun onDestroy() {
        sfx?.release()
        sfx = null
        music?.release()
        music = null
        super.onDestroy()
    }
}

/** Copies a Flutter asset out of the APK (assets may be compressed) into the cache dir. */
private fun extractAsset(context: Context, asset: String, prefix: String): File {
    val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(asset)
    val file = File(context.cacheDir, prefix + asset.substringAfterLast('/'))
    // Copied on every launch so an app update never plays a stale file
    context.assets.open(key).use { input -> file.outputStream().use { input.copyTo(it) } }
    return file
}

/**
 * Looping battle music on a native MediaPlayer.
 *
 * audioplayers ran the loop on Android's main thread, and every time the
 * track wrapped around the game froze. MediaPlayer's own looping happens in
 * the media server, so nothing in the app's UI thread is involved.
 * Calls arrive from the background channel queue and from activity
 * lifecycle callbacks, hence the locking.
 */
private class MusicEngine(private val context: Context) {
    private var player: MediaPlayer? = null
    private var wanted = false

    @Synchronized
    fun load(asset: String): Boolean {
        if (player != null) return true
        val file = extractAsset(context, asset, "music_")
        player = MediaPlayer().apply {
            setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_GAME)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build(),
            )
            setDataSource(file.absolutePath)
            isLooping = true
            prepare()
        }
        return true
    }

    @Synchronized
    fun play(volume: Float) {
        val p = player ?: return
        wanted = true
        p.setVolume(volume, volume)
        p.seekTo(0)
        if (!p.isPlaying) p.start()
    }

    @Synchronized
    fun stop() {
        wanted = false
        val p = player ?: return
        if (p.isPlaying) p.pause()
    }

    @Synchronized
    fun pauseForBackground() {
        val p = player ?: return
        if (p.isPlaying) p.pause()
    }

    @Synchronized
    fun resumeFromBackground() {
        val p = player ?: return
        if (wanted && !p.isPlaying) p.start()
    }

    @Synchronized
    fun release() {
        player?.release()
        player = null
    }
}

/** Short game sound effects on a SoundPool, never touched from the main thread. */
private class SfxEngine(private val context: Context) {
    private val pool: SoundPool = SoundPool.Builder()
        .setMaxStreams(8)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build(),
        )
        .build()

    /** Loads a Flutter asset (e.g. "assets/audio/hit.wav") and returns its sound id. */
    fun load(asset: String): Int {
        // Copied out of the APK: assets may be compressed, which SoundPool can't read directly
        return pool.load(extractAsset(context, asset, "sfx_").absolutePath, 1)
    }

    fun play(id: Int, volume: Float) {
        pool.play(id, volume, volume, 1, 0, 1f)
    }

    fun release() = pool.release()
}
