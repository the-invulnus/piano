package com.nocturne.piano

import android.content.Context
import com.nocturne.piano.model.DEFAULT_VISIBLE_WHITE_KEYS
import com.nocturne.piano.model.KeyLabelMode
import com.nocturne.piano.model.MAX_VISIBLE_WHITE_KEYS
import com.nocturne.piano.model.MIN_VISIBLE_WHITE_KEYS

class NocturnePreferences(context: Context) {
    private val prefs = context.getSharedPreferences("nocturne_piano_prefs", Context.MODE_PRIVATE)

    val hasCustomKeyboardWindow: Boolean
        get() = prefs.contains(KEY_RANGE_START_WHITE) ||
            prefs.contains(KEY_VISIBLE_WHITE_KEYS) ||
            prefs.contains(KEY_RANGE_SLOT)

    var volume: Float
        get() = prefs.getFloat(KEY_VOLUME, 0.72f).coerceIn(0f, 1f)
        set(value) = prefs.edit().putFloat(KEY_VOLUME, value.coerceIn(0f, 1f)).apply()

    var baseVelocity: Float
        get() = prefs.getFloat(KEY_VELOCITY, 0.72f).coerceIn(0.35f, 1f)
        set(value) = prefs.edit().putFloat(KEY_VELOCITY, value.coerceIn(0.35f, 1f)).apply()

    var profileId: Int
        get() = prefs.getInt(KEY_PROFILE, 0)
        set(value) = prefs.edit().putInt(KEY_PROFILE, value).apply()

    var hapticsEnabled: Boolean
        get() = prefs.getBoolean(KEY_HAPTICS, true)
        set(value) = prefs.edit().putBoolean(KEY_HAPTICS, value).apply()

    var dynamicVelocityEnabled: Boolean
        get() = prefs.getBoolean(KEY_DYNAMIC_VELOCITY, true)
        set(value) = prefs.edit().putBoolean(KEY_DYNAMIC_VELOCITY, value).apply()

    var keyLabelModeId: Int
        get() = prefs.getInt(KEY_LABEL_MODE, KeyLabelMode.All.id)
        set(value) = prefs.edit().putInt(KEY_LABEL_MODE, value).apply()

    var keyboardStartWhite: Float
        get() = if (prefs.contains(KEY_RANGE_START_WHITE)) {
            prefs.getFloat(KEY_RANGE_START_WHITE, 16f)
        } else {
            val legacySlot = prefs.getInt(KEY_RANGE_SLOT, 2).coerceIn(0, 4)
            (2 + legacySlot * 7).toFloat()
        }
        set(value) = prefs.edit().putFloat(KEY_RANGE_START_WHITE, value).apply()

    var visibleWhiteKeys: Float
        get() = prefs.getFloat(
            KEY_VISIBLE_WHITE_KEYS,
            DEFAULT_VISIBLE_WHITE_KEYS.toFloat(),
        ).coerceIn(MIN_VISIBLE_WHITE_KEYS.toFloat(), MAX_VISIBLE_WHITE_KEYS.toFloat())
        set(value) = prefs.edit().putFloat(KEY_VISIBLE_WHITE_KEYS, value).apply()

    var metronomeBpm: Int
        get() = prefs.getInt(KEY_METRO_BPM, 104).coerceIn(40, 220)
        set(value) = prefs.edit().putInt(KEY_METRO_BPM, value.coerceIn(40, 220)).apply()

    var metronomeSignatureId: Int
        get() = prefs.getInt(KEY_METRO_SIGNATURE, 2).coerceIn(0, 3)
        set(value) = prefs.edit().putInt(KEY_METRO_SIGNATURE, value.coerceIn(0, 3)).apply()

    var metronomeSubdivision: Boolean
        get() = prefs.getBoolean(KEY_METRO_SUBDIVISION, false)
        set(value) = prefs.edit().putBoolean(KEY_METRO_SUBDIVISION, value).apply()

    var metronomeToneId: Int
        get() = prefs.getInt(KEY_METRO_TONE, 0).coerceIn(0, 1)
        set(value) = prefs.edit().putInt(KEY_METRO_TONE, value.coerceIn(0, 1)).apply()

    var metronomeAccent: Boolean
        get() = prefs.getBoolean(KEY_METRO_ACCENT, true)
        set(value) = prefs.edit().putBoolean(KEY_METRO_ACCENT, value).apply()

    var metronomeVolume: Float
        get() = prefs.getFloat(KEY_METRO_VOLUME, 1.0f).coerceIn(0f, 1.5f)
        set(value) = prefs.edit().putFloat(KEY_METRO_VOLUME, value.coerceIn(0f, 1.5f)).apply()

    fun clearCustomKeyboardWindow() {
        prefs.edit()
            .remove(KEY_RANGE_START_WHITE)
            .remove(KEY_VISIBLE_WHITE_KEYS)
            .remove(KEY_RANGE_SLOT)
            .apply()
    }

    private companion object {
        const val KEY_VOLUME = "volume"
        const val KEY_VELOCITY = "base_velocity"
        const val KEY_PROFILE = "profile"
        const val KEY_HAPTICS = "haptics"
        const val KEY_DYNAMIC_VELOCITY = "dynamic_velocity"
        const val KEY_LABEL_MODE = "key_label_mode"
        const val KEY_RANGE_SLOT = "range_slot"
        const val KEY_RANGE_START_WHITE = "range_start_white"
        const val KEY_VISIBLE_WHITE_KEYS = "visible_white_keys"
        const val KEY_METRO_BPM = "metro_bpm"
        const val KEY_METRO_SIGNATURE = "metro_signature"
        const val KEY_METRO_SUBDIVISION = "metro_subdivision"
        const val KEY_METRO_TONE = "metro_tone"
        const val KEY_METRO_ACCENT = "metro_accent"
        const val KEY_METRO_VOLUME = "metro_volume"
    }
}
