package cm.ngafrica.kado

import android.Manifest
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var reponse: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Pas de capture d'écran des codes, et rien de visible dans la liste des applications récentes.
        window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
    }

    /** « Toujours autoriser » : depuis Android 11, cette demande est ignorée si elle en accompagne une autre. */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kado/position").setMethodCallHandler { appel, result ->
            if (appel.method == "precise") {
                // Sans la précision de Google, qui passe par le réseau, Android ne surveille aucune zone, et ne le dit pas.
                return@setMethodCallHandler result.success(getSystemService(LocationManager::class.java).isProviderEnabled(LocationManager.NETWORK_PROVIDER))
            }
            if (appel.method != "toujours") return@setMethodCallHandler result.notImplemented()
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return@setMethodCallHandler result.success(true)
            reponse?.success(false)
            reponse = result
            requestPermissions(arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION), DEMANDE)
        }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, accords: IntArray) {
        super.onRequestPermissionsResult(code, permissions, accords)
        if (code != DEMANDE) return
        reponse?.success(accords.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        reponse = null
    }

    private companion object {
        const val DEMANDE = 4182
    }
}
