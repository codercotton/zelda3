package com.tenneytech.zelda3

import android.content.Context
import androidx.core.content.edit

/**
 * When the on-screen controls show. Each device has its own choice, so it is in the app's
 * preferences and not in the game's settings file.
 */
enum class TouchControls {
    Automatic, On, Off;

    companion object {
        private const val KEY = "touchControls"
        private fun store(context: Context) = context.getSharedPreferences("device", Context.MODE_PRIVATE)

        fun now(context: Context): TouchControls = store(context).getString(KEY, null)?.let(::valueOf)
            ?: first(context.resources.configuration.smallestScreenWidthDp, context.packageManager.hasSystemFeature("android.hardware.sensor.hinge_angle"))

        /**
         * The choice on a new device. A tablet is large to hold and play on, so its controls wait until
         * the player wants them. A phone that unfolds is as wide, but it is still a phone.
         */
        fun first(width: Int, folds: Boolean) = if (width >= 600 && !folds) Off else Automatic

        fun set(context: Context, choice: TouchControls) = store(context).edit { putString(KEY, choice.name) }
    }
}
