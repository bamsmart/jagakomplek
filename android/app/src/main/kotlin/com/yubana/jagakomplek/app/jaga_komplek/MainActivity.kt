package com.yubana.jagakomplek.app.jaga_komplek

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.net.Uri
import android.os.Build
import android.provider.ContactsContract
import android.provider.MediaStore
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.exifinterface.media.ExifInterface
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val CHANNEL_NAME = "com.yubana.jagakomplek/media_ocr"
        private const val REQUEST_CAMERA_PERMISSION = 9101
        private const val REQUEST_CAPTURE_PHOTO = 9102
        private const val REQUEST_PICK_IMAGE = 9103
        private const val REQUEST_PICK_CONTACT = 9104
        private const val REQUEST_PICK_MULTIPLE_IMAGES = 9105
        private const val MAX_MULTI_PICK = 10
        private const val MAX_IMAGE_DIMENSION = 1600
        private const val JPEG_QUALITY = 82
        private const val MIN_IMAGE_DIMENSION = 480
        private const val CACHE_MAX_AGE_MS = 3L * 24 * 60 * 60 * 1000
        private const val CAMERA_RECOVERY_PREFS = "jk_camera_recovery_v1"
        private const val KEY_PENDING_PATH = "pending_photo_path"
        private const val KEY_PENDING_OCR = "pending_run_ocr"
        private const val KEY_PENDING_MAX_DIM = "pending_max_dim"
        private const val KEY_PENDING_QUALITY = "pending_quality"
        private const val KEY_PENDING_TS = "pending_ts"
        // Wajah harus mengisi minimal 15% lebar foto; lebih kecil berarti bukan selfie.
        private const val MIN_FACE_SIZE = 0.15f
        private const val RECOVERY_MAX_AGE_MS = 30L * 60 * 1000
    }

    private val workerExecutor: ExecutorService = Executors.newSingleThreadExecutor()

    @Volatile
    private var textRecognizer: TextRecognizer? = null

    private fun getOrCreateTextRecognizer(): TextRecognizer {
        return textRecognizer ?: synchronized(this) {
            textRecognizer ?: TextRecognition.getClient(
                TextRecognizerOptions.DEFAULT_OPTIONS,
            ).also { textRecognizer = it }
        }
    }

    private fun replyOnUiThread(block: () -> Unit) {
        if (isDestroyed || isFinishing) return
        runOnUiThread {
            if (!isDestroyed && !isFinishing) {
                runCatching(block)
            }
        }
    }

    private var pendingResult: MethodChannel.Result? = null
    private var pendingPhotoFile: File? = null
    private var pendingPhotoUri: Uri? = null
    private var pendingPreferFrontCamera: Boolean = false
    private var pendingRunOcr: Boolean = false
    private var pendingMaxMultiPick: Int = MAX_MULTI_PICK
    private var pendingMaxDimension: Int = MAX_IMAGE_DIMENSION
    private var pendingJpegQuality: Int = JPEG_QUALITY

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Low-storage phones: drop photo copies older than 3 days from the cache.
        workerExecutor.execute { pruneOldCachedPhotos() }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "capturePhoto" -> handleCapturePhoto(call, result)
                    "pickImage" -> handlePickImage(call, result)
                    "pickMultipleImages" -> handlePickMultipleImages(call, result)
                    "pickContact" -> handlePickContact(result)
                    "recognizeText" -> handleRecognizeText(call, result)
                    // Selfie absen: wajah diperiksa di HP, foto tidak dikirim ke layanan lain.
                    "detectFace" -> handleDetectFace(call, result)
                    // Recovers a camera capture if Android killed the process on 2–3 GB RAM phones.
                    "recoverLostPhoto" -> handleRecoverLostPhoto(result)
                    // Permanent app internal storage directory (not OS-evictable cacheDir).
                    "getPersistentFilesDir" -> result.success(filesDir.absolutePath)
                    // Lets Dart pick system bar colors the OS version can draw.
                    "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                    // Exposes APK versionName+versionCode for onboarding footers.
                    "appVersion" -> handleAppVersion(result)
                    // Invite links and guard PINs are shared straight to WhatsApp.
                    "shareText" -> handleShareText(call, result)
                    // AB-01: committee invite straight to one WhatsApp chat.
                    "openWhatsApp" -> handleOpenWhatsApp(call, result)
                    // Tombol darurat: buka aplikasi telepon dengan nomor terisi.
                    "openDialer" -> handleOpenDialer(call, result)
                    // Kebijakan privasi dibuka di browser HP.
                    "openUrl" -> handleOpenUrl(call, result)
                    // Excel analytics and house templates shared via FileProvider.
                    "shareBytes" -> handleShareBytes(call, result)
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun handleAppVersion(result: MethodChannel.Result) {
        try {
            val info: PackageInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(
                    packageName,
                    PackageManager.PackageInfoFlags.of(0L),
                )
            } else {
                packageManager.getPackageInfo(packageName, 0)
            }
            val versionName = info.versionName.orEmpty().trim()
            val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                info.versionCode.toLong()
            }
            val formatted = if (versionName.isNotEmpty()) {
                "$versionName+$versionCode"
            } else {
                versionCode.toString()
            }
            result.success(formatted)
        } catch (_: Exception) {
            result.success(null)
        }
    }

    private fun handleShareText(call: MethodCall, result: MethodChannel.Result) {
        val text = call.argument<String>("text").orEmpty()
        if (text.isBlank()) {
            result.success(false)
            return
        }
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
        }
        try {
            startActivity(Intent.createChooser(send, "Bagikan lewat"))
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun handleOpenWhatsApp(call: MethodCall, result: MethodChannel.Result) {
        val phone = call.argument<String>("phone").orEmpty().filter { it.isDigit() }
        val text = call.argument<String>("text").orEmpty()
        if (phone.isBlank()) {
            result.success(false)
            return
        }
        val uri = Uri.parse("https://wa.me/$phone?text=" + Uri.encode(text))
        try {
            startActivity(Intent(Intent.ACTION_VIEW, uri))
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun handleOpenDialer(call: MethodCall, result: MethodChannel.Result) {
        val raw = call.argument<String>("phone").orEmpty().trim()
        val phone = (if (raw.startsWith("+")) "+" else "") + raw.filter { it.isDigit() }
        if (phone.trimStart('+').isBlank()) {
            result.success(false)
            return
        }
        try {
            startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$phone")))
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun handleOpenUrl(call: MethodCall, result: MethodChannel.Result) {
        val uri = Uri.parse(call.argument<String>("url").orEmpty().trim())
        if (uri.scheme != "https") {
            result.success(false)
            return
        }
        try {
            startActivity(Intent(Intent.ACTION_VIEW, uri))
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun handleShareBytes(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes")
        val rawName = call.argument<String>("fileName").orEmpty().ifBlank { "export.xlsx" }
        val sanitizedName = rawName
            .replace(Regex("\\.\\.+"), "_")
            .replace(Regex("[^A-Za-z0-9._-]"), "_")
            .trim('.')
        val safeName = sanitizedName.ifBlank { "export.xlsx" }
        val mimeType = call.argument<String>("mimeType").orEmpty().ifBlank { "application/octet-stream" }
        val subject = call.argument<String>("subject").orEmpty()
        if (bytes == null || bytes.isEmpty()) {
            result.success(false)
            return
        }
        try {
            val dir = File(cacheDir, "shared_exports").apply { mkdirs() }
            val outFile = File(dir, safeName)
            outFile.writeBytes(bytes)
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", outFile)
            val send = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, uri)
                if (subject.isNotBlank()) {
                    putExtra(Intent.EXTRA_SUBJECT, subject)
                }
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(send, "Bagikan file"))
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun handleCapturePhoto(call: MethodCall, result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("BUSY", "Operasi kamera/galeri lain sedang berlangsung.", null)
            return
        }
        pendingResult = result
        pendingPreferFrontCamera = call.argument<Boolean>("preferFrontCamera") ?: false
        pendingRunOcr = call.argument<Boolean>("runOcr") ?: false
        readCompressionArgs(call)

        val hasCameraPerm = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.CAMERA,
        ) == PackageManager.PERMISSION_GRANTED

        if (!hasCameraPerm) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.CAMERA),
                REQUEST_CAMERA_PERMISSION,
            )
            return
        }
        launchCameraIntent()
    }

    @Suppress("DEPRECATION")
    private fun launchCameraIntent() {
        val result = pendingResult ?: return
        try {
            val captureIntent = Intent(MediaStore.ACTION_IMAGE_CAPTURE)
            if (captureIntent.resolveActivity(packageManager) == null) {
                clearPending()
                result.error(
                    "NO_CAMERA_APP",
                    "Aplikasi kamera tidak ditemukan di perangkat ini.",
                    null,
                )
                return
            }

            val dir = File(cacheDir, "captured_photos").apply { mkdirs() }
            val photoFile = File(dir, "photo_${System.currentTimeMillis()}.jpg")
            val authority = "$packageName.fileprovider"
            val photoUri = FileProvider.getUriForFile(this, authority, photoFile)

            pendingPhotoFile = photoFile
            pendingPhotoUri = photoUri
            savePendingCameraState(photoFile)

            captureIntent.putExtra(MediaStore.EXTRA_OUTPUT, photoUri)
            captureIntent.addFlags(
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION,
            )
            captureIntent.clipData = ClipData.newUri(contentResolver, "captured_photo", photoUri)

            if (pendingPreferFrontCamera) {
                systemCameraPackage(captureIntent)?.let { captureIntent.setPackage(it) }
                captureIntent.putExtra("android.intent.extras.CAMERA_FACING", 1)
                captureIntent.putExtra("android.intent.extras.LENS_FACING_FRONT", 1)
                captureIntent.putExtra("android.intent.extra.USE_FRONT_CAMERA", true)
            }

            startActivityForResult(captureIntent, REQUEST_CAPTURE_PHOTO)
        } catch (e: Exception) {
            clearPending()
            result.error("CAMERA_ERROR", "Gagal membuka kamera: ${e.message}", null)
        }
    }

    @Suppress("DEPRECATION")
    private fun handlePickImage(call: MethodCall, result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("BUSY", "Operasi kamera/galeri lain sedang berlangsung.", null)
            return
        }
        pendingResult = result
        pendingRunOcr = call.argument<Boolean>("runOcr") ?: false
        readCompressionArgs(call)

        try {
            val pickIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val photoPicker = Intent(MediaStore.ACTION_PICK_IMAGES).apply {
                    type = "image/*"
                }
                if (photoPicker.resolveActivity(packageManager) != null) {
                    photoPicker
                } else {
                    Intent(Intent.ACTION_GET_CONTENT).apply {
                        type = "image/*"
                        addCategory(Intent.CATEGORY_OPENABLE)
                    }
                }
            } else {
                Intent(Intent.ACTION_GET_CONTENT).apply {
                    type = "image/*"
                    addCategory(Intent.CATEGORY_OPENABLE)
                }
            }
            startActivityForResult(pickIntent, REQUEST_PICK_IMAGE)
        } catch (e: Exception) {
            clearPending()
            result.error("GALLERY_ERROR", "Gagal membuka galeri foto: ${e.message}", null)
        }
    }

    @Suppress("DEPRECATION")
    private fun handlePickMultipleImages(call: MethodCall, result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("BUSY", "Operasi kamera/galeri lain sedang berlangsung.", null)
            return
        }
        pendingResult = result
        pendingRunOcr = call.argument<Boolean>("runOcr") ?: true
        val maxCount = (call.argument<Int>("maxCount") ?: MAX_MULTI_PICK).coerceIn(1, MAX_MULTI_PICK)
        pendingMaxMultiPick = maxCount
        readCompressionArgs(call)

        try {
            val pickIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val photoPicker = Intent(MediaStore.ACTION_PICK_IMAGES).apply {
                    type = "image/*"
                    putExtra(MediaStore.EXTRA_PICK_IMAGES_MAX, maxCount)
                }
                if (photoPicker.resolveActivity(packageManager) != null) {
                    photoPicker
                } else {
                    Intent(Intent.ACTION_GET_CONTENT).apply {
                        type = "image/*"
                        putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                        addCategory(Intent.CATEGORY_OPENABLE)
                    }
                }
            } else {
                Intent(Intent.ACTION_GET_CONTENT).apply {
                    type = "image/*"
                    putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                    addCategory(Intent.CATEGORY_OPENABLE)
                }
            }
            startActivityForResult(pickIntent, REQUEST_PICK_MULTIPLE_IMAGES)
        } catch (e: Exception) {
            clearPending()
            result.error("GALLERY_ERROR", "Gagal membuka galeri multi-foto: ${e.message}", null)
        }
    }

    @Suppress("DEPRECATION")
    private fun handlePickContact(result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("BUSY", "Operasi lain sedang berlangsung.", null)
            return
        }
        pendingResult = result
        try {
            val contactIntent = Intent(
                Intent.ACTION_PICK,
                ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
            )
            startActivityForResult(contactIntent, REQUEST_PICK_CONTACT)
        } catch (e: Exception) {
            clearPending()
            result.error("CONTACT_ERROR", "Gagal membuka daftar kontak HP: ${e.message}", null)
        }
    }

    private fun handleRecognizeText(call: MethodCall, result: MethodChannel.Result) {
        val filePath = call.argument<String>("filePath")
        val bytes = call.argument<ByteArray>("bytes")

        workerExecutor.execute {
            var decodedBitmap: Bitmap? = null
            try {
                val inputImage = when {
                    !filePath.isNullOrBlank() && File(filePath).exists() ->
                        InputImage.fromFilePath(this@MainActivity, Uri.fromFile(File(filePath)))
                    bytes != null && bytes.isNotEmpty() -> {
                        val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                            ?: throw IllegalArgumentException("Gambar tidak dapat didekode.")
                        decodedBitmap = bmp
                        InputImage.fromBitmap(bmp, 0)
                    }
                    else -> throw IllegalArgumentException("Data gambar kosong.")
                }

                val bitmapToRecycle = decodedBitmap
                runTextRecognition(
                    inputImage = inputImage,
                    onSuccess = { text ->
                        if (bitmapToRecycle != null && !bitmapToRecycle.isRecycled) {
                            bitmapToRecycle.recycle()
                        }
                        replyOnUiThread {
                            result.success(mapOf("rawText" to text))
                        }
                    },
                    onError = { err ->
                        if (bitmapToRecycle != null && !bitmapToRecycle.isRecycled) {
                            bitmapToRecycle.recycle()
                        }
                        replyOnUiThread {
                            result.error("OCR_FAILED", "Gagal membaca teks OCR: $err", null)
                        }
                    },
                )
            } catch (e: Exception) {
                val bmp = decodedBitmap
                if (bmp != null && !bmp.isRecycled) {
                    bmp.recycle()
                }
                replyOnUiThread {
                    result.error("OCR_FAILED", "Gagal memproses gambar OCR: ${e.message}", null)
                }
            }
        }
    }

    private fun handleDetectFace(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes")
        workerExecutor.execute {
            val bitmap = bytes?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
            if (bitmap == null) {
                replyOnUiThread { result.error("FACE_CHECK_FAILED", "Foto tidak dapat dibaca.", null) }
                return@execute
            }
            try {
                val detector = FaceDetection.getClient(
                    FaceDetectorOptions.Builder()
                        .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_ACCURATE)
                        .setMinFaceSize(MIN_FACE_SIZE)
                        .build(),
                )
                detector.process(InputImage.fromBitmap(bitmap, 0))
                    .addOnSuccessListener { faces ->
                        replyOnUiThread { result.success(faces.isNotEmpty()) }
                    }
                    .addOnFailureListener { e ->
                        replyOnUiThread { result.error("FACE_CHECK_FAILED", e.message, null) }
                    }
                    .addOnCompleteListener {
                        bitmap.recycle()
                        runCatching { detector.close() }
                    }
            } catch (e: Exception) {
                bitmap.recycle()
                replyOnUiThread { result.error("FACE_CHECK_FAILED", e.message, null) }
            }
        }
    }

    /**
     * Aplikasi "kamera palsu" bisa menjawab ACTION_IMAGE_CAPTURE dengan foto
     * galeri. Untuk selfie, pakai kamera bawaan HP bila ada.
     */
    @Suppress("DEPRECATION")
    private fun systemCameraPackage(intent: Intent): String? =
        packageManager.queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY)
            .map { it.activityInfo }
            .firstOrNull {
                (it.applicationInfo.flags and ApplicationInfo.FLAG_SYSTEM) != 0
            }
            ?.packageName

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_CAMERA_PERMISSION) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            if (granted) {
                launchCameraIntent()
            } else {
                val result = pendingResult
                clearPending()
                result?.error(
                    "CAMERA_PERMISSION_DENIED",
                    "Izin kamera ditolak. Aktifkan izin kamera di Pengaturan perangkat.",
                    null,
                )
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_CAPTURE_PHOTO &&
            requestCode != REQUEST_PICK_IMAGE &&
            requestCode != REQUEST_PICK_CONTACT &&
            requestCode != REQUEST_PICK_MULTIPLE_IMAGES
        ) {
            return
        }

        val result = pendingResult
        if (result == null) {
            if (requestCode == REQUEST_CAPTURE_PHOTO && resultCode != Activity.RESULT_OK) {
                clearPendingCameraState(deleteFile = true)
            }
            return
        }
        val runOcr = pendingRunOcr
        val maxMultiPick = pendingMaxMultiPick
        val capturedFile = pendingPhotoFile
        val maxDimension = pendingMaxDimension
        val jpegQuality = pendingJpegQuality

        if (resultCode != Activity.RESULT_OK) {
            capturedFile?.delete()
            clearPendingCameraState(deleteFile = false)
            clearPending()
            result.success(null)
            return
        }

        when (requestCode) {
            REQUEST_PICK_CONTACT -> {
                clearPending()
                val contactUri = data?.data
                if (contactUri == null) {
                    result.success(null)
                    return
                }
                readPickedContact(contactUri, result)
            }
            REQUEST_PICK_MULTIPLE_IMAGES -> {
                clearPending()
                val uris = mutableListOf<Uri>()
                val clip = data?.clipData
                if (clip != null) {
                    val count = clip.itemCount.coerceAtMost(maxMultiPick)
                    for (i in 0 until count) {
                        clip.getItemAt(i)?.uri?.let { uris.add(it) }
                    }
                } else {
                    data?.data?.let { uris.add(it) }
                }
                if (uris.isEmpty()) {
                    result.success(emptyList<Map<String, Any?>>())
                    return
                }
                processMultipleImageUris(
                    uris = uris,
                    runOcr = runOcr,
                    maxDimension = maxDimension,
                    jpegQuality = jpegQuality,
                    result = result,
                )
            }
            REQUEST_CAPTURE_PHOTO -> {
                clearPendingCameraState(deleteFile = false)
                clearPending()
                if (capturedFile == null || !capturedFile.exists() || capturedFile.length() == 0L) {
                    result.error("CAMERA_EMPTY", "Foto kamera tidak tersimpan.", null)
                    return
                }
                processImageUri(
                    sourceUri = Uri.fromFile(capturedFile),
                    tempSourceFileToDelete = capturedFile,
                    runOcr = runOcr,
                    maxDimension = maxDimension,
                    jpegQuality = jpegQuality,
                    result = result,
                )
            }
            else -> {
                clearPending()
                val selectedUri = data?.data
                if (selectedUri == null) {
                    result.success(null)
                    return
                }
                processImageUri(
                    sourceUri = selectedUri,
                    tempSourceFileToDelete = null,
                    runOcr = runOcr,
                    maxDimension = maxDimension,
                    jpegQuality = jpegQuality,
                    result = result,
                )
            }
        }
    }

    private fun readPickedContact(contactUri: Uri, result: MethodChannel.Result) {
        workerExecutor.execute {
            try {
                val projection = arrayOf(
                    ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                    ContactsContract.CommonDataKinds.Phone.NUMBER,
                )
                var name = ""
                var phone = ""
                contentResolver.query(contactUri, projection, null, null, null)?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val nameIdx = cursor.getColumnIndex(
                            ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                        )
                        val numIdx = cursor.getColumnIndex(
                            ContactsContract.CommonDataKinds.Phone.NUMBER,
                        )
                        if (nameIdx >= 0) name = cursor.getString(nameIdx).orEmpty().trim()
                        if (numIdx >= 0) phone = cursor.getString(numIdx).orEmpty().trim()
                    }
                }
                val normalized = normalizeIndonesianPhone(phone)
                replyOnUiThread {
                    result.success(mapOf("name" to name, "phone" to normalized))
                }
            } catch (e: Exception) {
                replyOnUiThread {
                    result.error("CONTACT_READ_ERROR", "Gagal membaca kontak: ${e.message}", null)
                }
            }
        }
    }

    private fun normalizeIndonesianPhone(raw: String): String {
        val digits = raw.filter { it.isDigit() }
        return when {
            digits.startsWith("620") && digits.length >= 11 -> digits.substring(2)
            digits.startsWith("62") && digits.length >= 10 -> "0${digits.substring(2)}"
            digits.startsWith("8") && digits.length >= 9 -> "0$digits"
            else -> digits
        }
    }

    private fun processMultipleImageUris(
        uris: List<Uri>,
        runOcr: Boolean,
        maxDimension: Int,
        jpegQuality: Int,
        result: MethodChannel.Result,
    ) {
        workerExecutor.execute {
            val dir = File(cacheDir, "captured_photos").apply { mkdirs() }
            val items = mutableListOf<Map<String, Any?>>()
            var lastError: Exception? = null
            for ((index, uri) in uris.withIndex()) {
                val cachedOriginal = File(dir, "msrc_${System.currentTimeMillis()}_$index.jpg")
                try {
                    contentResolver.openInputStream(uri)?.use { input ->
                        FileOutputStream(cachedOriginal).use { output ->
                            input.copyTo(output)
                        }
                    } ?: continue

                    val compressedBytes =
                        compressAndOrientJpeg(cachedOriginal, maxDimension, jpegQuality)
                    val finalFile = File(dir, "mimg_${System.currentTimeMillis()}_$index.jpg")
                    FileOutputStream(finalFile).use { it.write(compressedBytes) }

                    var ocrText: String? = null
                    if (runOcr) {
                        val latch = java.util.concurrent.CountDownLatch(1)
                        val inputImage = InputImage.fromFilePath(
                            this@MainActivity,
                            Uri.fromFile(finalFile),
                        )
                        runTextRecognition(
                            inputImage = inputImage,
                            onSuccess = { text ->
                                ocrText = text
                                latch.countDown()
                            },
                            onError = { _ ->
                                ocrText = ""
                                latch.countDown()
                            },
                        )
                        latch.await(10, java.util.concurrent.TimeUnit.SECONDS)
                    }
                    items.add(
                        mapOf(
                            "bytes" to compressedBytes,
                            "filePath" to finalFile.absolutePath,
                            "ocrText" to ocrText,
                        ),
                    )
                } catch (e: Exception) {
                    // Isolate single corrupt/unreadable photo so valid receipts still succeed.
                    lastError = e
                } finally {
                    cachedOriginal.delete()
                }
            }
            if (items.isEmpty() && lastError != null) {
                replyOnUiThread {
                    result.error(
                        "MULTI_IMAGE_FAILED",
                        "Gagal memproses beberapa foto: ${lastError.message}",
                        null,
                    )
                }
            } else {
                replyOnUiThread {
                    result.success(items)
                }
            }
        }
    }

    private fun processImageUri(
        sourceUri: Uri,
        tempSourceFileToDelete: File?,
        runOcr: Boolean,
        maxDimension: Int,
        jpegQuality: Int,
        result: MethodChannel.Result,
    ) {
        workerExecutor.execute {
            val dir = File(cacheDir, "captured_photos").apply { mkdirs() }
            val cachedOriginal = File(dir, "src_${System.currentTimeMillis()}.jpg")
            try {
                // Copy into app cache so ML Kit and compression work reliably with scoped storage URIs.
                contentResolver.openInputStream(sourceUri)?.use { input ->
                    FileOutputStream(cachedOriginal).use { output ->
                        input.copyTo(output)
                    }
                } ?: throw IllegalStateException("Tidak dapat membaca berkas gambar.")

                val compressedBytes =
                    compressAndOrientJpeg(cachedOriginal, maxDimension, jpegQuality)
                val finalFile = File(dir, "img_${System.currentTimeMillis()}.jpg")
                FileOutputStream(finalFile).use { it.write(compressedBytes) }

                if (!runOcr) {
                    replyOnUiThread {
                        result.success(
                            mapOf(
                                "bytes" to compressedBytes,
                                "filePath" to finalFile.absolutePath,
                                "ocrText" to null,
                            ),
                        )
                    }
                    return@execute
                }

                // 1600 px is plenty for bank-receipt text and keeps memory low.
                val inputImage =
                    InputImage.fromFilePath(this@MainActivity, Uri.fromFile(finalFile))
                runTextRecognition(
                    inputImage = inputImage,
                    onSuccess = { recognizedText ->
                        replyOnUiThread {
                            result.success(
                                mapOf(
                                    "bytes" to compressedBytes,
                                    "filePath" to finalFile.absolutePath,
                                    "ocrText" to recognizedText,
                                ),
                            )
                        }
                    },
                    onError = { _ ->
                        replyOnUiThread {
                            result.success(
                                mapOf(
                                    "bytes" to compressedBytes,
                                    "filePath" to finalFile.absolutePath,
                                    "ocrText" to "",
                                ),
                            )
                        }
                    },
                )
            } catch (e: Exception) {
                replyOnUiThread {
                    result.error(
                        "IMAGE_DECODE_FAILED",
                        "Gagal memproses foto: ${e.message}",
                        null,
                    )
                }
            } finally {
                tempSourceFileToDelete?.delete()
                cachedOriginal.delete()
            }
        }
    }

    private fun runTextRecognition(
        inputImage: InputImage,
        onSuccess: (String) -> Unit,
        onError: (String) -> Unit,
    ) {
        getOrCreateTextRecognizer().process(inputImage)
            .addOnSuccessListener { visionText ->
                val sortedLines = visionText.textBlocks
                    .sortedBy { it.boundingBox?.top ?: Int.MAX_VALUE }
                    .joinToString("\n") { it.text }
                val finalText = sortedLines.ifBlank { visionText.text }
                onSuccess(finalText)
            }
            .addOnFailureListener { e ->
                onError(e.message ?: "OCR tidak tersedia")
            }
    }

    private fun readCompressionArgs(call: MethodCall) {
        pendingMaxDimension = (call.argument<Int>("maxDimension") ?: MAX_IMAGE_DIMENSION)
            .coerceIn(MIN_IMAGE_DIMENSION, MAX_IMAGE_DIMENSION)
        pendingJpegQuality = (call.argument<Int>("jpegQuality") ?: JPEG_QUALITY)
            .coerceIn(50, 95)
    }

    private fun pruneOldCachedPhotos() {
        runCatching {
            val dir = File(cacheDir, "captured_photos")
            val cutoff = System.currentTimeMillis() - CACHE_MAX_AGE_MS
            dir.listFiles()?.forEach { f ->
                if (f.isFile && f.lastModified() < cutoff) f.delete()
            }
        }
    }

    private fun compressAndOrientJpeg(
        file: File,
        maxDimension: Int = MAX_IMAGE_DIMENSION,
        jpegQuality: Int = JPEG_QUALITY,
    ): ByteArray {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.absolutePath, bounds)

        var sampleSize = 1
        val maxSide = maxOf(bounds.outWidth, bounds.outHeight)
        while (maxSide / sampleSize > maxDimension * 2) {
            sampleSize *= 2
        }

        val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
        var bitmap = BitmapFactory.decodeFile(file.absolutePath, decodeOpts)
            ?: throw IllegalStateException("Format gambar tidak didukung.")

        try {
            // Normalize EXIF orientation (including mirrored orientations) so photos render upright.
            val orientation = try {
                ExifInterface(file.absolutePath).getAttributeInt(
                    ExifInterface.TAG_ORIENTATION,
                    ExifInterface.ORIENTATION_NORMAL,
                )
            } catch (_: Exception) {
                ExifInterface.ORIENTATION_NORMAL
            }

            val longest = maxOf(bitmap.width, bitmap.height)
            val scale = if (longest > maxDimension) {
                maxDimension.toFloat() / longest.toFloat()
            } else {
                1f
            }

            val needsOrientation = orientation != ExifInterface.ORIENTATION_NORMAL &&
                orientation != ExifInterface.ORIENTATION_UNDEFINED
            if (needsOrientation || scale < 1f) {
                val matrix = Matrix().apply {
                    if (scale < 1f) postScale(scale, scale)
                    when (orientation) {
                        ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> postScale(-1f, 1f)
                        ExifInterface.ORIENTATION_ROTATE_180 -> postRotate(180f)
                        ExifInterface.ORIENTATION_FLIP_VERTICAL -> postScale(1f, -1f)
                        ExifInterface.ORIENTATION_TRANSPOSE -> {
                            postRotate(90f)
                            postScale(-1f, 1f)
                        }
                        ExifInterface.ORIENTATION_ROTATE_90 -> postRotate(90f)
                        ExifInterface.ORIENTATION_TRANSVERSE -> {
                            postRotate(270f)
                            postScale(-1f, 1f)
                        }
                        ExifInterface.ORIENTATION_ROTATE_270 -> postRotate(270f)
                    }
                }
                val transformed = Bitmap.createBitmap(
                    bitmap,
                    0,
                    0,
                    bitmap.width,
                    bitmap.height,
                    matrix,
                    true,
                )
                if (transformed != bitmap) {
                    bitmap.recycle()
                    bitmap = transformed
                }
            }

            val maxBytes = if (maxDimension <= 1024) 450 * 1024 else 900 * 1024
            val stream = ByteArrayOutputStream()
            var q = jpegQuality
            bitmap.compress(Bitmap.CompressFormat.JPEG, q, stream)
            while (stream.size() > maxBytes && q > 45) {
                stream.reset()
                q = (q - 12).coerceAtLeast(45)
                bitmap.compress(Bitmap.CompressFormat.JPEG, q, stream)
            }
            return stream.toByteArray()
        } finally {
            if (!bitmap.isRecycled) {
                bitmap.recycle()
            }
        }
    }

    private fun savePendingCameraState(photoFile: File) {
        runCatching {
            getSharedPreferences(CAMERA_RECOVERY_PREFS, MODE_PRIVATE)
                .edit()
                .putString(KEY_PENDING_PATH, photoFile.absolutePath)
                .putBoolean(KEY_PENDING_OCR, pendingRunOcr)
                .putInt(KEY_PENDING_MAX_DIM, pendingMaxDimension)
                .putInt(KEY_PENDING_QUALITY, pendingJpegQuality)
                .putLong(KEY_PENDING_TS, System.currentTimeMillis())
                .apply()
        }
    }

    private fun clearPendingCameraState(deleteFile: Boolean) {
        runCatching {
            val prefs = getSharedPreferences(CAMERA_RECOVERY_PREFS, MODE_PRIVATE)
            if (deleteFile) {
                val path = prefs.getString(KEY_PENDING_PATH, null)
                if (!path.isNullOrBlank()) {
                    File(path).delete()
                }
            }
            prefs.edit().clear().apply()
        }
    }

    private fun handleRecoverLostPhoto(result: MethodChannel.Result) {
        val prefs = getSharedPreferences(CAMERA_RECOVERY_PREFS, MODE_PRIVATE)
        val path = prefs.getString(KEY_PENDING_PATH, null)
        val ts = prefs.getLong(KEY_PENDING_TS, 0L)
        val runOcr = prefs.getBoolean(KEY_PENDING_OCR, false)
        val maxDim = prefs.getInt(KEY_PENDING_MAX_DIM, MAX_IMAGE_DIMENSION)
        val quality = prefs.getInt(KEY_PENDING_QUALITY, JPEG_QUALITY)

        if (path.isNullOrBlank()) {
            result.success(null)
            return
        }
        val file = File(path)
        val isExpired = System.currentTimeMillis() - ts > RECOVERY_MAX_AGE_MS
        if (isExpired || !file.exists() || file.length() == 0L) {
            clearPendingCameraState(deleteFile = true)
            result.success(null)
            return
        }
        clearPendingCameraState(deleteFile = false)
        processImageUri(
            sourceUri = Uri.fromFile(file),
            tempSourceFileToDelete = file,
            runOcr = runOcr,
            maxDimension = maxDim,
            jpegQuality = quality,
            result = result,
        )
    }

    private fun clearPending() {
        pendingResult = null
        pendingPhotoFile = null
        pendingPhotoUri = null
        pendingPreferFrontCamera = false
        pendingRunOcr = false
        pendingMaxMultiPick = MAX_MULTI_PICK
        pendingMaxDimension = MAX_IMAGE_DIMENSION
        pendingJpegQuality = JPEG_QUALITY
    }

    override fun onDestroy() {
        clearPending()
        workerExecutor.shutdown()
        textRecognizer?.let { recognizer ->
            runCatching { recognizer.close() }
        }
        textRecognizer = null
        super.onDestroy()
    }
}
