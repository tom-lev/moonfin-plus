package org.moonfin.androidtv

import android.content.Context
import android.media.AudioAttributes
import android.media.SoundPool
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Moonfin+: the short sounds of moving around with the remote (lib/plus/nav_sounds.dart decides when).
 *
 * SoundPool keeps them decoded in memory, so they play at once, and it never asks for audio focus, so whatever is
 * playing carries on. The sounds are made from CC0 recordings (Kenney).
 */
class PlusNavSounds(private val context: Context) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "org.moonfin.plus/nav_sounds"
    }

    private var pool: SoundPool? = null
    private val ids = HashMap<String, Int>()

    private fun ready(): SoundPool = pool ?: SoundPool.Builder()
        .setMaxStreams(4)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build(),
        )
        .build()
        .also {
            ids["move1"] = it.load(context, R.raw.plus_nav_move1, 1)
            ids["move2"] = it.load(context, R.raw.plus_nav_move2, 1)
            ids["row"] = it.load(context, R.raw.plus_nav_row, 1)
            ids["open"] = it.load(context, R.raw.plus_nav_open, 1)
            ids["back"] = it.load(context, R.raw.plus_nav_back, 1)
            pool = it
        }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "load" -> {
                ready()
                result.success(null)
            }
            "play" -> {
                val volume = (call.argument<Double>("volume") ?: 0.0).toFloat().coerceIn(0f, 1f)
                val rate = (call.argument<Double>("rate") ?: 1.0).toFloat().coerceIn(0.5f, 2f)
                val pool = ready()
                ids[call.argument<String>("sound")]?.let { pool.play(it, volume, volume, 1, 0, rate) }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun release() {
        pool?.release()
        pool = null
        ids.clear()
    }
}
