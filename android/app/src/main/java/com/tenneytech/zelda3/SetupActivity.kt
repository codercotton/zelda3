package com.tenneytech.zelda3

import android.net.Uri
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts.OpenDocument
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch

/** Asks for the ROM when the game's folder has no game data. The game makes the data from it. */
class SetupActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        hideSystemBars()
        setContent { GameTheme { SetupScreen(::useRom, ::finish) } }
    }

    override fun finish() {
        super.finish()
        val ready = filesDir.resolve("zelda3.sfc").exists()
        if (ready) Toast.makeText(this, "Making the game data…", Toast.LENGTH_LONG).show()
        GameActivity.screen?.complete(ready)
    }
}

@Composable
private fun SetupScreen(use: suspend (Uri) -> String?, done: () -> Unit) {
    var problem by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val picker = rememberLauncherForActivityResult(OpenDocument()) { file ->
        if (file != null) scope.launch {
            problem = use(file)
            if (problem == null) done()
        }
    }
    Column(
        Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color(0xFF0D3326), Color(0xFF030F0D)))).padding(40.dp),
        Arrangement.spacedBy(18.dp, Alignment.CenterVertically), Alignment.CenterHorizontally,
    ) {
        Text("THE LEGEND OF ZELDA", color = gold, letterSpacing = 8.sp, fontWeight = FontWeight.SemiBold)
        Text("A Link to the Past", color = Color.White, fontSize = 48.sp, fontFamily = FontFamily.Serif, fontWeight = FontWeight.Bold)
        Text(
            problem ?: "The game needs your own copy of the ROM:\nThe Legend of Zelda: A Link to the Past (USA)",
            color = if (problem == null) Color.White.copy(alpha = 0.75f) else Color(0xFFFF8C80), textAlign = TextAlign.Center,
        )
        Button({ picker.launch(arrayOf("*/*")) }) { Text("Choose ROM…", fontSize = 18.sp, fontWeight = FontWeight.SemiBold) }
    }
}
