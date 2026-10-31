package com.posqu.mobile.lite

import android.Manifest
import android.app.PendingIntent
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "posqu/permissions"
    private val shareChannelName = "posqu/share"
    private val btChannelName = "posqu/bt"
    private val btDiscoveryChannelName = "posqu/btDiscovery"
    private val usbChannelName = "posqu/usb"
    private val permissionRequestCode = 4711
    private val discoveryPermissionRequestCode = 4712
    private val usbPermissionRequestCode = 0x9191
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingDiscoveryPermissionResult: MethodChannel.Result? = null
    private var pendingUsbPermissionResult: MethodChannel.Result? = null
    private var usbPermissionReceiver: BroadcastReceiver? = null

    private var discoverySink: EventChannel.EventSink? = null
    private var discoveryReceiver: BroadcastReceiver? = null

    private val bluetoothAdapter: BluetoothAdapter?
        get() = (getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    private val neededPermissions: Array<String>
        get() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            arrayOf(
                Manifest.permission.BLUETOOTH_CONNECT,
                Manifest.permission.BLUETOOTH_SCAN,
            )
        } else {
            emptyArray()
        }

    private fun permissionsGranted(): Boolean = neededPermissions.all {
        ContextCompat.checkSelfPermission(this, it) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun discoveryPermissionGranted(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ||
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.ACCESS_FINE_LOCATION,
            ) == PackageManager.PERMISSION_GRANTED

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestPrinterPermissions" -> {
                        if (permissionsGranted()) {
                            result.success(true)
                        } else if (pendingPermissionResult != null) {
                            result.success("pending")
                        } else if (neededPermissions.isEmpty()) {
                            result.success(true)
                        } else {
                            pendingPermissionResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                neededPermissions,
                                permissionRequestCode,
                            )
                        }
                    }
                    "hasPrinterPermissions" -> {
                        result.success(permissionsGranted())
                    }
                    "requestDiscoveryPermissions" -> {
                        if (discoveryPermissionGranted()) {
                            result.success(true)
                        } else if (pendingDiscoveryPermissionResult != null) {
                            result.success("pending")
                        } else {
                            pendingDiscoveryPermissionResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.ACCESS_FINE_LOCATION),
                                discoveryPermissionRequestCode,
                            )
                        }
                    }
                    "hasDiscoveryPermissions" -> {
                        result.success(discoveryPermissionGranted())
                    }
                    "openPrinterPermissionSettings" -> {
                        try {
                            startActivity(
                                Intent(
                                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                    Uri.fromParts("package", packageName, null),
                                ),
                            )
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, shareChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "shareToWhatsApp" -> shareToWhatsApp(call, result)
                    "isWhatsAppInstalled" -> {
                        val packages = listOf("com.whatsapp", "com.whatsapp.w4b")
                        val installed = packages.any { pkg ->
                            try {
                                packageManager.getPackageInfo(pkg, 0)
                                true
                            } catch (e: Exception) {
                                false
                            }
                        }
                        result.success(installed)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, btChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getBondedDevices" -> getBondedDevices(result)
                    "startDiscovery" -> startDiscovery(result)
                    "cancelDiscovery" -> {
                        cancelDiscovery()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            btDiscoveryChannelName,
        ).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(
                    arguments: Any?,
                    events: EventChannel.EventSink?,
                ) {
                    discoverySink = events
                }

                override fun onCancel(arguments: Any?) {
                    cancelDiscovery()
                    discoverySink = null
                }
            },
        )

        // Deteksi printer USB (OTG/Type-C) + izin akses per perangkat.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, usbChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getPrinterClassDevices" -> {
                        try {
                            result.success(listUsbPrinterDevices())
                        } catch (e: Exception) {
                            result.error("usb_error", e.message, null)
                        }
                    }
                    "hasUsbPermission" -> {
                        val vendorId = call.argument<Int>("vendorId")
                        val productId = call.argument<Int>("productId")
                        if (vendorId == null || productId == null) {
                            result.success(false)
                        } else {
                            result.success(hasUsbPermission(vendorId, productId))
                        }
                    }
                    "requestUsbPermission" -> {
                        val vendorId = call.argument<Int>("vendorId")
                        val productId = call.argument<Int>("productId")
                        if (vendorId == null || productId == null) {
                            result.success(false)
                        } else {
                            requestUsbPermission(vendorId, productId, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun getBondedDevices(result: MethodChannel.Result) {
        val adapter = bluetoothAdapter
        if (adapter == null) {
            result.error("unavailable", "Bluetooth tidak tersedia di perangkat ini", null)
            return
        }
        try {
            val list = adapter.bondedDevices.map { device ->
                hashMapOf(
                    "address" to device.address,
                    "name" to (device.name ?: device.address),
                    "isBonded" to true,
                )
            }
            result.success(list)
        } catch (e: SecurityException) {
            result.error(
                "security",
                "Izin Bluetooth belum diberikan untuk membaca perangkat",
                null,
            )
        }
    }

    private val usbManager: UsbManager?
        get() = getSystemService(Context.USB_SERVICE) as? UsbManager

    /// Daftar perangkat USB yang interface-nya berkelas printer
    /// (`UsbConstants.USB_CLASS_PRINTER` = 7). Tanpa filter ini semua dongle
    /// OTG (flashdisk, kabel data, dsb) ikut muncul sebagai "USB Printer".
    private fun listUsbPrinterDevices(): List<HashMap<String, Any?>> {
        val manager = usbManager ?: return emptyList()
        return manager.deviceList.values
            .filter { device -> isPrinterClass(device) }
            .map { device ->
                hashMapOf(
                    "vendorId" to device.vendorId,
                    "productId" to device.productId,
                    "deviceName" to (device.productName ?: device.deviceName),
                    "productName" to (device.productName ?: device.deviceName),
                    "manufacturerName" to (device.manufacturerName ?: ""),
                    "deviceCount" to manager.deviceList.size,
                )
            }
    }

    private fun isPrinterClass(device: UsbDevice): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            val interfaceClass = device.interfaceCount.let { count ->
                (0 until count).any { index ->
                    device.getInterface(index).interfaceClass == UsbConstants.USB_CLASS_PRINTER
                }
            }
            if (interfaceClass) return true
        }
        // Perangkat lama tidak selalu melaporkan interface class. Cadangan:
        // nama produk yang jelas printer thermal.
        val label = listOfNotNull(device.productName, device.deviceName)
            .joinToString(" ").lowercase()
        return listOf("printer", "pos-", "thermal", "esc/pos", "rp80", "xprinter",
            "gprinter", "rtprinter", "tm-", "t80", "t82")
            .any { label.contains(it) }
    }

    private fun hasUsbPermission(vendorId: Int, productId: Int): Boolean {
        val manager = usbManager ?: return false
        val device = findUsbDevice(manager, vendorId, productId) ?: return false
        return manager.hasPermission(device)
    }

    private fun findUsbDevice(
        manager: UsbManager,
        vendorId: Int,
        productId: Int,
    ): UsbDevice? = manager.deviceList.values.firstOrNull {
        it.vendorId == vendorId && it.productId == productId
    }

    private fun requestUsbPermission(
        vendorId: Int,
        productId: Int,
        result: MethodChannel.Result,
    ) {
        val manager = usbManager
        val device = manager?.let { findUsbDevice(it, vendorId, productId) }
        if (manager == null || device == null) {
            result.success(false)
            return
        }
        if (manager.hasPermission(device)) {
            result.success(true)
            return
        }
        if (pendingUsbPermissionResult != null) {
            result.success("pending")
            return
        }

        val grantedAction = "$packageName.USB_PERMISSION_GRANTED"
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                if (intent?.action != grantedAction) return
                try {
                    unregisterReceiver(this)
                } catch (ignored: Exception) {
                }
                usbPermissionReceiver = null
                val ok = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
                pendingUsbPermissionResult?.success(ok)
                pendingUsbPermissionResult = null
            }
        }
        ContextCompat.registerReceiver(
            this,
            receiver,
            IntentFilter(grantedAction),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        usbPermissionReceiver = receiver

        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_MUTABLE
        } else {
            0
        }
        val pendingIntent = PendingIntent.getBroadcast(
            this,
            usbPermissionRequestCode,
            Intent(grantedAction),
            flags,
        )
        pendingUsbPermissionResult = result
        manager.requestPermission(device, pendingIntent)
    }

    @Suppress("DEPRECATION")
    private fun startDiscovery(result: MethodChannel.Result) {
        val adapter = bluetoothAdapter
        if (adapter == null) {
            result.error("unavailable", "Bluetooth tidak tersedia di perangkat ini", null)
            return
        }
        cancelDiscovery()

        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                when (intent?.action) {
                    BluetoothDevice.ACTION_FOUND -> {
                        val device: BluetoothDevice? =
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                intent.getParcelableExtra(
                                    BluetoothDevice.EXTRA_DEVICE,
                                    BluetoothDevice::class.java,
                                )
                            } else {
                                intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                            }
                        val address = device?.address ?: return
                        val name = try {
                            device.name ?: address
                        } catch (e: SecurityException) {
                            address
                        }
                        val isBonded =
                            device.bondState == BluetoothDevice.BOND_BONDED
                        discoverySink?.success(
                            hashMapOf(
                                "event" to "found",
                                "address" to address,
                                "name" to name,
                                "isBonded" to isBonded,
                            ),
                        )
                    }
                    BluetoothAdapter.ACTION_DISCOVERY_FINISHED -> {
                        discoverySink?.success(hashMapOf("event" to "finished"))
                    }
                }
            }
        }

        val filter = IntentFilter().apply {
            addAction(BluetoothDevice.ACTION_FOUND)
            addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
        }
        ContextCompat.registerReceiver(
            this,
            receiver,
            filter,
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        discoveryReceiver = receiver

        try {
            adapter.startDiscovery()
            result.success(true)
        } catch (e: SecurityException) {
            try {
                unregisterReceiver(receiver)
            } catch (ignored: Exception) {
            }
            discoveryReceiver = null
            result.error(
                "security",
                "Izin belum diberikan untuk memindai perangkat Bluetooth",
                null,
            )
        }
    }

    private fun cancelDiscovery() {
        discoveryReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (ignored: Exception) {
            }
        }
        discoveryReceiver = null
        try {
            bluetoothAdapter?.cancelDiscovery()
        } catch (ignored: SecurityException) {
        }
    }

    private fun shareToWhatsApp(call: MethodCall, result: MethodChannel.Result) {
        val text = call.argument<String>("text")
        val path = call.argument<String>("path")
        val packages = listOf("com.whatsapp", "com.whatsapp.w4b")

        for (pkg in packages) {
            try {
                val intent = Intent(Intent.ACTION_SEND).apply { setPackage(pkg) }
                if (path != null) {
                    val file = File(path)
                    if (!file.exists()) {
                        result.success(false)
                        return
                    }
                    val uri = FileProvider.getUriForFile(
                        this,
                        "$packageName.posqufile",
                        file,
                    )
                    intent.type = contentResolver.getType(uri) ?: "*/*"
                    intent.putExtra(Intent.EXTRA_STREAM, uri)
                    intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                } else {
                    intent.type = "text/plain"
                }
                if (!text.isNullOrEmpty()) {
                    intent.putExtra(Intent.EXTRA_TEXT, text)
                }
                startActivity(intent)
                result.success(true)
                return
            } catch (e: ActivityNotFoundException) {
                continue
            } catch (e: Exception) {
                continue
            }
        }
        result.success(false)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        val granted = grantResults.isNotEmpty() &&
            grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        when (requestCode) {
            permissionRequestCode -> {
                pendingPermissionResult?.success(granted)
                pendingPermissionResult = null
            }
            discoveryPermissionRequestCode -> {
                pendingDiscoveryPermissionResult?.success(granted)
                pendingDiscoveryPermissionResult = null
            }
        }
    }

    override fun onDestroy() {
        cancelDiscovery()
        usbPermissionReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (ignored: Exception) {
            }
        }
        usbPermissionReceiver = null
        pendingUsbPermissionResult = null
        discoverySink = null
        super.onDestroy()
    }
}
