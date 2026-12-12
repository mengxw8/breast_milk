package cn.mengxw.breast_milk

import android.os.Bundle
import android.bluetooth.BluetoothAdapter
import android.content.Intent
import android.content.ActivityNotFoundException
import android.net.Uri
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import cn.mengxw.breast_milk.backup.BackupFileChannel
import cn.mengxw.breast_milk.printer.PrinterChannel
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Uses [FlutterFragmentActivity] so AndroidX Activity Result APIs work for
 * reliable large-file backup import/export on MIUI.
 */
class MainActivity : FlutterFragmentActivity() {
    private val systemChannelName = "cn.mengxw.breast_milk/system"
    private lateinit var printerChannel: PrinterChannel
    private var backupFileChannel: BackupFileChannel? = null
    private var flutterUiReady = false

    // Launchers must be registered before the Activity reaches STARTED.
    private val enableBluetoothLauncher =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
            if (::printerChannel.isInitialized) {
                printerChannel.onBluetoothEnableResult(result.resultCode)
            }
        }

    private val getContentLauncher =
        registerForActivityResult(ActivityResultContracts.GetContent()) { uri ->
            backupFileChannel?.onPickedUri(uri)
        }

    private val openDocumentLauncher =
        registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            backupFileChannel?.onPickedUri(uri)
        }

    private val createDocumentLauncher =
        registerForActivityResult(
            ActivityResultContracts.CreateDocument("application/json"),
        ) { uri ->
            backupFileChannel?.onCreatedUri(uri)
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Must run before super.onCreate so the system splash stays up until
        // Flutter paints, instead of flashing a blank activity window.
        val splashScreen = installSplashScreen()
        splashScreen.setKeepOnScreenCondition { !flutterUiReady }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, systemChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "timezone") {
                    result.success(java.util.TimeZone.getDefault().id)
                } else if (call.method == "openMilkStorageGuide") {
                    val guide = Uri.parse("https://www.cdc.gov/breastfeeding/breast-milk-preparation-and-storage/handling-breastmilk.html")
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW, guide))
                        result.success(null)
                    } catch (_: ActivityNotFoundException) {
                        result.error("no_browser", "未找到可用浏览器", null)
                    }
                } else {
                    result.notImplemented()
                }
            }
        flutterEngine.renderer.addIsDisplayingFlutterUiListener(
            object : io.flutter.embedding.engine.renderer.FlutterUiDisplayListener {
                override fun onFlutterUiDisplayed() {
                    flutterUiReady = true
                    flutterEngine.renderer.removeIsDisplayingFlutterUiListener(this)
                }

                override fun onFlutterUiNoLongerDisplayed() {
                    // no-op
                }
            },
        )
        printerChannel = PrinterChannel(
            activity = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
            launchEnableBluetooth = {
                enableBluetoothLauncher.launch(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE))
            },
        )
        backupFileChannel = BackupFileChannel(
            activity = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
            launchOpenDocument = { mimeTypes -> openDocumentLauncher.launch(mimeTypes) },
            launchGetContent = { mimeType -> getContentLauncher.launch(mimeType) },
            launchCreateDocument = { fileName -> createDocumentLauncher.launch(fileName) },
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (::printerChannel.isInitialized) {
            printerChannel.onRequestPermissionsResult(requestCode)
        }
    }

    override fun onDestroy() {
        if (::printerChannel.isInitialized) {
            printerChannel.dispose()
        }
        backupFileChannel?.dispose()
        backupFileChannel = null
        super.onDestroy()
    }
}
