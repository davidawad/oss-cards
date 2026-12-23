package wtf.david.cardroom_poker

import android.content.ComponentName
import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val icons = listOf("Spade", "Heart", "Diamond", "Club")
    private var wanted: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cardroom/icon")
            .setMethodCallHandler { call, result ->
                val name = icons.find { it.equals(call.arguments as? String, ignoreCase = true) }
                if (call.method != "set" || name == null) {
                    result.notImplemented()
                } else {
                    wanted = name
                    result.success(null)
                }
            }
    }

    // Launchers may restart an app whose icon changes, so switch on the way out.
    override fun onStop() {
        super.onStop()
        val name = wanted ?: return
        wanted = null
        // Enable the new icon first: the app must never have none.
        for (icon in listOf(name) + (icons - name)) {
            packageManager.setComponentEnabledSetting(
                ComponentName(packageName, "$packageName.Icon$icon"),
                if (icon == name) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP,
            )
        }
    }
}
