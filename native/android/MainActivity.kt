package com.asm.accountant.asm_arabic_accountant

import android.Manifest
import android.app.Activity
import android.app.KeyguardManager
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.hardware.biometrics.BiometricPrompt
import android.location.LocationManager
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.nio.charset.StandardCharsets
import java.util.UUID
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.sin

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.asm.accountant/native"
        private const val REQ_PICK_TEXT = 4101
        private const val REQ_PICK_IMAGE = 4102
        private const val REQ_CAPTURE_IMAGE = 4103
        private const val REQ_DEVICE_CRED = 4104
        private const val REQ_BT_PERM = 4105
        private const val REQ_LOC_PERM = 4106
        private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    }

    private var pendingResult: MethodChannel.Result? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "playSound" -> {
                        val type = call.argument<String>("type") ?: "tap"
                        val pack = call.argument<String>("pack") ?: "crystal"
                        val volume = (call.argument<Double>("volume") ?: 0.7).toFloat().coerceIn(0f, 1f)
                        playSynthesizedSound(type, pack, volume)
                        result.success(true)
                    }

                    "authenticateBiometric" -> {
                        val title = call.argument<String>("title") ?: "ASM"
                        val subtitle = call.argument<String>("subtitle") ?: ""
                        val cancelLabel = call.argument<String>("cancel") ?: "Cancel"
                        authenticateDevice(title, subtitle, cancelLabel, result)
                    }

                    "getPairedPrinters" -> {
                        result.success(fetchPairedPrinters())
                    }

                    "printEscPos" -> {
                        val address = call.argument<String>("address") ?: ""
                        val text = call.argument<String>("text") ?: ""
                        val openDrawer = call.argument<Boolean>("openDrawer") ?: false
                        printThermalEscPos(address, text, openDrawer, result)
                    }

                    "pickTextFile" -> {
                        if (pendingResult != null) {
                            result.error("BUSY", "Another picker is active", null)
                            return@setMethodCallHandler
                        }
                        pendingResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }
                        startActivityForResult(intent, REQ_PICK_TEXT)
                    }

                    "pickDocumentImage" -> {
                        if (pendingResult != null) {
                            result.error("BUSY", "Another picker is active", null)
                            return@setMethodCallHandler
                        }
                        val fromCamera = call.argument<Boolean>("fromCamera") ?: false
                        pendingResult = result
                        if (fromCamera) {
                            val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE)
                            if (intent.resolveActivity(packageManager) != null) {
                                startActivityForResult(intent, REQ_CAPTURE_IMAGE)
                            } else {
                                pendingResult = null
                                result.success(null)
                            }
                        } else {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "image/*"
                            }
                            startActivityForResult(intent, REQ_PICK_IMAGE)
                        }
                    }

                    "getLastLocation" -> {
                        result.success(fetchLastLocation())
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun playSynthesizedSound(type: String, pack: String, volume: Float) {
        if (volume <= 0.01f) return
        Thread {
            try {
                val sampleRate = 22050
                val notes: List<Triple<Double, Int, Double>> = when (type) {
                    "cash" -> when (pack) {
                        "cyber" -> listOf(Triple(987.77, 55, 10.0), Triple(1318.51, 80, 9.0), Triple(1975.53, 150, 7.0))
                        "soft_zen" -> listOf(Triple(659.25, 70, 11.0), Triple(987.77, 130, 8.0))
                        else -> listOf(Triple(1318.51, 60, 12.0), Triple(1760.0, 65, 11.0), Triple(2637.02, 160, 7.0))
                    }
                    "success" -> when (pack) {
                        "cyber" -> listOf(Triple(587.33, 60, 10.0), Triple(880.0, 110, 8.0))
                        "soft_zen" -> listOf(Triple(523.25, 70, 12.0), Triple(659.25, 120, 9.0))
                        else -> listOf(Triple(783.99, 60, 11.0), Triple(1046.50, 130, 8.0))
                    }
                    "scan" -> listOf(Triple(2100.0, 65, 14.0))
                    "error" -> listOf(Triple(240.0, 95, 9.0), Triple(185.0, 130, 8.0))
                    "warning" -> listOf(Triple(440.0, 80, 10.0), Triple(392.0, 110, 9.0))
                    "delete" -> listOf(Triple(520.0, 50, 16.0), Triple(310.0, 80, 14.0))
                    "notify" -> listOf(Triple(880.0, 60, 12.0), Triple(1174.66, 120, 9.0))
                    "unlock" -> listOf(Triple(523.25, 50, 12.0), Triple(783.99, 60, 11.0), Triple(1046.50, 120, 8.0))
                    "sync" -> listOf(Triple(698.46, 55, 12.0), Triple(932.33, 100, 9.0))
                    else -> when (pack) {
                        "pos_pro" -> listOf(Triple(1150.0, 22, 35.0))
                        "soft_zen" -> listOf(Triple(620.0, 26, 40.0))
                        "cyber" -> listOf(Triple(1420.0, 20, 38.0))
                        else -> listOf(Triple(920.0, 24, 36.0))
                    }
                }

                var totalSamples = 0
                for ((_, durMs, _) in notes) {
                    totalSamples += (sampleRate * durMs) / 1000
                }
                if (totalSamples <= 0) return@Thread

                val pcm = ShortArray(totalSamples)
                var offset = 0
                for ((freq, durMs, decay) in notes) {
                    val count = (sampleRate * durMs) / 1000
                    for (i in 0 until count) {
                        val t = i.toDouble() / sampleRate
                        val env = exp(-t * decay)
                        val wave = sin(2.0 * PI * freq * t) + 0.25 * sin(4.0 * PI * freq * t)
                        val sample = (wave * env * 12000.0 * volume).toInt().coerceIn(-32767, 32767)
                        pcm[offset + i] = sample.toShort()
                    }
                    offset += count
                }

                val bufBytes = pcm.size * 2
                val track = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    AudioTrack.Builder()
                        .setAudioAttributes(
                            AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                .build()
                        )
                        .setAudioFormat(
                            AudioFormat.Builder()
                                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                                .setSampleRate(sampleRate)
                                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                                .build()
                        )
                        .setBufferSizeInBytes(bufBytes)
                        .setTransferMode(AudioTrack.MODE_STATIC)
                        .build()
                } else {
                    @Suppress("DEPRECATION")
                    AudioTrack(
                        AudioManager.STREAM_MUSIC,
                        sampleRate,
                        AudioFormat.CHANNEL_OUT_MONO,
                        AudioFormat.ENCODING_PCM_16BIT,
                        bufBytes,
                        AudioTrack.MODE_STATIC
                    )
                }

                track.write(pcm, 0, pcm.size)
                track.play()
                val sleepMs = (totalSamples * 1000L) / sampleRate + 60L
                Thread.sleep(sleepMs)
                track.stop()
                track.release()
            } catch (_: Exception) {
            }
        }.start()
    }

    private fun authenticateDevice(
        title: String,
        subtitle: String,
        cancelLabel: String,
        result: MethodChannel.Result
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            try {
                val prompt = BiometricPrompt.Builder(this)
                    .setTitle(title)
                    .setSubtitle(subtitle)
                    .setNegativeButton(cancelLabel, mainExecutor) { _, _ ->
                        result.success(false)
                    }
                    .build()

                prompt.authenticate(
                    CancellationSignal(),
                    mainExecutor,
                    object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(res: BiometricPrompt.AuthenticationResult?) {
                            result.success(true)
                        }

                        override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                            fallbackKeyguardAuth(title, subtitle, result)
                        }

                        override fun onAuthenticationFailed() {
                            // User can retry within dialog
                        }
                    }
                )
                return
            } catch (_: Exception) {
            }
        }
        fallbackKeyguardAuth(title, subtitle, result)
    }

    private fun fallbackKeyguardAuth(title: String, subtitle: String, result: MethodChannel.Result) {
        try {
            val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
            if (km != null && km.isKeyguardSecure) {
                @Suppress("DEPRECATION")
                val intent = km.createConfirmDeviceCredentialIntent(title, subtitle)
                if (intent != null && pendingResult == null) {
                    pendingResult = result
                    startActivityForResult(intent, REQ_DEVICE_CRED)
                    return
                }
            }
        } catch (_: Exception) {
        }
        result.success(false)
    }

    private fun hasBluetoothConnectPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    private fun getBtAdapter(): BluetoothAdapter? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            (getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter
        } else {
            @Suppress("DEPRECATION")
            BluetoothAdapter.getDefaultAdapter()
        }
    }

    private fun fetchPairedPrinters(): List<Map<String, String>> {
        if (!hasBluetoothConnectPermission()) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_CONNECT), REQ_BT_PERM)
            }
            return emptyList()
        }
        return try {
            val adapter = getBtAdapter() ?: return emptyList()
            if (!adapter.isEnabled) return emptyList()
            @Suppress("MissingPermission")
            val bonded = adapter.bondedDevices ?: emptySet()
            bonded.map { dev ->
                @Suppress("MissingPermission")
                mapOf(
                    "name" to (dev.name ?: "Bluetooth Device"),
                    "address" to (dev.address ?: "")
                )
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun printThermalEscPos(
        address: String,
        text: String,
        openDrawer: Boolean,
        result: MethodChannel.Result
    ) {
        if (address.isBlank()) {
            result.success(mapOf("ok" to false, "message" to "No printer address selected"))
            return
        }
        if (!hasBluetoothConnectPermission()) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_CONNECT), REQ_BT_PERM)
            }
            result.success(mapOf("ok" to false, "message" to "Bluetooth permission required"))
            return
        }

        Thread {
            var socket: BluetoothSocket? = null
            try {
                val adapter = getBtAdapter()
                    ?: throw IllegalStateException("Bluetooth unavailable")
                if (!adapter.isEnabled) {
                    throw IllegalStateException("Bluetooth is turned off")
                }
                val device = adapter.getRemoteDevice(address)
                @Suppress("MissingPermission")
                socket = device.createRfcommSocketToServiceRecord(SPP_UUID)
                @Suppress("MissingPermission")
                socket.connect()

                val out = socket.outputStream
                // ESC @ (Initialize printer)
                out.write(byteArrayOf(0x1B, 0x40))
                out.write(text.toByteArray(StandardCharsets.UTF_8))
                out.write(byteArrayOf(0x0A, 0x0A, 0x0A, 0x0A))
                // GS V 66 0 (Partial paper cut)
                out.write(byteArrayOf(0x1D, 0x56, 0x42, 0x00))
                if (openDrawer) {
                    // ESC p 0 25 250 (Cash drawer kick)
                    out.write(byteArrayOf(0x1B, 0x70, 0x00, 0x19, 0xFA.toByte()))
                }
                out.flush()
                mainHandler.post {
                    result.success(mapOf("ok" to true, "message" to "Printed"))
                }
            } catch (e: Exception) {
                mainHandler.post {
                    result.success(mapOf("ok" to false, "message" to (e.message ?: "Print failed")))
                }
            } finally {
                try {
                    socket?.close()
                } catch (_: Exception) {
                }
            }
        }.start()
    }

    private fun fetchLastLocation(): String? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val coarseOk = checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
            val fineOk = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
            if (!coarseOk && !fineOk) {
                requestPermissions(
                    arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION),
                    REQ_LOC_PERM
                )
                return null
            }
        }
        return try {
            val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return null
            @Suppress("MissingPermission")
            val loc = lm.getLastKnownLocation(LocationManager.GPS_PROVIDER)
                ?: lm.getLastKnownLocation(LocationManager.NETWORK_PROVIDER)
                ?: return null
            String.format("%.6f,%.6f", loc.latitude, loc.longitude)
        } catch (_: Exception) {
            null
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val res = pendingResult
        if (res == null) return

        when (requestCode) {
            REQ_DEVICE_CRED -> {
                pendingResult = null
                res.success(resultCode == Activity.RESULT_OK)
            }

            REQ_PICK_TEXT -> {
                pendingResult = null
                if (resultCode == Activity.RESULT_OK && data?.data != null) {
                    try {
                        val content = contentResolver.openInputStream(data.data!!)
                            ?.bufferedReader(StandardCharsets.UTF_8)
                            ?.use { it.readText() }
                        res.success(content)
                    } catch (_: Exception) {
                        res.success(null)
                    }
                } else {
                    res.success(null)
                }
            }

            REQ_PICK_IMAGE -> {
                pendingResult = null
                if (resultCode == Activity.RESULT_OK && data?.data != null) {
                    try {
                        val outFile = File(filesDir, "asm_doc_${System.currentTimeMillis()}.jpg")
                        contentResolver.openInputStream(data.data!!)?.use { input ->
                            FileOutputStream(outFile).use { output ->
                                input.copyTo(output)
                            }
                        }
                        res.success(outFile.absolutePath)
                    } catch (_: Exception) {
                        res.success(null)
                    }
                } else {
                    res.success(null)
                }
            }

            REQ_CAPTURE_IMAGE -> {
                pendingResult = null
                if (resultCode == Activity.RESULT_OK) {
                    try {
                        val bmp = data?.extras?.get("data") as? Bitmap
                        if (bmp != null) {
                            val outFile = File(filesDir, "asm_doc_${System.currentTimeMillis()}.jpg")
                            FileOutputStream(outFile).use { output ->
                                bmp.compress(Bitmap.CompressFormat.JPEG, 90, output)
                            }
                            res.success(outFile.absolutePath)
                        } else {
                            res.success(null)
                        }
                    } catch (_: Exception) {
                        res.success(null)
                    }
                } else {
                    res.success(null)
                }
            }
        }
    }
}
