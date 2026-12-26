package com.tenneytech.zelda3

import android.content.Context
import android.media.AudioAttributes
import android.os.Build
import android.os.CombinedVibration
import android.os.VibrationEffect
import android.os.Vibrator
import kotlin.math.max
import kotlin.math.roundToInt

/** Vibration of the controllers, or of the phone itself while none is connected. SDL2 has none on Android (`ANDROID_JoystickRumble`). */
object Rumble {
    private val game = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME).build()

    /** One pulse: a strength from 0 to 1 for the heavy motor and for the light one. A phone has only one. */
    fun play(context: Context, low: Float, high: Float, milliseconds: Int) {
        fun pulse(strength: Float) = VibrationEffect.createOneShot(milliseconds.toLong(), (strength * 255).roundToInt().coerceIn(1, 255))
        val pads = gamepads()
        // Without the word GAME this is touch feedback, which many players turn off.
        @Suppress("DEPRECATION")
        if (pads.isEmpty() && max(low, high) > 0) phone(context).vibrate(pulse(max(low, high)), game)
        for (device in pads) {
            if (Build.VERSION.SDK_INT >= 31 && device.vibratorManager.vibratorIds.size >= 2) {
                val motors = device.vibratorManager.vibratorIds
                val both = CombinedVibration.startParallel()
                if (low > 0) both.addVibrator(motors[0], pulse(low))
                if (high > 0) both.addVibrator(motors[1], pulse(high))
                if (low > 0 || high > 0) device.vibratorManager.vibrate(both.combine())
            } else if (max(low, high) > 0) {
                @Suppress("DEPRECATION") device.vibrator.vibrate(pulse(max(low, high)))
            }
        }
    }

    private fun phone(context: Context) = context.getSystemService(Vibrator::class.java)

    /** True on a phone with no controller. Most tablets have no motor. */
    fun phoneVibrates(context: Context) = gamepads().isEmpty() && phone(context).hasVibrator()

    /** True when a connected controller has a motor. */
    @Suppress("DEPRECATION")
    fun available() = gamepads().any { it.vibrator.hasVibrator() || (Build.VERSION.SDK_INT >= 31 && it.vibratorManager.vibratorIds.isNotEmpty()) }
}
