package com.example.kiosk.kiosk.device

import android.app.ActivityManager
import android.content.Context
import android.content.pm.PackageManager
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.GLES20
import android.os.Build
import android.os.Process
import android.util.Log

/**
 * Facts about the device and its graphics: model, Android version, the GPU,
 * the rendering engines the device supports and the one Flutter selected.
 *
 * Read-only. Flutter selects the engine itself at startup — Vulkan when the
 * device's driver passes its checks, OpenGL ES otherwise — so this only
 * reports the outcome; nothing here changes it.
 *
 * [gpuRenderer] and [activeBackend] block (EGL probe, logcat): call them off
 * the main thread.
 */
object DeviceInfo {

    private const val TAG = "DeviceInfo"
    private const val PREFS = "device_info"
    private const val KEY_GPU = "gpu_renderer"
    private const val KEY_GPU_FINGERPRINT = "gpu_renderer_fingerprint"

    private val activeBackendLine =
        Regex("""Using the Impeller rendering backend \(([^)]+)\)""")

    @Volatile
    private var activeBackend: String? = null

    /** Everything the panel shows, as a channel-friendly map. */
    fun collect(context: Context): Map<String, Any?> = mapOf(
        "manufacturer" to Build.MANUFACTURER,
        "model" to Build.MODEL,
        "androidRelease" to Build.VERSION.RELEASE,
        "sdkInt" to Build.VERSION.SDK_INT,
        "gpu" to gpuRenderer(context),
        "activeBackend" to activeBackend(),
        "vulkanVersion" to vulkanVersion(context),
        "glesVersion" to glesVersion(context),
    )

    /**
     * GPU name (GL_RENDERER), e.g. "PowerVR B-Series BXM-4-64". Cached per OS
     * build: probing needs a throwaway EGL context, and the GPU only changes
     * with a system update.
     */
    fun gpuRenderer(context: Context): String? {
        val prefs = context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (prefs.getString(KEY_GPU_FINGERPRINT, null) == Build.FINGERPRINT) {
            prefs.getString(KEY_GPU, null)?.let { return it }
        }
        val renderer = probeGpuRenderer() ?: return null
        prefs.edit()
            .putString(KEY_GPU, renderer)
            .putString(KEY_GPU_FINGERPRINT, Build.FINGERPRINT)
            .apply()
        return renderer
    }

    /**
     * The engine Flutter selected, from its startup log line ("Using the
     * Impeller rendering backend (OpenGLES)."), e.g. "Vulkan" or "OpenGLES".
     * When it tries Vulkan and falls back, both lines are logged — the last
     * one is the engine in use. Null when the line is not in the log buffer.
     */
    fun activeBackend(): String? {
        activeBackend?.let { return it }
        val found = try {
            val process = ProcessBuilder(
                "logcat", "-d", "-v", "raw", "--pid=${Process.myPid()}", "-s", "flutter:I",
            ).redirectErrorStream(true).start()
            val match = process.inputStream.bufferedReader().useLines { lines ->
                lines.mapNotNull { activeBackendLine.find(it)?.groupValues?.get(1) }.lastOrNull()
            }
            process.waitFor()
            match
        } catch (e: Exception) {
            Log.w(TAG, "Could not read the active rendering backend", e)
            null
        }
        if (found != null) activeBackend = found
        return found
    }

    /**
     * The Vulkan version the hardware driver supports, e.g. "1.3.0"; null when
     * the device has no Vulkan driver.
     */
    fun vulkanVersion(context: Context): String? {
        val feature = context.packageManager.systemAvailableFeatures.firstOrNull {
            it.name == PackageManager.FEATURE_VULKAN_HARDWARE_VERSION
        } ?: return null
        val v = feature.version
        // VK_MAKE_API_VERSION: major in bits 22+, minor in 12–21, patch in 0–11.
        return "${v ushr 22}.${(v ushr 12) and 0x3FF}.${v and 0xFFF}"
    }

    /** The OpenGL ES version the device supports, e.g. "3.2". */
    fun glesVersion(context: Context): String? {
        val activityManager = context.getSystemService(ActivityManager::class.java) ?: return null
        val packed = activityManager.deviceConfigurationInfo.reqGlEsVersion
        if (packed == 0) return null
        return "${packed ushr 16}.${packed and 0xFFFF}"
    }

    /** GL_RENDERER from a 1×1 off-screen OpenGL ES context; null on any failure. */
    private fun probeGpuRenderer(): String? {
        val display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        if (display == EGL14.EGL_NO_DISPLAY) return null
        val version = IntArray(2)
        // The display is not terminated afterwards: it is process-wide and the
        // engine may use it for OpenGL ES rendering.
        if (!EGL14.eglInitialize(display, version, 0, version, 1)) return null

        val configs = arrayOfNulls<EGLConfig>(1)
        val count = IntArray(1)
        val configAttribs = intArrayOf(
            EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
            EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT,
            EGL14.EGL_NONE,
        )
        if (!EGL14.eglChooseConfig(display, configAttribs, 0, configs, 0, 1, count, 0) || count[0] == 0) {
            return null
        }
        val config = configs[0] ?: return null

        val glContext = EGL14.eglCreateContext(
            display, config, EGL14.EGL_NO_CONTEXT,
            intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE), 0,
        )
        if (glContext == EGL14.EGL_NO_CONTEXT) return null
        val surface = EGL14.eglCreatePbufferSurface(
            display, config, intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE), 0,
        )
        return try {
            if (surface == EGL14.EGL_NO_SURFACE || !EGL14.eglMakeCurrent(display, surface, surface, glContext)) {
                null
            } else {
                GLES20.glGetString(GLES20.GL_RENDERER)
            }
        } catch (e: Exception) {
            Log.w(TAG, "GPU probe failed", e)
            null
        } finally {
            EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
            if (surface != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display, surface)
            EGL14.eglDestroyContext(display, glContext)
        }
    }
}
