package com.tenneytech.zelda3

import android.app.Activity
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat

val gold = Color(0xFFFFD661)

@Composable
fun GameTheme(content: @Composable () -> Unit) = MaterialTheme(
    darkColorScheme(
        primary = gold, onPrimary = Color(0xFF332000), primaryContainer = Color(0xFF4A3A12), onPrimaryContainer = gold,
        surface = Color(0xFF14201C), surfaceContainer = Color(0xFF1C2B26), surfaceContainerHigh = Color(0xFF24352F),
    ),
    content = content,
)

/** The app's screens are full screen, as the game is. */
fun Activity.hideSystemBars() = WindowCompat.getInsetsController(window, window.decorView).run {
    systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
    hide(WindowInsetsCompat.Type.systemBars())
}
