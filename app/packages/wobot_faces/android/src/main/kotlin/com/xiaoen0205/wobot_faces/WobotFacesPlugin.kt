package com.xiaoen0205.wobot_faces

import android.Manifest
import android.annotation.SuppressLint
import android.content.ComponentCallbacks
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Matrix
import android.hardware.camera2.CameraCharacteristics
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Size
import android.view.Surface
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.facelandmarker.FaceLandmarker
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.embedding.engine.plugins.lifecycle.FlutterLifecycleAdapter
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.PluginRegistry
import java.util.concurrent.Executors
import kotlin.math.atan
import kotlin.math.max
import kotlin.math.tan

/** CameraX/MediaPipe pipeline adapted from the previous GRChat face tracker.
 * Only mirrored, upright geometry reaches Dart. No images or audio are exported.
 * Synchronous video inference on one worker keeps input lifetime and teardown
 * ordered while CameraX drops old frames. It never runs on the UI thread.
 */
class WobotFacesPlugin : FlutterPlugin, ActivityAware, EventChannel.StreamHandler,
    PluginRegistry.RequestPermissionsResultListener, DefaultLifecycleObserver, ComponentCallbacks {
    private lateinit var context: Context
    private lateinit var channel: EventChannel
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var binding: ActivityPluginBinding? = null
    private var owner: LifecycleOwner? = null
    private var sink: EventChannel.EventSink? = null
    private var provider: ProcessCameraProvider? = null
    private var analysis: ImageAnalysis? = null
    private var starting = false
    private var permissionPending = false
    @Volatile private var generation = 0
    // Worker-owned state; closing and reopening are serialized with inference.
    private var detector: FaceLandmarker? = null
    private var lastFrame = 0L
    private var lastTimestamp = 0L
    @Volatile private var landscapeHfov = 60.0
    @Volatile private var landscapeVfov = 45.0

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = EventChannel(binding.binaryMessenger, "wobot/faces")
        channel.setStreamHandler(this)
        context.registerComponentCallbacks(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        sink = null
        detachActivity()
        channel.setStreamHandler(null)
        context.unregisterComponentCallbacks(this)
        worker.shutdown()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        binding.addRequestPermissionsResultListener(this)
        val activityLifecycle = FlutterLifecycleAdapter.getActivityLifecycle(binding)
        owner = object : LifecycleOwner { override val lifecycle: Lifecycle = activityLifecycle }
        activityLifecycle.addObserver(this)
        if (sink != null) startIfPermitted()
    }

    private fun detachActivity() {
        stopCamera()
        owner?.lifecycle?.removeObserver(this)
        binding?.removeRequestPermissionsResultListener(this)
        binding = null
        owner = null
        permissionPending = false
    }

    override fun onDetachedFromActivityForConfigChanges() = detachActivity()
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)
    override fun onDetachedFromActivity() {
        detachActivity()
        fail("no_camera", "The camera is unavailable while Wobot is closed.")
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        stopCamera()
        sink = events
        startIfPermitted()
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        stopCamera()
    }

    private fun startIfPermitted() {
        if (sink == null || starting || analysis != null) return
        val activity = binding?.activity ?: return
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) !=
            PackageManager.PERMISSION_GRANTED) {
            if (!permissionPending) {
                permissionPending = true
                ActivityCompat.requestPermissions(activity, arrayOf(Manifest.permission.CAMERA), CAMERA_REQUEST)
            }
            return
        }
        val lifecycleOwner = owner ?: return
        if (!lifecycleOwner.lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) return
        starting = true
        val current = ++generation
        val future = ProcessCameraProvider.getInstance(context)
        future.addListener({
            if (current != generation || sink == null) return@addListener
            try {
                val cameraProvider = future.get()
                if (!cameraProvider.hasCamera(CameraSelector.DEFAULT_FRONT_CAMERA)) {
                    fail("no_camera", "This phone has no available front camera.")
                    return@addListener
                }
                provider = cameraProvider
                worker.execute {
                    if (current != generation) return@execute
                    try {
                        detector = FaceLandmarker.createFromOptions(context,
                            FaceLandmarker.FaceLandmarkerOptions.builder()
                                .setBaseOptions(BaseOptions.builder()
                                    .setDelegate(Delegate.CPU)
                                    .setModelAssetPath("wobot_face_landmarker.task").build())
                                .setRunningMode(RunningMode.VIDEO)
                                .setNumFaces(1)
                                .setMinFaceDetectionConfidence(0.5f)
                                .setMinFacePresenceConfidence(0.5f)
                                .setMinTrackingConfidence(0.5f)
                                .setOutputFaceBlendshapes(false)
                                .setOutputFacialTransformationMatrixes(false)
                                .build())
                        lastFrame = 0
                        lastTimestamp = 0
                    } catch (error: Exception) {
                        main.post { if (current == generation) fail("camera_failed", "Face tracking could not start. Try again.") }
                    }
                }
                val useCase = ImageAnalysis.Builder()
                    .setTargetResolution(Size(640, 480))
                    .setTargetRotation(rotation())
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
                    .build()
                analysis = useCase
                useCase.setAnalyzer(worker) { image -> analyze(image, current) }
                val camera = cameraProvider.bindToLifecycle(lifecycleOwner, CameraSelector.DEFAULT_FRONT_CAMERA, useCase)
                readFieldOfView(camera.cameraInfo)
                starting = false
            } catch (error: Exception) {
                fail("no_camera", "The front camera could not be opened. Close other camera apps and try again.")
            }
        }, ContextCompat.getMainExecutor(context))
    }

    @SuppressLint("UnsafeOptInUsageError")
    private fun readFieldOfView(info: androidx.camera.core.CameraInfo) {
        val camera = Camera2CameraInfo.from(info)
        val sensor = camera.getCameraCharacteristic(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
        val focal = camera.getCameraCharacteristic(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)?.firstOrNull()
        if (sensor != null && focal != null && focal > 0) {
            landscapeHfov = Math.toDegrees(2 * atan(sensor.width / (2.0 * focal)))
            landscapeVfov = Math.toDegrees(2 * atan(sensor.height / (2.0 * focal)))
        }
    }

    private fun analyze(image: ImageProxy, current: Int) {
        val now = SystemClock.uptimeMillis()
        if (current != generation || detector == null || now - lastFrame < 83) {
            image.close()
            return
        }
        lastFrame = now
        var bitmap: Bitmap? = null
        var upright: Bitmap? = null
        var imageClosed = false
        try {
            val rotation = image.imageInfo.rotationDegrees
            val age = ((SystemClock.elapsedRealtimeNanos() - image.imageInfo.timestamp) / 1_000_000)
                .let { if (it in 0..1000) it else 0 }
            val timestamp = max(now - age, lastTimestamp + 1)
            lastTimestamp = timestamp
            bitmap = image.toBitmap()
            val matrix = Matrix().apply {
                postRotate(rotation.toFloat())
                postScale(-1f, 1f)
            }
            val crop = image.cropRect
            upright = Bitmap.createBitmap(bitmap, crop.left, crop.top, crop.width(), crop.height(), matrix, true)
            val fields = fieldOfView(image.width, image.height, crop.width(), crop.height(), rotation)
            image.close()
            imageClosed = true
            val input = BitmapImageBuilder(upright).build()
            val started = SystemClock.uptimeMillis()
            val result = try { detector!!.detectForVideo(input, timestamp) } finally { input.close() }
            val faces = result.faceLandmarks().map { landmarks ->
                val left = landmarks.minOf { it.x().toDouble() }.coerceIn(0.0, 1.0)
                val top = landmarks.minOf { it.y().toDouble() }.coerceIn(0.0, 1.0)
                val right = landmarks.maxOf { it.x().toDouble() }.coerceIn(left, 1.0)
                val bottom = landmarks.maxOf { it.y().toDouble() }.coerceIn(top, 1.0)
                listOf(left, top, right - left, bottom - top)
            }
            val event = mapOf(
                "faces" to faces,
                "age_ms" to max(0L, SystemClock.uptimeMillis() - timestamp),
                "detect_ms" to max(0L, SystemClock.uptimeMillis() - started),
                "hfov" to fields.first,
                "vfov" to fields.second
            )
            main.post { if (current == generation) sink?.success(event) }
        } catch (error: Exception) {
            main.post { if (current == generation) fail("camera_failed", "Face tracking stopped. Close other camera apps and try again.") }
        } finally {
            if (!imageClosed) image.close()
            upright?.let { if (!it.isRecycled) it.recycle() }
            if (bitmap !== upright) bitmap?.let { if (!it.isRecycled) it.recycle() }
        }
    }

    private fun fieldOfView(width: Int, height: Int, cropWidth: Int, cropHeight: Int, rotation: Int): Pair<Double, Double> {
        // Account for sensor-to-stream aspect cropping, then ImageProxy cropping.
        var horizontal = tan(Math.toRadians(landscapeHfov) / 2)
        var vertical = tan(Math.toRadians(landscapeVfov) / 2)
        val ratio = width.toDouble() / height
        if (horizontal / vertical > ratio) horizontal = vertical * ratio
        else vertical = horizontal / ratio
        horizontal *= cropWidth.toDouble() / width
        vertical *= cropHeight.toDouble() / height
        val h = Math.toDegrees(2 * atan(horizontal))
        val v = Math.toDegrees(2 * atan(vertical))
        return if (rotation % 180 == 0) h to v else v to h
    }

    @Suppress("DEPRECATION")
    private fun rotation(): Int = binding?.activity?.let {
        if (Build.VERSION.SDK_INT >= 30) it.display?.rotation else it.windowManager.defaultDisplay.rotation
    } ?: Surface.ROTATION_0

    private fun stopCamera() {
        generation++
        starting = false
        analysis?.let { it.clearAnalyzer(); provider?.unbind(it) }
        analysis = null
        if (!worker.isShutdown) worker.execute { detector?.close(); detector = null }
    }

    private fun fail(code: String, message: String) {
        val events = sink
        sink = null
        stopCamera()
        events?.error(code, message, null)
        events?.endOfStream()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray): Boolean {
        if (requestCode != CAMERA_REQUEST) return false
        permissionPending = false
        if (sink != null) {
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) startIfPermitted()
            else fail("camera_denied", "Wobot may not use the camera. Allow Camera in Android Settings, then try again.")
        }
        return true
    }

    override fun onStart(owner: LifecycleOwner) { if (sink != null) startIfPermitted() }
    override fun onStop(owner: LifecycleOwner) = stopCamera()
    override fun onConfigurationChanged(configuration: Configuration) { analysis?.targetRotation = rotation() }
    override fun onLowMemory() {}

    private companion object { const val CAMERA_REQUEST = 52734 }
}
