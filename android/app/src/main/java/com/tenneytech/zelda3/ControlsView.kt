package com.tenneytech.zelda3

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Typeface
import android.view.MotionEvent
import android.view.View

/** The on-screen controls over the game, for a player with no controller. The rules are in PadLayout.kt. */
@SuppressLint("ViewConstructor")
class ControlsView(context: Context, private val onButtons: (Int) -> Unit, private val onMiss: () -> Unit) : View(context) {
    private val dp = resources.displayMetrics.density
    private var left = 0
    private var right = 0
    private var pad = PadLayout(1f, 1f)
    private var fingers = Fingers(pad)
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        textAlign = Paint.Align.CENTER
        typeface = Typeface.DEFAULT_BOLD
    }

    var shown = false
        set(value) {
            field = value
            if (!value) fingers.clear()
            changed()
        }

    fun setCamera(left: Int, right: Int) {
        this.left = left
        this.right = right
        place()
    }

    private fun place() {
        if (width == 0) return
        pad = PadLayout(width / dp, height / dp, left / dp, right / dp)
        fingers = Fingers(pad)
        // The D-pad is where the system takes a swipe for its Back gesture.
        systemGestureExclusionRects = listOf(Rect(0, height / 2, width / 4, height))
        changed()
    }

    private fun changed() {
        onButtons(fingers.held)
        invalidate()
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) = place()

    /** One view reads all fingers, so a thumb can roll from one button to the next. */
    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        val index = event.actionIndex
        fun x(i: Int) = event.getX(i) / dp
        fun y(i: Int) = event.getY(i) / dp
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
                if (!shown || !pad.hits(x(index), y(index))) {
                    onMiss()
                    if (event.actionMasked == MotionEvent.ACTION_DOWN) return false
                }
                if (shown) fingers.down(event.getPointerId(index), x(index), y(index))
            }
            MotionEvent.ACTION_MOVE -> if (shown) for (i in 0 until event.pointerCount) fingers.move(event.getPointerId(i), x(i), y(i))
            MotionEvent.ACTION_POINTER_UP -> fingers.up(event.getPointerId(index))
            else -> fingers.clear()
        }
        changed()
        return true
    }

    override fun onDraw(canvas: Canvas) {
        if (!shown) return
        canvas.scale(dp, dp)
        val held = fingers.held
        for ((index, key) in pad.keys.withIndex()) {
            val x = key.x - key.width / 2
            val y = key.y - key.height / 2
            val round = if (index < 4) pad.unit * 0.2f else key.height / 2
            paint.style = Paint.Style.FILL
            paint.color = if (held and key.bit != 0) Color.argb(140, 255, 255, 255) else Color.argb(90, 0, 0, 0)
            canvas.drawRoundRect(x, y, x + key.width, y + key.height, round, round, paint)
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = 1.5f
            paint.color = Color.argb(128, 255, 255, 255)
            canvas.drawRoundRect(x, y, x + key.width, y + key.height, round, round, paint)
            text.textSize = pad.unit * if (index < 10) 0.4f else 0.24f
            val name = if (index < 4) "▲▼◀▶"[index].toString() + "\uFE0E" else key.name
            canvas.drawText(name, key.x, key.y - (text.ascent() + text.descent()) / 2, text)
        }
    }
}
