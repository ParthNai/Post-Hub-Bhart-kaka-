package com.panchayatpost.panchayat_post

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.StaticOverlaySettings
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    private val compositorChannel = "com.panchayatpost/video_compositor"
    private val workerExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE,
        )
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, compositorChannel)
            .setMethodCallHandler { call, result ->
                if (call.method == "composeBottomFrame") {
                    val videoPath = call.argument<String>("videoPath")
                    val overlayPngPath = call.argument<String>("overlayPngPath")
                    val outputPath = call.argument<String>("outputPath")
                    if (videoPath.isNullOrBlank() ||
                        overlayPngPath.isNullOrBlank() ||
                        outputPath.isNullOrBlank()
                    ) {
                        result.error(
                            "INVALID_ARGS",
                            "videoPath, overlayPngPath, and outputPath are required.",
                            null,
                        )
                        return@setMethodCallHandler
                    }
                    composeVideoWithBottomOverlay(
                        videoPath = videoPath,
                        overlayPngPath = overlayPngPath,
                        outputPath = outputPath,
                        result = result,
                    )
                } else {
                    result.notImplemented()
                }
            }
    }

    @androidx.annotation.OptIn(UnstableApi::class)
    private fun composeVideoWithBottomOverlay(
        videoPath: String,
        overlayPngPath: String,
        outputPath: String,
        result: MethodChannel.Result,
    ) {
        workerExecutor.execute {
            var rawOverlay: Bitmap? = null
            var scaledOverlay: Bitmap? = null
            var canvasBitmap: Bitmap? = null
            try {
                val inputFile = File(videoPath)
                val overlayFile = File(overlayPngPath)
                if (!inputFile.exists() || inputFile.length() == 0L) {
                    throw IllegalArgumentException("Input video file is missing.")
                }
                if (!overlayFile.exists() || overlayFile.length() == 0L) {
                    throw IllegalArgumentException("Overlay PNG file is missing.")
                }

                val (videoWidth, videoHeight) = readDisplayVideoDimensions(videoPath)
                val decodeOpts = BitmapFactory.Options().apply {
                    inPreferredConfig = Bitmap.Config.ARGB_8888
                }
                rawOverlay = BitmapFactory.decodeFile(overlayPngPath, decodeOpts)
                    ?: throw IllegalStateException("Could not decode overlay PNG.")

                val targetWidth = max(1, videoWidth)
                val scale = targetWidth.toFloat() / max(1, rawOverlay.width).toFloat()
                val scaledHeight = max(1, (rawOverlay.height * scale).roundToInt())

                scaledOverlay = if (
                    rawOverlay.width == targetWidth &&
                    rawOverlay.height == scaledHeight
                ) {
                    rawOverlay
                } else {
                    Bitmap.createScaledBitmap(rawOverlay, targetWidth, scaledHeight, true)
                }

                val fullFrameOverlay = Bitmap.createBitmap(
                    targetWidth,
                    max(1, videoHeight),
                    Bitmap.Config.ARGB_8888,
                )
                canvasBitmap = fullFrameOverlay
                val canvas = Canvas(fullFrameOverlay)
                canvas.drawColor(Color.TRANSPARENT)
                val drawTop = (videoHeight - scaledHeight).toFloat()
                val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
                canvas.drawBitmap(scaledOverlay, 0f, drawTop, paint)

                if (scaledOverlay !== rawOverlay) {
                    scaledOverlay.recycle()
                }
                scaledOverlay = null
                rawOverlay.recycle()
                rawOverlay = null

                val outFile = File(outputPath)
                outFile.parentFile?.mkdirs()
                if (outFile.exists()) {
                    outFile.delete()
                }

                val overlaySettings = StaticOverlaySettings.Builder()
                    .setBackgroundFrameAnchor(0f, 0f)
                    .setOverlayFrameAnchor(0f, 0f)
                    .build()

                val bitmapOverlay = BitmapOverlay.createStaticBitmapOverlay(
                    fullFrameOverlay,
                    overlaySettings,
                )
                val overlayEffect = OverlayEffect(listOf(bitmapOverlay))
                val effects = Effects(emptyList(), listOf<Effect>(overlayEffect))
                val editedItem = EditedMediaItem.Builder(
                    MediaItem.fromUri(Uri.fromFile(inputFile)),
                )
                    .setEffects(effects)
                    .build()

                mainHandler.post {
                    var settled = false
                    val transformer = Transformer.Builder(applicationContext)
                        .addListener(object : Transformer.Listener {
                            override fun onCompleted(
                                composition: Composition,
                                exportResult: ExportResult,
                            ) {
                                fullFrameOverlay.recycle()
                                if (settled) return
                                settled = true
                                result.success(outputPath)
                            }

                            override fun onError(
                                composition: Composition,
                                exportResult: ExportResult,
                                exportException: ExportException,
                            ) {
                                fullFrameOverlay.recycle()
                                if (outFile.exists()) {
                                    outFile.delete()
                                }
                                if (settled) return
                                settled = true
                                result.error(
                                    "TRANSFORM_FAILED",
                                    exportException.message ?: "Failed to composite video.",
                                    null,
                                )
                            }
                        })
                        .build()

                    try {
                        transformer.start(editedItem, outputPath)
                    } catch (startErr: Throwable) {
                        fullFrameOverlay.recycle()
                        if (!settled) {
                            settled = true
                            result.error(
                                "TRANSFORM_START_FAILED",
                                startErr.message ?: "Failed to start video export.",
                                null,
                            )
                        }
                    }
                }
            } catch (err: Throwable) {
                if (scaledOverlay != null && scaledOverlay !== rawOverlay) {
                    scaledOverlay.recycle()
                }
                rawOverlay?.recycle()
                canvasBitmap?.recycle()
                mainHandler.post {
                    result.error(
                        "COMPOSITOR_ERROR",
                        err.message ?: "Video compositing failed.",
                        null,
                    )
                }
            }
        }
    }

    private fun readDisplayVideoDimensions(videoPath: String): Pair<Int, Int> {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(videoPath)
            val rawW = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                ?.toIntOrNull() ?: 1080
            val rawH = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                ?.toIntOrNull() ?: 1440
            val rotation = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                ?.toIntOrNull() ?: 0
            return if (rotation == 90 || rotation == 270) {
                Pair(rawH, rawW)
            } else {
                Pair(rawW, rawH)
            }
        } finally {
            try {
                retriever.release()
            } catch (_: Throwable) {
            }
        }
    }

    override fun onDestroy() {
        workerExecutor.shutdownNow()
        super.onDestroy()
    }
}
