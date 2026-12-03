package com.example.sendbeta.ui

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.util.AttributeSet
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import com.example.sendbeta.analysis.NormPoint
import com.example.sendbeta.analysis.RouteMark
import com.example.sendbeta.analysis.RouteMarkKind
import com.example.sendbeta.analysis.RouteMarks
import kotlin.math.hypot

/**
 * A route photo with the beta drawn on it: numbered hand/foot moves joined in order, Start /
 * Crux / Top tags and text notes. Marks are stored as fractions of the photo, so they stay on
 * their holds at any size (the small preview on the route screen and the full-screen editor).
 *
 * When [editable]: tapping the photo places a [tool] mark, dragging a mark moves it, and
 * tapping a mark reports it (to edit or delete it).
 */
class RoutePhotoView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
    defStyleAttr: Int = 0
) : View(context, attrs, defStyleAttr) {

    var bitmap: Bitmap? = null
        set(value) { field = value; invalidate() }

    var marks: List<RouteMark> = emptyList()
        set(value) { field = value; invalidate() }

    var editable = false

    /** Smaller markers for the preview card. */
    var compact = false
        set(value) { field = value; invalidate() }

    /** Kind placed by the next tap on an empty spot (null = taps only select marks). */
    var tool: RouteMarkKind? = null

    var onPlace: ((RouteMarkKind, NormPoint) -> Unit)? = null
    var onMarkTapped: ((RouteMark) -> Unit)? = null
    var onMarkMoved: ((RouteMark, NormPoint) -> Unit)? = null

    private val density = resources.displayMetrics.density
    private val imageRect = RectF()

    private val photoPaint = Paint(Paint.FILTER_BITMAP_FLAG)
    private val emptyPaint = Paint().apply { color = Color.parseColor("#18201D") }
    private val sequencePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE; strokeWidth = 2.5f * density; color = Color.WHITE
        pathEffect = DashPathEffect(floatArrayOf(7f * density, 6f * density), 0f)
        setShadowLayer(3f * density, 0f, 0f, Color.argb(160, 0, 0, 0))
    }
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE; strokeWidth = 2f * density; color = Color.parseColor("#18201D")
    }
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER; isFakeBoldText = true; textSize = 12f * density
    }
    private val sequencePath = Path()

    // Drag state
    private val touchSlop = ViewConfiguration.get(context).scaledTouchSlop
    private var downX = 0f
    private var downY = 0f
    private var touched: RouteMark? = null
    private var dragging = false

    /** Fit-centre area of the photo inside the view. */
    private fun updateImageRect() {
        val b = bitmap
        if (b == null) { imageRect.set(0f, 0f, width.toFloat(), height.toFloat()); return }
        val scale = minOf(width.toFloat() / b.width, height.toFloat() / b.height)
        val w = b.width * scale; val h = b.height * scale
        val left = (width - w) / 2f; val top = (height - h) / 2f
        imageRect.set(left, top, left + w, top + h)
    }

    private fun px(p: NormPoint) = imageRect.left + p.x * imageRect.width()
    private fun py(p: NormPoint) = imageRect.top + p.y * imageRect.height()

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        updateImageRect()
        val b = bitmap
        if (b == null) { canvas.drawRect(imageRect, emptyPaint); return }
        canvas.drawBitmap(b, null, imageRect, photoPaint)

        // Small marks in the preview, full size in the editor
        val r = (if (compact) 9f else 14f) * density
        textPaint.textSize = r * 0.95f

        // 1. Moves in order, joined by a dashed line
        val numbers = RouteMarks.moveNumbers(marks)
        val moves = marks.filter { it.kind.isMove }
        if (moves.size >= 2) {
            sequencePath.reset()
            sequencePath.moveTo(px(moves[0].point), py(moves[0].point))
            moves.drop(1).forEach { sequencePath.lineTo(px(it.point), py(it.point)) }
            canvas.drawPath(sequencePath, sequencePaint)
        }

        // 2. Markers (the one being dragged is drawn last, on top)
        marks.sortedBy { it.id == touched?.id && dragging }.forEach { m ->
            val x = px(m.point); val y = py(m.point)
            val lifted = dragging && m.id == touched?.id
            val radius = if (lifted) r * 1.3f else r
            if (m.kind.isMove) {
                fillPaint.color = m.kind.color
                canvas.drawCircle(x, y, radius, fillPaint)
                canvas.drawCircle(x, y, radius, ringPaint)
                textPaint.color = Color.parseColor("#18201D")
                val label = (if (m.kind == RouteMarkKind.FOOT) "F" else "") + (numbers[m.id] ?: "")
                canvas.drawText(label, x, y - (textPaint.descent() + textPaint.ascent()) / 2, textPaint)
            } else {
                drawTag(canvas, x, y, m, radius)
            }
        }
    }

    /** Start / Crux / Top / note: a dot on the hold with a labelled tag above it. */
    private fun drawTag(canvas: Canvas, x: Float, y: Float, m: RouteMark, r: Float) {
        fillPaint.color = m.kind.color
        canvas.drawCircle(x, y, r * 0.55f, fillPaint)
        canvas.drawCircle(x, y, r * 0.55f, ringPaint.apply { color = Color.WHITE })
        ringPaint.color = Color.parseColor("#18201D")

        val label = if (m.kind == RouteMarkKind.NOTE) (m.text ?: "Note").take(28) else m.kind.label.uppercase()
        textPaint.color = if (m.kind == RouteMarkKind.CRUX || m.kind == RouteMarkKind.TOP) Color.parseColor("#18201D") else Color.WHITE
        val w = textPaint.measureText(label) + r * 1.4f
        val h = r * 1.9f
        val rect = RectF(x - w / 2, y - r * 0.8f - h, x + w / 2, y - r * 0.8f)
        // Keep the tag on screen near the edges
        if (rect.left < 0) rect.offset(-rect.left, 0f)
        if (rect.right > width) rect.offset(width - rect.right, 0f)
        if (rect.top < 0) rect.offset(0f, r * 1.6f + h)
        canvas.drawRoundRect(rect, h / 2, h / 2, fillPaint)
        canvas.drawText(label, rect.centerX(), rect.centerY() - (textPaint.descent() + textPaint.ascent()) / 2, textPaint)
    }

    private fun markAt(x: Float, y: Float): RouteMark? {
        val hitRadius = 24f * density
        return marks.lastOrNull { hypot(px(it.point) - x, py(it.point) - y) <= hitRadius }
    }

    private fun toPoint(x: Float, y: Float) = NormPoint(
        ((x - imageRect.left) / imageRect.width()).coerceIn(0f, 1f),
        ((y - imageRect.top) / imageRect.height()).coerceIn(0f, 1f)
    )

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (!editable) return super.onTouchEvent(event)
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downX = event.x; downY = event.y
                touched = markAt(event.x, event.y)
                dragging = false
                return true
            }
            MotionEvent.ACTION_MOVE -> {
                val m = touched ?: return true
                if (!dragging && hypot(event.x - downX, event.y - downY) > touchSlop) {
                    dragging = true
                    parent?.requestDisallowInterceptTouchEvent(true)
                }
                if (dragging) {
                    val moved = m.copy(point = toPoint(event.x, event.y))
                    touched = moved
                    marks = marks.map { if (it.id == m.id) moved else it }
                }
                return true
            }
            MotionEvent.ACTION_UP -> {
                val m = touched
                when {
                    m != null && dragging -> onMarkMoved?.invoke(m, m.point)
                    m != null -> onMarkTapped?.invoke(m)
                    imageRect.contains(event.x, event.y) -> tool?.let { onPlace?.invoke(it, toPoint(event.x, event.y)) }
                }
                touched = null; dragging = false
                invalidate()
                return true
            }
            MotionEvent.ACTION_CANCEL -> { touched = null; dragging = false; invalidate(); return true }
        }
        return true
    }
}
