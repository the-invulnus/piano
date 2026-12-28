package com.nocturne.piano.audio

import android.content.res.AssetManager
import android.util.Log
import org.json.JSONObject

/**
 * Thin JNI wrapper around the native Oboe piano engine.
 *
 * Control calls are lock-free on the audio thread: they enqueue commands that are
 * applied at the start of the next audio callback. Lifecycle methods run on the main
 * thread only.
 */
class NativePianoEngine(private val assetManager: AssetManager) : AutoCloseable {
    @Volatile
    private var handle: Long = 0L

    val isReady: Boolean
        get() = handle != 0L && nativeLibraryLoaded

    @Synchronized
    fun initialize(): Result<String> {
        if (!nativeLibraryLoaded) {
            return Result.failure(IllegalStateException("原生音频库加载失败"))
        }
        if (handle == 0L) {
            return try {
                handle = nativeCreate(assetManager)
                if (handle == 0L) {
                    Result.failure(IllegalStateException("原生音频引擎创建失败"))
                } else {
                    val report = diagnostics()
                    val loaded = runCatching { JSONObject(report).optBoolean("loaded", false) }
                        .getOrDefault(false)
                    if (loaded) {
                        Result.success(report)
                    } else {
                        val message = runCatching {
                            JSONObject(report).optString("error").ifBlank { "钢琴音源加载失败" }
                        }.getOrDefault("钢琴音源加载失败")
                        close()
                        Result.failure(IllegalStateException(message))
                    }
                }
            } catch (error: Throwable) {
                Log.e(TAG, "nativeCreate failed", error)
                Result.failure(error)
            }
        }
        return Result.success(diagnostics())
    }

    @Synchronized
    fun start(): String? {
        val current = handle
        if (current == 0L) return "音频引擎未初始化"
        return try {
            nativeStart(current)
        } catch (error: Throwable) {
            Log.e(TAG, "nativeStart failed", error)
            error.message ?: "无法启动音频输出"
        }
    }

    @Synchronized
    fun stop() {
        val current = handle
        if (current != 0L) nativeStop(current)
    }

    @Synchronized
    fun noteOn(midi: Int, velocity: Float) {
        val current = handle
        if (current != 0L) nativeNoteOn(current, midi, velocity)
    }

    @Synchronized
    fun noteOff(midi: Int) {
        val current = handle
        if (current != 0L) nativeNoteOff(current, midi)
    }

    @Synchronized
    fun setSustain(down: Boolean) {
        val current = handle
        if (current != 0L) nativeSetSustain(current, down)
    }

    @Synchronized
    fun setSostenuto(down: Boolean) {
        val current = handle
        if (current != 0L) nativeSetSostenuto(current, down)
    }

    @Synchronized
    fun setSoft(down: Boolean) {
        val current = handle
        if (current != 0L) nativeSetSoft(current, down)
    }

    @Synchronized
    fun panic() {
        val current = handle
        if (current != 0L) nativePanic(current)
    }

    @Synchronized
    fun setProfile(profileId: Int) {
        val current = handle
        if (current != 0L) nativeSetProfile(current, profileId)
    }

    @Synchronized
    fun setVolume(volume: Float) {
        val current = handle
        if (current != 0L) nativeSetVolume(current, volume)
    }

    @Synchronized
    fun setMetronome(
        running: Boolean,
        bpm: Int,
        signatureId: Int,
        subdivision: Boolean,
        toneId: Int,
        accent: Boolean,
        volume: Float = 1.0f,
    ) {
        val current = handle
        if (current != 0L) {
            nativeSetMetronome(
                current,
                running,
                bpm.toFloat(),
                signatureId,
                subdivision,
                toneId,
                accent,
                volume.coerceIn(0f, 1.5f),
            )
        }
    }

    /** Writes [running, pulseIndex, pulseFraction, swingIndex, swingFraction] into [out]. */
    @Synchronized
    fun readMetronomeState(out: FloatArray) {
        val current = handle
        if (current != 0L && out.size >= 5) nativeGetMetronomeState(current, out)
    }

    @Synchronized
    fun diagnostics(): String {
        val current = handle
        return if (current != 0L) nativeGetDiagnostics(current) else "{}"
    }

    @Synchronized
    override fun close() {
        val current = handle
        handle = 0L
        if (current != 0L) {
            try {
                nativeDestroy(current)
            } catch (error: Throwable) {
                Log.w(TAG, "nativeDestroy failed", error)
            }
        }
    }

    private external fun nativeCreate(assetManager: AssetManager): Long
    private external fun nativeStart(handle: Long): String?
    private external fun nativeStop(handle: Long)
    private external fun nativeDestroy(handle: Long)
    private external fun nativeNoteOn(handle: Long, midi: Int, velocity: Float)
    private external fun nativeNoteOff(handle: Long, midi: Int)
    private external fun nativeSetSustain(handle: Long, down: Boolean)
    private external fun nativeSetSostenuto(handle: Long, down: Boolean)
    private external fun nativeSetSoft(handle: Long, down: Boolean)
    private external fun nativePanic(handle: Long)
    private external fun nativeSetProfile(handle: Long, profile: Int)
    private external fun nativeSetVolume(handle: Long, volume: Float)
    private external fun nativeSetMetronome(
        handle: Long,
        running: Boolean,
        bpm: Float,
        signature: Int,
        subdivision: Boolean,
        tone: Int,
        accent: Boolean,
        volume: Float,
    )
    private external fun nativeGetMetronomeState(handle: Long, out: FloatArray)
    private external fun nativeGetDiagnostics(handle: Long): String

    companion object {
        private const val TAG = "NativePianoEngine"

        private val nativeLibraryLoaded: Boolean = try {
            System.loadLibrary("nocturne_piano")
            true
        } catch (error: Throwable) {
            Log.e(TAG, "Unable to load nocturne_piano", error)
            false
        }
    }
}
