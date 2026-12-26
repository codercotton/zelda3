package com.tenneytech.zelda3

import android.annotation.SuppressLint
import android.content.Context
import android.net.Uri
import android.os.Bundle
import android.view.KeyEvent
import android.view.MotionEvent
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContract
import androidx.activity.result.contract.ActivityResultContracts.OpenDocument
import androidx.activity.result.contract.ActivityResultContracts.OpenDocumentTree
import androidx.activity.result.contract.ActivityResultContracts.OpenMultipleDocuments
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.displayCutoutPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withLink
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import org.libsdl.app.SDLControllerManager

/** The settings over the game. The game's thread waits in `GameActivity.showScreen`. */
class SettingsActivity : ComponentActivity() {
    private lateinit var store: SettingsStore
    private lateinit var before: String

    /** True while a row waits for a controller button: the screen does nothing with a press then. */
    var takesButton = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        hideSystemBars()
        store = SettingsStore(filesDir)
        before = savedInstanceState?.getString("before") ?: store.text
        setContent { GameTheme { SettingsScreen(this, store, ::finish) } }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putString("before", before)
    }

    /** The game starts again with new settings, and to make its data after a second setup. */
    private fun answer() = GameActivity.screen?.complete(store.text != before || !filesDir.resolve("zelda3_assets.dat").exists())

    override fun finish() {
        super.finish()
        answer()
    }

    override fun onDestroy() {
        super.onDestroy()
        // The system closed the screen: the player opened the app again from the home screen.
        if (isFinishing) answer()
    }

    /** SDL2 gets a controller's presses from the activity in front, and that is this one now. */
    @SuppressLint("RestrictedApi") // Lint takes Android's own method for a private one of androidx.
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (SDLControllerManager.isDeviceSDLJoystick(event.deviceId)) {
            when (event.action) {
                KeyEvent.ACTION_DOWN -> SDLControllerManager.onNativePadDown(event.deviceId, event.keyCode)
                KeyEvent.ACTION_UP -> SDLControllerManager.onNativePadUp(event.deviceId, event.keyCode)
            }
            if (takesButton) return true
        }
        return super.dispatchKeyEvent(event)
    }

    override fun dispatchGenericMotionEvent(event: MotionEvent): Boolean {
        val taken = SDLControllerManager.isDeviceSDLJoystick(event.deviceId) && SDLControllerManager.handleJoystickMotionEvent(event)
        return taken && takesButton || super.dispatchGenericMotionEvent(event)
    }

    external fun controllerButton(): String?
    external fun controllerName(): String?
}

private enum class Page(val title: String) {
    Main("Settings"), Buttons("Controller Buttons"),
    Modern("Modern"), General("General"), Graphics("Graphics"), Sound("Sound"), Features("Features"),
}

/** Settings that do nothing in this app, as on the iPad: Settings.swift says why. */
private val unused = setOf(
    "General.DisplayPerfInTitle", "Graphics.Fullscreen", "Graphics.IgnoreAspectRatio", "Graphics.OutputMethod", "Features.CompanionApi",
)

/** The settings of a page, in its groups. */
private fun groups(page: Page): List<Pair<String, List<Setting>>> {
    val shown = allSettings.filter { it.kind != Kind.Other && it.id !in unused }
    val groups = if (page == Page.Modern) modernThemes.map { (name, keys) -> name to keys.mapNotNull { key -> shown.find { it.id == "Features.$key" } } }
    else shown.filter { it.section == page.title && it.group != "Modern" }.groupBy { it.group }.toList()
    return groups.filter { it.second.isNotEmpty() }
}

@Composable
private fun SettingsScreen(activity: SettingsActivity, store: SettingsStore, done: () -> Unit) {
    var page by rememberSaveable { mutableStateOf(Page.Main) }
    BackHandler { if (page == Page.Main) done() else page = Page.Main }
    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.5f))
            .clickable(remember { MutableInteractionSource() }, indication = null, onClick = done),
        Alignment.Center,
    ) {
        // The panel takes its own touches, so that one beside a row does not close the screen.
        Surface(
            Modifier.displayCutoutPadding().padding(12.dp).widthIn(max = 640.dp).heightIn(max = 780.dp).fillMaxSize()
                .clickable(remember { MutableInteractionSource() }, indication = null) {},
            RoundedCornerShape(28.dp),
        ) {
            Column {
                Row(Modifier.fillMaxWidth().padding(8.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                    TextButton({ page = Page.Main }, Modifier.alpha(if (page == Page.Main) 0f else 1f), enabled = page != Page.Main) { Text("Back") }
                    Text(page.title, style = MaterialTheme.typography.titleLarge)
                    TextButton(done) { Text("Done") }
                }
                store.error?.let { Text(it, Modifier.padding(horizontal = 24.dp, vertical = 4.dp), color = MaterialTheme.colorScheme.error) }
                when (page) {
                    Page.Main -> MainPage(store) { page = it }
                    Page.Buttons -> ButtonsPage(activity, store)
                    else -> ListPage(store, groups(page))
                }
            }
        }
    }
}

@Composable
private fun Rows(content: LazyListScope.() -> Unit) = LazyColumn(Modifier.fillMaxSize().padding(horizontal = 16.dp), content = content)

private fun LazyListScope.header(text: String) = item {
    Text(text, Modifier.padding(start = 8.dp, top = 20.dp, bottom = 6.dp), color = gold, style = MaterialTheme.typography.titleSmall)
}

private fun LazyListScope.note(text: String) = item {
    Text(text, Modifier.padding(horizontal = 8.dp, vertical = 6.dp), MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
}

/** One row: a title, a text below it, and what stands at the right. */
@Composable
private fun RowOf(title: String, text: String = "", enabled: Boolean = true, onClick: (() -> Unit)?, right: @Composable () -> Unit = {}) = Row(
    Modifier.fillMaxWidth().alpha(if (enabled) 1f else 0.45f)
        .then(if (onClick != null) Modifier.clickable(enabled, role = Role.Button, onClick = onClick) else Modifier)
        .heightIn(min = 52.dp).padding(horizontal = 8.dp, vertical = 8.dp),
    Arrangement.spacedBy(16.dp), Alignment.CenterVertically,
) {
    Column(Modifier.weight(1f)) {
        Text(title)
        if (text.isNotEmpty()) Text(text, color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
    }
    right()
}

@Composable
private fun SwitchRow(title: String, text: String, on: Boolean, enabled: Boolean = true, set: (Boolean) -> Unit) =
    RowOf(title, text, enabled, { set(!on) }) { Switch(on, null, enabled = enabled) }

@Composable
private fun ChoiceRow(title: String, text: String, choices: List<Pair<String, String>>, now: String, enabled: Boolean = true, set: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    RowOf(title, text, enabled, { open = true }) {
        Box {
            // A value of the file that is not one of the choices shows as it is.
            Text(choices.find { it.first == now }?.second ?: now, color = gold)
            DropdownMenu(open, { open = false }) {
                for ((value, label) in choices) DropdownMenuItem({ Text(label, color = if (value == now) gold else Color.Unspecified) }, { open = false; set(value) })
            }
        }
    }
}

/** A row that opens Android's file picker. */
@Composable
private fun <T> AddRow(title: String, text: String, picker: ActivityResultContract<Array<String>, T>, take: (Context, T & Any) -> Unit) {
    val context = LocalContext.current.applicationContext
    val launcher = rememberLauncherForActivityResult(picker) { if (it != null) take(context, it) }
    RowOf(title, text, onClick = { launcher.launch(arrayOf("*/*")) })
}

/** Markdown's `[text](address)` as links. */
private fun withLinks(markdown: String) = buildAnnotatedString {
    var end = 0
    for (link in Regex("""\[(.*?)]\((.*?)\)""").findAll(markdown)) {
        append(markdown, end, link.range.first)
        withLink(LinkAnnotation.Url(link.groupValues[2], TextLinkStyles(SpanStyle(gold)))) { append(link.groupValues[1]) }
        end = link.range.last + 1
    }
    append(markdown, end, markdown.length)
}

@Composable
private fun MainPage(store: SettingsStore, open: (Page) -> Unit) = Rows {
    header("Style")
    items(presets) { preset ->
        RowOf(preset.title, preset.summary, onClick = { store.apply(preset) }) { if (store.preset === preset) Text("✓", color = gold, fontWeight = FontWeight.Bold) }
    }
    if (store.preset == null) note("Custom: the settings match no style.")
    header("Link's look")
    item { ChoiceRow("Link's Look", "", store.spriteChoices, store["Graphics.LinkGraphics"]) { store["Graphics.LinkGraphics"] = it } }
    item { AddRow("Add a Sprite…", "A .zspr file.", OpenDocument()) { context, file -> PlayerFiles.addSprite(context, store, file) } }
    header("Music")
    item {
        // The count is read again when a copy ends.
        val count = remember(PlayerFiles.status) { store.tracks.size }
        val text = if (count == 0) "Turn this on to download the tracks over Wi\u2011Fi (${WebMusic.SIZE}). You can play meanwhile." else if (count == 1) "1 track is on this device." else "$count tracks are on this device."
        val context = LocalContext.current
        SwitchRow("Orchestral Music", PlayerFiles.status ?: text, store.musicOn) { store.musicOn = it; PlayerFiles.checkMusic(context, store) }
    }
    item {
        AddRow("Add Tracks…", "The zip of another MSU-1 music pack, or its .pcm or .opuz files. You can choose all of them at once.", OpenMultipleDocuments()) { context, files ->
            PlayerFiles.addTracks(context, store, files)
        }
    }
    item {
        val credit = remember { withLinks("Recorded tracks in place of the game's own music. $musicCredit The tracks download from [MediaFire](${WebMusic.PAGE}).") }
        Text(credit, Modifier.padding(horizontal = 8.dp, vertical = 6.dp), MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
    }
    header("Controls")
    item { RowOf("Controller Buttons", onClick = { open(Page.Buttons) }) { Text("›") } }
    item {
        val context = LocalContext.current
        var now by remember { mutableStateOf(TouchControls.now(context)) }
        ChoiceRow("On-Screen Controls", "Automatic shows them while no controller is connected.",
            TouchControls.entries.map { it.name to it.name }, now.name) { TouchControls.set(context, TouchControls.valueOf(it)); now = TouchControls.valueOf(it) }
    }
    header("Your files")
    item {
        val context = LocalContext.current
        var on by remember { mutableStateOf(FolderSync.folder(context) != null) }
        // Android makes this screen again when the picker turned the display.
        var picked by rememberSaveable { mutableStateOf<Uri?>(null) }
        var asks by remember { mutableStateOf(false) }
        fun choose(folder: Uri?, folderWins: Boolean? = null) {
            FolderSync.choose(context, folder, folderWins)
            on = folder != null
            asks = false
            picked = null
        }
        val picker = rememberLauncherForActivityResult(OpenDocumentTree()) { picked = it }
        LaunchedEffect(picked) {
            val folder = picked ?: return@LaunchedEffect
            if (withContext(Dispatchers.IO) { FolderSync.hasSaves(context, folder) }) asks = true else choose(folder)
        }
        if (asks) AlertDialog(
            onDismissRequest = { asks = false; picked = null },
            title = { Text("This folder has saves") },
            text = { Text("Which saves do you want to keep? They replace the others on each device.") },
            confirmButton = { TextButton({ choose(picked, true) }) { Text("The Folder's Saves") } },
            dismissButton = { TextButton({ choose(picked, false) }) { Text("This Device's Saves") } },
        )
        RowOf("Sync Folder…", if (on) FolderSync.status else "A folder that an app such as Syncthing keeps the same on your devices. " +
            "Your saves and sprites go there, and your tracks while Orchestral Music is on.", onClick = { picker.launch(null) })
        if (on) RowOf("Stop Syncing", "The files stay where they are.", onClick = { choose(null) })
    }
    item { AddRow("Choose Another ROM…", PlayerFiles.setup, OpenDocument(), PlayerFiles::setUp) }
    header("Every setting")
    items(Page.entries.drop(2)) { page -> RowOf(page.title, onClick = { open(page) }) { Text("›") } }
}

@Composable
private fun ListPage(store: SettingsStore, groups: List<Pair<String, List<Setting>>>) = Rows {
    for ((name, settings) in groups) {
        header(name)
        items(settings, { it.id }) { SettingRow(store, it) }
    }
    item {
        val all = groups.flatMap { it.second }
        TextButton({ store.reset(all) }, Modifier.padding(vertical = 12.dp), enabled = all.any(store::isModified)) { Text("Reset This Page to Defaults") }
    }
}

@Composable
private fun SettingRow(store: SettingsStore, setting: Setting) {
    val missing = store.missingNeeds(setting)
    val value = store[setting.id]
    val enabled = missing.isEmpty()
    fun set(new: String) { store[setting.id] = new }
    Column {
        when (val kind = setting.kind) {
            is Kind.Toggle -> SwitchRow(setting.label, setting.help, setting.isOn(value), enabled) { set(if (it) "1" else "0") }
            is Kind.Choice -> ChoiceRow(setting.label, setting.help, kind.choices, value, enabled, ::set)
            // The picture takes the shape of this device's screen, so the choice is wide or not.
            Kind.AspectRatio -> SwitchRow("Wide picture", "The picture fills the screen and shows more of the world. Off: 4:3, as on the SNES.",
                setting.isOn(value)) { set(Aspect(value).wide(it)) }
            Kind.Percent -> {
                val percent = value.filter { it.isDigit() }.toIntOrNull() ?: 100
                RowOf(setting.label, setting.help, onClick = null) {
                    TextButton({ set("${(percent - 5).coerceAtLeast(0)}%") }) { Text("−") }
                    Text("$percent%", color = gold)
                    TextButton({ set("${(percent + 5).coerceAtMost(100)}%") }) { Text("+") }
                }
            }
            Kind.Other -> {}
        }
        for (need in missing) Text("ⓘ $need", Modifier.padding(start = 8.dp, bottom = 8.dp), gold, style = MaterialTheme.typography.bodySmall)
    }
}

/** What each button of the game does, in the order of `snesButtons`. */
private val buttonUses = listOf("", "", "", "", "Save menu", "Item menu", "Lift, talk, dash", "Sword", "Map", "Use the item", "", "")

/** The controller button for each button of the game. The player chooses a row and presses the button. */
@Composable
private fun ButtonsPage(activity: SettingsActivity, store: SettingsStore) {
    var waiting by remember { mutableStateOf<Int?>(null) }
    var pad by remember { mutableStateOf<String?>(null) }
    val nintendo = pad?.startsWith("N:") == true
    LaunchedEffect(Unit) { while (true) { pad = activity.controllerName(); delay(500) } }
    BackHandler(waiting != null) { waiting = null }
    LaunchedEffect(waiting) {
        val index = waiting ?: return@LaunchedEffect
        activity.takesButton = true
        try {
            // The A that chose the row is not the answer: every button must be up first.
            while (!activity.controllerButton().isNullOrEmpty()) delay(33)
            var button: String?
            do { delay(33); button = activity.controllerButton() } while (button.isNullOrEmpty())
            store.buttons = assignButton(button, index, store.buttons)
            while (!activity.controllerButton().isNullOrEmpty()) delay(33)
        } finally {
            activity.takesButton = false
        }
        waiting = null
    }
    Rows {
        item { RowOf("Controller", onClick = null) { Text(pad?.drop(2) ?: "Not connected", color = MaterialTheme.colorScheme.onSurfaceVariant) } }
        header("The game's button, and the controller button for it")
        itemsIndexed(snesButtons) { index, name ->
            RowOf(name, buttonUses[index], onClick = { waiting = if (waiting == index) null else index }) {
                val button = store.buttons[index].let { if (nintendo) nintendoLetter(it) else it }
                Text(if (waiting == index) "Press a button…" else padButtons.find { it.first == button }?.second ?: button.ifEmpty { "None" }, color = gold)
            }
        }
        note("Touch a row, then press the button on the controller. A button that another row has changes places with it. The left stick always moves Link.")
        if (pad != null) item { TextButton({ Rumble.play(activity, 1f, 1f, 500) }, enabled = Rumble.available()) { Text("Test Vibration") } }
        else if (Rumble.phoneVibrates(activity)) {
            note("This phone vibrates while no controller is connected.")
            item { TextButton({ Rumble.play(activity, 1f, 1f, 500) }) { Text("Vibrate This Phone") } }
        }
        item {
            val setting = setting("GamepadMap.Controls")
            TextButton({ store.reset(listOf(setting)) }, enabled = store.isModified(setting)) { Text("Reset to Defaults") }
        }
    }
}
