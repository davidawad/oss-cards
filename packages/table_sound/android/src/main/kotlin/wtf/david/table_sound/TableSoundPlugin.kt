package wtf.david.table_sound

import android.media.AudioAttributes
import android.media.SoundPool
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Short sounds through SoundPool, which mixes them without delay. */
class TableSoundPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var cache: File
    private var pool: SoundPool? = null
    private val ids = mutableMapOf<String, Int>()

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        cache = b.applicationContext.cacheDir
        pool = SoundPool.Builder().setMaxStreams(8).setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
        ).build()
        channel = MethodChannel(b.binaryMessenger, "cardroom/sound")
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("id")
        val pool = pool
        if (id == null || pool == null) return result.notImplemented()
        when (call.method) {
            "load" -> try {
                // SoundPool reads files only.
                val file = File(cache, "sound-${id.filter { it.isLetterOrDigit() || it == '-' }}.wav")
                file.writeBytes(call.argument<ByteArray>("wav")!!)
                ids.remove(id)?.let { pool.unload(it) }
                ids[id] = pool.load(file.path, 1)
                result.success(null)
            } catch (e: Exception) {
                result.error("load", e.message, null)
            }
            "play" -> {
                val v = (call.argument<Double>("volume") ?: 1.0).toFloat()
                ids[id]?.let { pool.play(it, v, v, 1, 0, 1f) }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        pool?.release()
        pool = null
        ids.clear()
    }
}
