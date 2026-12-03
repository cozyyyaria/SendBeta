package com.example.sendbeta.analysis

import android.graphics.Color
import org.json.JSONArray
import org.json.JSONObject

/**
 * Kinds of marker on a route photo. Hand and foot marks are the moves: they're numbered in the
 * order they were placed (1, 2, 3…) and joined by a line, so the photo reads as a sequence.
 */
enum class RouteMarkKind(val label: String, val color: Int, val isMove: Boolean, val single: Boolean) {
    HAND("Hand", Color.parseColor("#D9FF52"), isMove = true, single = false),
    FOOT("Foot", Color.parseColor("#79B9FF"), isMove = true, single = false),
    START("Start", Color.parseColor("#1A7F55"), isMove = false, single = true),
    CRUX("Crux", Color.parseColor("#FF7F66"), isMove = false, single = true),
    TOP("Top", Color.parseColor("#EDAF27"), isMove = false, single = true),
    NOTE("Note", Color.parseColor("#18201D"), isMove = false, single = false)
}

/** One marker: what it is, where on the photo (fractions 0..1), and text for notes. */
data class RouteMark(val id: Long, val kind: RouteMarkKind, val point: NormPoint, val text: String? = null)

object RouteMarks {

    /** Move number for each hand/foot mark, in placement order (other kinds get none). */
    fun moveNumbers(marks: List<RouteMark>): Map<Long, Int> {
        var n = 0
        return marks.filter { it.kind.isMove }.associate { it.id to ++n }
    }

    fun toJson(list: List<RouteMark>): String? {
        if (list.isEmpty()) return null
        val array = JSONArray()
        list.forEach { m ->
            array.put(JSONObject().apply {
                put("id", m.id); put("kind", m.kind.name)
                put("x", m.point.x.toDouble()); put("y", m.point.y.toDouble())
                m.text?.let { put("text", it) }
            })
        }
        return array.toString()
    }

    fun fromJson(json: String?): List<RouteMark> {
        if (json.isNullOrBlank()) return emptyList()
        return try {
            val array = JSONArray(json)
            (0 until array.length()).mapNotNull { i ->
                val o = array.getJSONObject(i)
                val kind = runCatching { RouteMarkKind.valueOf(o.getString("kind")) }.getOrNull() ?: return@mapNotNull null
                RouteMark(
                    id = o.getLong("id"),
                    kind = kind,
                    point = NormPoint(o.getDouble("x").toFloat(), o.getDouble("y").toFloat()),
                    text = if (o.has("text")) o.getString("text") else null
                )
            }
        } catch (e: Exception) {
            emptyList()
        }
    }
}
