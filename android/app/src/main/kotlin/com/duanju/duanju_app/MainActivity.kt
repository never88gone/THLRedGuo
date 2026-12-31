package com.duanju.duanju_app

import io.flutter.embedding.android.FlutterActivity
import android.app.UiModeManager
import android.app.ActivityManager
import android.app.AppOpsManager
import android.app.PictureInPictureParams
import android.os.Build
import android.os.Bundle
import android.os.BatteryManager
import android.os.PowerManager
import android.os.Process
import android.os.StatFs
import android.os.SystemClock
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Rect
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.net.ConnectivityManager
import android.net.Uri
import android.util.Rational
import android.view.InputDevice
import android.view.WindowManager
import android.provider.DocumentsContract
import android.provider.Settings
import java.io.File
import java.io.FileInputStream
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var headroomReadAt = 0L
    private var thermalHeadroom: Double? = null
    private var deviceChannel: MethodChannel? = null
    private var televisionMode = false
    private var pipAutoEnterEnabled = false
    private var pipAspectWidth = 16
    private var pipAspectHeight = 9
    private var pendingSafDirectoryResult: MethodChannel.Result? = null

    companion object {
        private const val REQUEST_CODE_SAF_EXPORT_DIR = 9401
    }
    private var pipSourceRect: Rect? = null

    @Suppress("DEPRECATION")
    private fun isTelevisionDevice(): Boolean {
        val configuration = resources.configuration
        val mode = (getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager)?.currentModeType
            ?: (configuration.uiMode and Configuration.UI_MODE_TYPE_MASK)
        if (mode == Configuration.UI_MODE_TYPE_TELEVISION ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK_ONLY) ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_TELEVISION) ||
            packageManager.hasSystemFeature("amazon.hardware.fire_tv")) {
            return true
        }
        if (mode == Configuration.UI_MODE_TYPE_CAR ||
            mode == Configuration.UI_MODE_TYPE_WATCH ||
            mode == Configuration.UI_MODE_TYPE_VR_HEADSET ||
            configuration.touchscreen != Configuration.TOUCHSCREEN_NOTOUCH ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN) ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY) ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_SENSOR_ACCELEROMETER) ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_AUTOMOTIVE) ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_WATCH) ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_PC)) {
            return false
        }
        val remoteNavigation = configuration.navigation == Configuration.NAVIGATION_DPAD ||
            InputDevice.getDeviceIds().any { id ->
                val device = InputDevice.getDevice(id)
                device != null && !device.isVirtual && device.supportsSource(InputDevice.SOURCE_DPAD)
            }
        return remoteNavigation || packageManager.hasSystemFeature(PackageManager.FEATURE_LIVE_TV)
    }

    override fun setRequestedOrientation(requestedOrientation: Int) {
        super.setRequestedOrientation(
            if (televisionMode) ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE else requestedOrientation
        )
    }

    private fun isSoftwareCodec(info: MediaCodecInfo): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            return info.isSoftwareOnly
        }
        val lower = info.name.lowercase()
        return lower.startsWith("omx.google.") ||
            lower.startsWith("c2.android.") ||
            lower.startsWith("omx.ffmpeg.") ||
            lower.contains(".sw.") ||
            lower.contains("google.")
    }

    private fun pickDecodersForMime(
        codecs: Array<MediaCodecInfo>,
        mimeType: String,
    ): Pair<String?, String?> {
        var hardwareCodec: String? = null
        var softwareCodec: String? = null
        for (info in codecs) {
            if (info.isEncoder) continue
            val supportsMime = info.supportedTypes.any { it.equals(mimeType, ignoreCase = true) }
            if (!supportsMime) continue
            val isHw = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                info.isHardwareAccelerated && !isSoftwareCodec(info)
            } else {
                !isSoftwareCodec(info)
            }
            if (isHw) {
                if (hardwareCodec == null) hardwareCodec = info.name
            } else {
                if (softwareCodec == null) softwareCodec = info.name
            }
        }
        return hardwareCodec to softwareCodec
    }

    @Suppress("DEPRECATION")
    private fun currentDisplayRefreshRate(): Double? {
        return runCatching {
            val rate = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display?.refreshRate
            } else {
                windowManager.defaultDisplay?.refreshRate
            }
            rate?.toDouble()?.takeIf { it.isFinite() && it > 0.0 }
        }.getOrNull()
    }

    private fun mediaCodecDiagnostics(): Map<String, Any?> {
        val codecs = runCatching {
            MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
        }.getOrDefault(emptyArray())
        val (hevcHw, hevcSw) = pickDecodersForMime(codecs, "video/hevc")
        val (avcHw, avcSw) = pickDecodersForMime(codecs, "video/avc")
        return mapOf(
            "hardware" to Build.HARDWARE,
            "board" to Build.BOARD,
            "model" to Build.MODEL,
            "sdkInt" to Build.VERSION.SDK_INT,
            "refreshRate" to currentDisplayRefreshRate(),
            "hevcHardware" to hevcHw,
            "hevcSoftware" to hevcSw,
            "avcHardware" to avcHw,
            "avcSoftware" to avcSw,
        )
    }

    private fun playbackPower(): Map<String, Any?> {
        val power = getSystemService(Context.POWER_SERVICE) as? PowerManager
        val activity = getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        val battery = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val now = SystemClock.elapsedRealtime()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
            (headroomReadAt == 0L || now - headroomReadAt >= 10000L)) {
            headroomReadAt = now
            thermalHeadroom = runCatching {
                power?.getThermalHeadroom(0)?.toDouble()?.takeIf { it.isFinite() }
            }.getOrNull()
        }
        val thermalStatus = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            power?.currentThermalStatus ?: PowerManager.THERMAL_STATUS_NONE
        } else 0
        return mapOf(
            "batterySaver" to (power?.isPowerSaveMode ?: false),
            "onBattery" to ((battery?.getIntExtra(BatteryManager.EXTRA_PLUGGED, -1) ?: -1) <= 0),
            "thermalStatus" to thermalStatus,
            "headroom" to thermalHeadroom,
            "lowMemory" to (activity?.isLowRamDevice ?: true),
            "gles" to (activity?.deviceConfigurationInfo?.reqGlEsVersion ?: 0)
        )
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        televisionMode = if (savedInstanceState?.containsKey("duanju.televisionMode") == true) {
            savedInstanceState.getBoolean("duanju.televisionMode")
        } else isTelevisionDevice()
        super.onCreate(savedInstanceState)
        if (televisionMode) {
            requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
            // 关键修复：大屏电视芯片（晶晨/联发科/瑞芯微/海思等）的硬件视频合成器 (HWC) 要求窗口保持不透明 (OPAQUE)。
            // 若错误设为 RGBA_8888 会引入透明通道，破坏视频硬件直通图层混合，导致电视端黑屏（有声音无图像）。
            window.setFormat(android.graphics.PixelFormat.OPAQUE)
            val lp = window.attributes
            lp.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
            window.attributes = lp
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            window.colorMode = ActivityInfo.COLOR_MODE_DEFAULT
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
            window.isStatusBarContrastEnforced = false
        }
    }

    override fun onResume() {
        super.onResume()
        if (televisionMode) requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putBoolean("duanju.televisionMode", televisionMode)
        super.onSaveInstanceState(outState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        deviceChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "duanju/device")
            .also { channel ->
                channel.setMethodCallHandler { call, result ->
                    when (call.method) {
                        "deviceInfo" -> {
                            val version = packageManager.getPackageInfo(packageName, 0).versionName
                            result.success(mapOf("television" to isTelevisionDevice(), "version" to version))
                        }
                        "supportedAbis" -> {
                            result.success(Build.SUPPORTED_ABIS.toList())
                        }
                        "availableStorageBytes" -> {
                            val path = call.argument<String>("path").orEmpty()
                            val available = runCatching {
                                val target = if (path.isNotBlank()) path else filesDir.absolutePath
                                StatFs(target).availableBytes
                            }.getOrNull()
                            result.success(available)
                        }
                        "cacheStats" -> {
                            result.success(mapOf("bytes" to nativeCacheBytes()))
                        }
                        "clearNativeCache" -> {
                            result.success(mapOf("freedBytes" to clearNativeCacheDirs()))
                        }
                        "setTelevisionMode" -> {
                            val enabled = call.argument<Boolean>("enabled")
                            if (enabled == null) {
                                result.error("invalid_display_mode", "缺少电视模式状态", null)
                            } else {
                                val changed = televisionMode != enabled
                                televisionMode = enabled
                                if (enabled || changed) {
                                    requestedOrientation = if (enabled) {
                                        ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                                    } else ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                                }
                                result.success(null)
                            }
                        }
                        "playbackPower" -> result.success(runCatching { playbackPower() }.getOrNull())
                        "systemProxy" -> {
                            val connection = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                            val proxy = connection.defaultProxy
                            val host = proxy?.host.orEmpty()
                            val address = if (host.isNotEmpty() && (proxy?.port ?: 0) > 0) {
                                "http://${if (host.contains(':')) "[$host]" else host}:${proxy!!.port}"
                            } else ""
                            result.success(mapOf(
                                "http" to address,
                                "https" to address,
                                "bypass" to (proxy?.exclusionList?.toList() ?: emptyList<String>()),
                                "pac" to (proxy != null && proxy.pacFileUrl != Uri.EMPTY)
                            ))
                        }
                        "pictureInPictureStatus" -> result.success(pictureInPictureStatus())
                        "updatePictureInPictureConfig" -> {
                            val autoEnter = call.argument<Boolean>("autoEnter") ?: false
                            val width = call.argument<Int>("width") ?: 16
                            val height = call.argument<Int>("height") ?: 9
                            result.success(
                                updatePictureInPictureConfig(
                                    autoEnter = autoEnter,
                                    width = width,
                                    height = height,
                                    left = call.argument<Int>("left"),
                                    top = call.argument<Int>("top"),
                                    right = call.argument<Int>("right"),
                                    bottom = call.argument<Int>("bottom"),
                                )
                            )
                        }
                        "enterPictureInPicture" -> {
                            val width = call.argument<Int>("width") ?: 16
                            val height = call.argument<Int>("height") ?: 9
                            result.success(enterPlayerPictureInPicture(
                                width,
                                height,
                                call.argument<Int>("left"),
                                call.argument<Int>("top"),
                                call.argument<Int>("right"),
                                call.argument<Int>("bottom")
                            ))
                        }
                        "getBrightness" -> {
                            if (televisionMode || isTelevisionDevice()) {
                                result.success(1.0)
                            } else {
                                val lp = window.attributes
                                val current = if (lp.screenBrightness >= 0f) {
                                    lp.screenBrightness.toDouble()
                                } else {
                                    try {
                                        val sys = Settings.System.getInt(
                                            contentResolver,
                                            Settings.System.SCREEN_BRIGHTNESS
                                        )
                                        (sys / 255.0).coerceIn(0.0, 1.0)
                                    } catch (e: Exception) {
                                        0.5
                                    }
                                }
                                result.success(current)
                            }
                        }
                        "setBrightness" -> {
                            if (televisionMode || isTelevisionDevice()) {
                                // 电视机由硬件自身画质引擎管理，忽略亮度覆写以保护电视原生画质与色阶
                                result.success(true)
                            } else {
                                val value = call.argument<Double>("brightness")?.toFloat()
                                if (value != null) {
                                    val lp = window.attributes
                                    lp.screenBrightness = value.coerceIn(0.01f, 1.0f)
                                    window.attributes = lp
                                    result.success(true)
                                } else {
                                    result.error("invalid_arg", "缺少亮度数值", null)
                                }
                            }
                        }
                        "resetBrightness" -> {
                            val lp = window.attributes
                            lp.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                            window.attributes = lp
                            result.success(true)
                        }
                        "openExternalPlayer" -> {
                            val url = call.argument<String>("url")
                            val title = call.argument<String>("title") ?: "短剧"
                            if (!url.isNullOrEmpty()) {
                                try {
                                    val intent = Intent(Intent.ACTION_VIEW).apply {
                                        setDataAndType(Uri.parse(url), "video/*")
                                        putExtra("title", title)
                                        putExtra("return_result", true)
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    startActivity(intent)
                                    result.success(true)
                                } catch (e: Exception) {
                                    result.error("no_player", "未找到外部播放器: ${e.message}", null)
                                }
                            } else {
                                result.error("invalid_url", "播放地址为空", null)
                            }
                        }
                        "mediaCodecDiagnostics" -> {
                            result.success(mediaCodecDiagnostics())
                        }
                        "pickSafExportDirectory" -> {
                            if (pendingSafDirectoryResult != null) {
                                result.error("picker_busy", "目录选择器已打开", null)
                            } else {
                                try {
                                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                                        addFlags(
                                            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                                                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                                        )
                                    }
                                    pendingSafDirectoryResult = result
                                    @Suppress("DEPRECATION")
                                    startActivityForResult(intent, REQUEST_CODE_SAF_EXPORT_DIR)
                                } catch (e: Exception) {
                                    pendingSafDirectoryResult = null
                                    result.error("picker_unavailable", e.message ?: "系统未提供目录选择器", null)
                                }
                            }
                        }
                        "probeSafDirectory" -> {
                            val treeUriString = call.argument<String>("treeUri").orEmpty()
                            Thread {
                                try {
                                    probeSafDirectory(treeUriString)
                                    runOnUiThread { result.success(true) }
                                } catch (e: Exception) {
                                    runOnUiThread {
                                        result.error("saf_probe_failed", e.message ?: "无法写入选定文件夹", null)
                                    }
                                }
                            }.start()
                        }
                        "writeFileToSafDirectory" -> {
                            val treeUriString = call.argument<String>("treeUri").orEmpty()
                            val subDir = call.argument<String>("subDir").orEmpty()
                            val fileName = call.argument<String>("fileName").orEmpty()
                            val sourcePath = call.argument<String>("sourcePath").orEmpty()
                            val mimeType = call.argument<String>("mimeType") ?: "video/mp4"
                            Thread {
                                try {
                                    val writtenUri = writeFileToSafDirectory(
                                        treeUriString = treeUriString,
                                        subDir = subDir,
                                        fileName = fileName,
                                        sourcePath = sourcePath,
                                        mimeType = mimeType,
                                    )
                                    runOnUiThread { result.success(writtenUri) }
                                } catch (e: Exception) {
                                    runOnUiThread {
                                        result.error("saf_write_failed", e.message ?: "写入选定目录失败", null)
                                    }
                                }
                            }.start()
                        }
                        else -> result.notImplemented()
                    }
                }
            }
    }

    private fun pictureInPictureSupported(): Boolean {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
    }

    private fun pictureInPicturePermitted(): Boolean {
        if (!pictureInPictureSupported()) return false
        val appOps = getSystemService(Context.APP_OPS_SERVICE) as? AppOpsManager ?: return true
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            appOps.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_PICTURE_IN_PICTURE, Process.myUid(), packageName)
        } else {
            @Suppress("DEPRECATION")
            appOps.checkOpNoThrow(AppOpsManager.OPSTR_PICTURE_IN_PICTURE, Process.myUid(), packageName)
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    private fun pictureInPictureStatus(): Map<String, Any> {
        val supported = pictureInPictureSupported()
        val permitted = supported && pictureInPicturePermitted()
        return mapOf(
            "supported" to (supported && permitted),
            "deviceSupported" to supported,
            "permitted" to permitted,
            "active" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && isInPictureInPictureMode)
        )
    }

    private fun parsePipSourceRect(left: Int?, top: Int?, right: Int?, bottom: Int?): Rect? {
        if (left == null || top == null || right == null || bottom == null || right <= left || bottom <= top) return null
        return Rect(left, top, right, bottom)
    }

    private fun buildPictureInPictureParams(
        width: Int, height: Int, sourceRect: Rect?, autoEnter: Boolean
    ): PictureInPictureParams {
        val safeWidth = width.coerceIn(1, 10000)
        val safeHeight = height.coerceIn(1, 10000)
        val rawRatio = safeWidth.toFloat() / safeHeight.toFloat()
        val (finalWidth, finalHeight) = when {
            rawRatio < 0.4185f -> Pair((10000f * 0.4185f).toInt(), 10000)
            rawRatio > 2.385f -> Pair((10000f * 2.385f).toInt(), 10000)
            else -> Pair(safeWidth, safeHeight)
        }
        val builder = PictureInPictureParams.Builder().setAspectRatio(Rational(finalWidth, finalHeight))
        if (sourceRect != null && sourceRect.width() > 0 && sourceRect.height() > 0) {
            builder.setSourceRectHint(sourceRect)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(autoEnter).setSeamlessResizeEnabled(true)
        }
        return builder.build()
    }

    private fun updatePictureInPictureConfig(
        autoEnter: Boolean, width: Int, height: Int,
        left: Int?, top: Int?, right: Int?, bottom: Int?
    ): Map<String, Any> {
        pipAutoEnterEnabled = autoEnter
        pipAspectWidth = width.coerceIn(1, 10000)
        pipAspectHeight = height.coerceIn(1, 10000)
        pipSourceRect = parsePipSourceRect(left, top, right, bottom)
        if (!pictureInPictureSupported() || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return pictureInPictureStatus()
        }
        runCatching {
            if (!isInPictureInPictureMode) {
                setPictureInPictureParams(
                    buildPictureInPictureParams(pipAspectWidth, pipAspectHeight, pipSourceRect, pipAutoEnterEnabled)
                )
            }
        }
        return pictureInPictureStatus()
    }

    private fun enterPlayerPictureInPicture(
        width: Int,
        height: Int,
        left: Int?,
        top: Int?,
        right: Int?,
        bottom: Int?
    ): Map<String, Any> {
        if (!pictureInPictureSupported()) return pictureInPictureStatus()
        if (!pictureInPicturePermitted()) {
            return pictureInPictureStatus() + mapOf("requested" to false, "error" to "permission_denied")
        }
        pipAutoEnterEnabled = true
        pipAspectWidth = width.coerceIn(1, 10000)
        pipAspectHeight = height.coerceIn(1, 10000)
        val rect = parsePipSourceRect(left, top, right, bottom)
        if (rect != null) {
            pipSourceRect = rect
        }
        return runCatching {
            val params = buildPictureInPictureParams(
                width = pipAspectWidth,
                height = pipAspectHeight,
                sourceRect = pipSourceRect,
                autoEnter = true,
            )
            val entered = enterPictureInPictureMode(params)
            pictureInPictureStatus() + ("requested" to entered)
        }.getOrElse { pictureInPictureStatus() }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (pipAutoEnterEnabled &&
            !isTelevisionDevice() &&
            pictureInPictureSupported() &&
            !isInPictureInPictureMode
        ) {
            enterPlayerPictureInPicture(
                width = pipAspectWidth,
                height = pipAspectHeight,
                left = pipSourceRect?.left,
                top = pipSourceRect?.top,
                right = pipSourceRect?.right,
                bottom = pipSourceRect?.bottom,
            )
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        deviceChannel?.invokeMethod(
            "pictureInPictureChanged",
            mapOf("active" to isInPictureInPictureMode)
        )
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        pipAutoEnterEnabled = false
        deviceChannel?.setMethodCallHandler(null)
        deviceChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQUEST_CODE_SAF_EXPORT_DIR) {
            val callback = pendingSafDirectoryResult
            pendingSafDirectoryResult = null
            if (resultCode != RESULT_OK || data?.data == null) {
                callback?.success(null)
                return
            }
            val treeUri = data.data!!
            val takeFlags = (data.flags and
                (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION))
                .let { if (it != 0) it else (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION) }
            runCatching { contentResolver.takePersistableUriPermission(treeUri, takeFlags) }
            callback?.success(treeUri.toString())
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun resolveSafFolderUri(treeUri: Uri, subDir: String): Uri {
        val rootDocId = DocumentsContract.getTreeDocumentId(treeUri)
        val rootDocUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, rootDocId)
        val trimmedSubDir = subDir.trim()
        if (trimmedSubDir.isEmpty()) return rootDocUri
        val existingId = findSafChildDocumentId(treeUri, rootDocId, trimmedSubDir, DocumentsContract.Document.MIME_TYPE_DIR)
        if (existingId != null) {
            return DocumentsContract.buildDocumentUriUsingTree(treeUri, existingId)
        }
        return DocumentsContract.createDocument(
            contentResolver,
            rootDocUri,
            DocumentsContract.Document.MIME_TYPE_DIR,
            trimmedSubDir,
        ) ?: throw IllegalStateException("无法在选定目录下创建文件夹: $trimmedSubDir")
    }

    private fun findSafChildDocumentId(
        treeUri: Uri,
        parentDocId: String,
        displayName: String,
        requiredMime: String?,
    ): String? {
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
        )
        contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
            val idCol = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
            val nameCol = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
            val mimeCol = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
            while (cursor.moveToNext()) {
                val name = if (nameCol >= 0) cursor.getString(nameCol) else null
                if (name == displayName) {
                    val mime = if (mimeCol >= 0) cursor.getString(mimeCol) else null
                    if (requiredMime == null || mime == requiredMime) {
                        if (idCol >= 0) return cursor.getString(idCol)
                    }
                }
            }
        }
        return null
    }

    private fun probeSafDirectory(treeUriString: String) {
        if (!treeUriString.startsWith("content://")) {
            throw IllegalArgumentException("无效的 SAF 目录地址")
        }
        val treeUri = Uri.parse(treeUriString)
        val rootDocId = DocumentsContract.getTreeDocumentId(treeUri)
        val rootDocUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, rootDocId)
        val probeName = ".thl_export_probe_${System.currentTimeMillis()}"
        val probeUri = DocumentsContract.createDocument(
            contentResolver,
            rootDocUri,
            "application/octet-stream",
            probeName,
        ) ?: throw IllegalStateException("所选文件夹不允许创建文件")
        try {
            contentResolver.openOutputStream(probeUri, "w")?.use { it.write(byteArrayOf(111, 107)) }
                ?: throw IllegalStateException("无法打开所选文件夹写入流")
        } finally {
            runCatching { DocumentsContract.deleteDocument(contentResolver, probeUri) }
        }
    }

    private fun writeFileToSafDirectory(
        treeUriString: String,
        subDir: String,
        fileName: String,
        sourcePath: String,
        mimeType: String,
    ): String {
        val srcFile = File(sourcePath)
        if (!srcFile.exists() || srcFile.length() <= 0L) {
            throw IllegalArgumentException("待写入的源文件不存在或为空")
        }
        val treeUri = Uri.parse(treeUriString)
        val targetFolderUri = resolveSafFolderUri(treeUri, subDir)
        val targetFolderDocId = DocumentsContract.getDocumentId(targetFolderUri)
        val existingFileId = findSafChildDocumentId(treeUri, targetFolderDocId, fileName, null)
        if (existingFileId != null) {
            val existingUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, existingFileId)
            runCatching { DocumentsContract.deleteDocument(contentResolver, existingUri) }
        }
        val targetDocUri = DocumentsContract.createDocument(
            contentResolver,
            targetFolderUri,
            mimeType,
            fileName,
        ) ?: throw IllegalStateException("无法创建导出文件: $fileName")
        try {
            contentResolver.openOutputStream(targetDocUri, "w")?.use { out ->
                FileInputStream(srcFile).use { input ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val read = input.read(buffer)
                        if (read <= 0) break
                        out.write(buffer, 0, read)
                    }
                    out.flush()
                }
            } ?: throw IllegalStateException("无法打开目标文件输出流")
            return targetDocUri.toString()
        } catch (e: Exception) {
            runCatching { DocumentsContract.deleteDocument(contentResolver, targetDocUri) }
            throw e
        }
    }

    private fun nativeCacheTargets(): List<File> {
        val targets = mutableListOf<File>()
        val cacheNames = setOf(
            "image_manager_disk_cache",
            "WebView",
            "app_webview",
            "org.chromium.android_webview",
            "http-cache",
            "okhttp",
            "exoplayer",
            "media3",
            "exo",
            "picasso-cache",
            "coil_disk_cache",
        )
        cacheDir.listFiles()?.forEach { child ->
            if (child.name in cacheNames) {
                targets.add(child)
            }
        }
        externalCacheDir?.listFiles()?.forEach { child ->
            if (child.name != "pure_core" && child.name != "THLRedLookDownloads") {
                targets.add(child)
            }
        }
        return targets
    }

    private fun fileOrDirBytes(file: File): Long {
        if (!file.exists()) return 0L
        if (file.isFile) return file.length()
        var total = 0L
        file.listFiles()?.forEach { child ->
            total += fileOrDirBytes(child)
        }
        return total
    }

    private fun deleteRecursivelySafe(file: File): Long {
        if (!file.exists()) return 0L
        if (file.isFile) {
            val len = file.length()
            return if (runCatching { file.delete() }.getOrDefault(false)) len else 0L
        }
        var freed = 0L
        file.listFiles()?.forEach { child ->
            freed += deleteRecursivelySafe(child)
        }
        runCatching { file.delete() }
        return freed
    }

    private fun nativeCacheBytes(): Long = nativeCacheTargets().sumOf { fileOrDirBytes(it) }

    private fun clearNativeCacheDirs(): Long = nativeCacheTargets().sumOf { deleteRecursivelySafe(it) }
}
