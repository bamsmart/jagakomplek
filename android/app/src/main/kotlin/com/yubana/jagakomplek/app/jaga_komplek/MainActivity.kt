package com.yubana.jagakomplek.app.jaga_komplek

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.exifinterface.media.ExifInterface
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "com.yubana.jagakomplek/media_ocr"
        private const val REQUEST_CAMERA_PERMISSION = 9101
        private const val REQUEST_CAPTURE_PHOTO = 9102
        private const val REQUEST_PICK_IMAGE = 9103
        private const val MAX_IMAGE_DIMENSION = 1600
        private const val JPEG_QUALITY = 82
        private const val MIN_IMAGE_DIMENSION = 480
        private const val CACHE_MAX_AGE_MS = 3L * 24 * 60 * 60 * 1000
    }

    private val workerExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private val textRecognizer: TextRecognizer by lazy {
        TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
    }

    private var pendingResult: MethodChannel.Result? = null
    private var pendingPhotoFile: File? = null
    private var pendingPhotoUri: Uri? = null
    private var pendingPreferFrontCamera: Boolean = false
    private var pendingRunOcr: Boolean = false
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
                    "recognizeText" -> handleRecognizeText(call, result)
                    // Lets Dart pick system bar colors the OS version can draw.
                    "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                    // Invite links and guard PINs are shared straight to WhatsApp.
                    "shareText" -> handleShareText(call, result)
                    else -> result.notImplemented()
                }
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
        } catch (e: Exception) {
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

            captureIntent.putExtra(MediaStore.EXTRA_OUTPUT, photoUri)
            captureIntent.addFlags(
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION,
            )
            captureIntent.clipData = ClipData.newUri(contentResolver, "captured_photo", photoUri)

            if (pendingPreferFrontCamera) {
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

    private fun handleRecognizeText(call: MethodCall, result: MethodChannel.Result) {
        val filePath = call.argument<String>("filePath")
        val bytes = call.argument<ByteArray>("bytes")

        workerExecutor.execute {
            try {
                val inputImage = when {
                    !filePath.isNullOrBlank() && File(filePath).exists() ->
                        InputImage.fromFilePath(this@MainActivity, Uri.fromFile(File(filePath)))
                    bytes != null && bytes.isNotEmpty() -> {
                        val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                            ?: throw IllegalArgumentException("Gambar tidak dapat didekode.")
                        InputImage.fromBitmap(bmp, 0)
                    }
                    else -> throw IllegalArgumentException("Data gambar kosong.")
                }

                runTextRecognition(
                    inputImage = inputImage,
                    onSuccess = { text ->
                        runOnUiThread {
                            result.success(mapOf("rawText" to text))
                        }
                    },
                    onError = { err ->
                        runOnUiThread {
                            result.error("OCR_FAILED", "Gagal membaca teks OCR: $err", null)
                        }
                    },
                )
            } catch (e: Exception) {
                runOnUiThread {
                    result.error("OCR_FAILED", "Gagal memproses gambar OCR: ${e.message}", null)
                }
            }
        }
    }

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
        if (requestCode != REQUEST_CAPTURE_PHOTO && requestCode != REQUEST_PICK_IMAGE) {
            return
        }

        val result = pendingResult ?: return
        val runOcr = pendingRunOcr
        val capturedFile = pendingPhotoFile
        val maxDimension = pendingMaxDimension
        val jpegQuality = pendingJpegQuality

        if (resultCode != Activity.RESULT_OK) {
            capturedFile?.delete()
            clearPending()
            result.success(null)
            return
        }

        if (requestCode == REQUEST_CAPTURE_PHOTO) {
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
        } else if (requestCode == REQUEST_PICK_IMAGE) {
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

    private fun processImageUri(
        sourceUri: Uri,
        tempSourceFileToDelete: File?,
        runOcr: Boolean,
        maxDimension: Int,
        jpegQuality: Int,
        result: MethodChannel.Result,
    ) {
        workerExecutor.execute {
            try {
                // Copy into app cache so ML Kit and compression work reliably with scoped storage URIs.
                val dir = File(cacheDir, "captured_photos").apply { mkdirs() }
                val cachedOriginal = File(dir, "src_${System.currentTimeMillis()}.jpg")
                contentResolver.openInputStream(sourceUri)?.use { input ->
                    FileOutputStream(cachedOriginal).use { output ->
                        input.copyTo(output)
                    }
                } ?: throw IllegalStateException("Tidak dapat membaca berkas gambar.")
                tempSourceFileToDelete?.delete()

                val compressedBytes =
                    compressAndOrientJpeg(cachedOriginal, maxDimension, jpegQuality)
                val finalFile = File(dir, "img_${System.currentTimeMillis()}.jpg")
                FileOutputStream(finalFile).use { it.write(compressedBytes) }
                // The full-resolution copy is no longer needed: OCR reads the
                // compressed file (decoding a 48 MP original can run a 2 GB phone
                // out of memory).
                cachedOriginal.delete()

                if (!runOcr) {
                    runOnUiThread {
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
                        runOnUiThread {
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
                        runOnUiThread {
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
                runOnUiThread {
                    result.error(
                        "IMAGE_DECODE_FAILED",
                        "Gagal memproses foto: ${e.message}",
                        null,
                    )
                }
            }
        }
    }

    private fun runTextRecognition(
        inputImage: InputImage,
        onSuccess: (String) -> Unit,
        onError: (String) -> Unit,
    ) {
        textRecognizer.process(inputImage)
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

        // Normalize EXIF orientation so portrait camera photos render upright.
        val rotationDegrees = try {
            when (
                ExifInterface(file.absolutePath).getAttributeInt(
                    ExifInterface.TAG_ORIENTATION,
                    ExifInterface.ORIENTATION_NORMAL,
                )
            ) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }
        } catch (_: Exception) {
            0f
        }

        val longest = maxOf(bitmap.width, bitmap.height)
        val scale = if (longest > maxDimension) {
            maxDimension.toFloat() / longest.toFloat()
        } else {
            1f
        }

        if (rotationDegrees != 0f || scale < 1f) {
            val matrix = Matrix().apply {
                if (scale < 1f) postScale(scale, scale)
                if (rotationDegrees != 0f) postRotate(rotationDegrees)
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

        val stream = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.JPEG, jpegQuality, stream)
        bitmap.recycle()
        return stream.toByteArray()
    }

    private fun clearPending() {
        pendingResult = null
        pendingPhotoFile = null
        pendingPhotoUri = null
        pendingPreferFrontCamera = false
        pendingRunOcr = false
        pendingMaxDimension = MAX_IMAGE_DIMENSION
        pendingJpegQuality = JPEG_QUALITY
    }

    override fun onDestroy() {
        super.onDestroy()
        workerExecutor.shutdown()
        runCatching { textRecognizer.close() }
    }
}
