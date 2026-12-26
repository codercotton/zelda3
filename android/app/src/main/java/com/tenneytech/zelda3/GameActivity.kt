package com.tenneytech.zelda3

import android.content.Intent
import android.content.res.Configuration
import android.hardware.input.InputManager
import android.os.Bundle
import android.os.Process
import android.view.Gravity
import android.view.InputDevice
import android.view.KeyEvent
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageButton
import androidx.annotation.Keep
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import org.libsdl.app.SDLActivity
import org.libsdl.app.SDLControllerManager
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

/** The game. SDL2 runs it on a thread of its own, from `SDL_main` in host.c. */
class GameActivity : SDLActivity(), InputManager.InputDeviceListener {
    private lateinit var controls: ControlsView
    private lateinit var gear: ImageButton
    private val hideGear = Runnable { gear.visibility = View.GONE }

    override fun onCreate(savedInstanceState: Bundle?) {
        // The game and the settings read the template from the game's folder.
        assets.open("zelda3.ini").use { template -> filesDir.resolve("zelda3.ini").outputStream().use(template::copyTo) }
        super.onCreate(savedInstanceState)
        hideSystemBars()
        if (mBrokenLibraries) return

        val over = FrameLayout(this)
        mLayout.addView(over, FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT)
        controls = ControlsView(this, onButtons = ::nativeButtons, onMiss = ::showGear)
        over.addView(controls)
        gear = ImageButton(this).apply {
            setImageResource(R.drawable.gear)
            setBackgroundResource(R.drawable.gear_ground)
            contentDescription = getString(R.string.settings)
            setOnClickListener { nativeWantSettings() }
        }
        val dp = resources.displayMetrics.density
        val place = FrameLayout.LayoutParams((52 * dp).toInt(), (52 * dp).toInt(), Gravity.TOP or Gravity.END)
        over.addView(gear, place)

        // The camera is at one side or at both, and it changes with a fold and a turn.
        var used: Any? = null
        fun useInsets(insets: WindowInsetsCompat) {
            val camera = insets.getInsets(WindowInsetsCompat.Type.displayCutout())
            // The new place of the gear makes a new layout, which comes here again.
            val new = camera to over.width
            if (new == used || over.width == 0) return
            used = new
            controls.setCamera(camera.left, camera.right)
            place.setMargins(0, (20 * dp).toInt(), camera.right + (20 * dp).toInt(), 0)
            gear.layoutParams = place
            nativeInsets(camera.left.toFloat() / over.width, camera.right.toFloat() / over.width)
        }
        ViewCompat.setOnApplyWindowInsetsListener(over) { _, insets -> insets.also(::useInsets) }
        over.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            ViewCompat.getRootWindowInsets(over)?.let { over.post { useInsets(it) } }
        }
        getSystemService(InputManager::class.java).registerInputDeviceListener(this, null)
        showGear()
    }

    /** While the game is in front, a save from another device can come at any time. */
    private val sync = object : Runnable {
        override fun run() {
            FolderSync.start(this@GameActivity)
            gear.postDelayed(this, 20_000)
        }
    }

    override fun onResume() {
        super.onResume()
        showControls()
        if (mBrokenLibraries) return
        sync.run()
        PlayerFiles.retryMusic(this)
    }

    /** The game saves as soon as it is not in front. The system can end the app at any time after that. */
    override fun onPause() {
        super.onPause()
        if (mBrokenLibraries) return
        gear.removeCallbacks(sync)
        nativeSave()
    }

    override fun onDestroy() {
        // The game's thread must not wait for a screen that will not come back.
        screen?.complete(false)
        getSystemService(InputManager::class.java).unregisterInputDeviceListener(this)
        // Android makes a new activity after a change like new system colors. The game goes on in a new
        // process, from its save. SDL2 ends this one in its own onDestroy.
        if (isChangingConfigurations) startActivity(Intent.makeRestartActivityTask(componentName))
        super.onDestroy()
        // The process still holds the game's old state. The next start needs a new one.
        Process.killProcess(Process.myPid())
    }

    private fun showControls() {
        if (mBrokenLibraries) return
        controls.shown = when (TouchControls.now(this)) {
            TouchControls.Automatic -> gamepads().isEmpty()
            TouchControls.On -> true
            TouchControls.Off -> false
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        showControls()
    }

    override fun onInputDeviceAdded(id: Int) = showControls()
    override fun onInputDeviceRemoved(id: Int) = showControls()
    override fun onInputDeviceChanged(id: Int) = showControls()

    /** The gear shows for a few seconds at the start and after each touch beside the controls. */
    private fun showGear() {
        gear.visibility = View.VISIBLE
        gear.removeCallbacks(hideGear)
        gear.postDelayed(hideGear, 4000)
    }

    /** Back opens the settings. SDL2 would take it as a key of a keyboard. A controller's Back is Select. */
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.keyCode != KeyEvent.KEYCODE_BACK || SDLControllerManager.isDeviceSDLJoystick(event.deviceId)) return super.dispatchKeyEvent(event)
        if (event.action == KeyEvent.ACTION_UP && !mBrokenLibraries) nativeWantSettings()
        return true
    }

    private external fun nativeButtons(down: Int)
    private external fun nativeWantSettings()
    private external fun nativeSave()
    private external fun nativeInsets(left: Float, right: Float)

    /**
     * host.c calls this on the game's thread, which waits here until the player closes the
     * screen. The setup's answer: the folder has the ROM. The settings' answer: the file changed.
     */
    @Keep fun showScreen(setup: Boolean): Boolean {
        val answer = CompletableFuture<Boolean>()
        screen = answer
        runOnUiThread { startActivity(Intent(this, if (setup) SetupActivity::class.java else SettingsActivity::class.java)) }
        return answer.get()
    }

    /** host.c calls this before the game reads its files. A slow folder does not hold the game for long. */
    @Keep fun syncFirst() {
        try { FolderSync.start(this).get(10, TimeUnit.SECONDS) } catch (_: TimeoutException) {}
        val store = SettingsStore(filesDir)
        store.fitMusic()
        runOnUiThread { PlayerFiles.checkMusic(this, store) }
    }

    /** host.c calls this when the game saved because it leaves the screen. */
    @Keep fun saved() { FolderSync.start(this) }

    /** host.c calls this from the game's loop. */
    @Keep fun rumble(low: Float, high: Float, milliseconds: Int) = Rumble.play(this, low, high, milliseconds)

    companion object {
        /** The answer that the game's thread waits for. */
        @Volatile var screen: CompletableFuture<Boolean>? = null
    }
}

/** The connected game controllers. */
fun gamepads() = InputDevice.getDeviceIds().toList().mapNotNull(InputDevice::getDevice).filter {
    !it.isVirtual && (it.supportsSource(InputDevice.SOURCE_GAMEPAD) || it.supportsSource(InputDevice.SOURCE_JOYSTICK))
}
