package com.orbitblade.orbit_blade_client

import android.content.Context
import android.media.AudioAttributes
import android.media.SoundPool
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File

class MainActivity : FlutterActivity() {
    private var sfx: SfxEngine? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val engine = SfxEngine(applicationContext)
        sfx = engine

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
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("sfx", e.message, null)
            }
        }
    }

    override fun onDestroy() {
        sfx?.release()
        sfx = null
        super.onDestroy()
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
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(asset)
        // Copy out of the APK: assets may be compressed, which SoundPool can't read directly
        val file = File(context.cacheDir, "sfx_" + asset.substringAfterLast('/'))
        context.assets.open(key).use { input -> file.outputStream().use { input.copyTo(it) } }
        return pool.load(file.absolutePath, 1)
    }

    fun play(id: Int, volume: Float) {
        pool.play(id, volume, volume, 1, 0, 1f)
    }

    fun release() = pool.release()
}
