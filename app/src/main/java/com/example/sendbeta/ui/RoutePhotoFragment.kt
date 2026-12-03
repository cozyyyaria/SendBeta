package com.example.sendbeta.ui

import android.os.Bundle
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.TextView
import android.widget.Toast
import androidx.activity.OnBackPressedCallback
import androidx.fragment.app.Fragment
import androidx.lifecycle.lifecycleScope
import com.example.sendbeta.R
import com.example.sendbeta.analysis.NormPoint
import com.example.sendbeta.analysis.RouteMark
import com.example.sendbeta.analysis.RouteMarkKind
import com.example.sendbeta.analysis.RouteMarks
import com.example.sendbeta.data.RoutePhotoFiles
import com.example.sendbeta.data.SendBetaRepository
import com.google.android.material.chip.Chip
import com.google.android.material.chip.ChipGroup
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.google.android.material.textfield.TextInputEditText
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/**
 * Full-screen editor for a route's reference photo: place numbered hand / foot moves,
 * Start / Crux / Top tags and text notes on the wall, then save them with the route.
 */
class RoutePhotoFragment : Fragment() {

    companion object {
        private const val ARG_ROUTE_ID = "route_id"

        fun newInstance(routeId: Long): RoutePhotoFragment = RoutePhotoFragment().apply {
            arguments = Bundle().apply { putLong(ARG_ROUTE_ID, routeId) }
        }
    }

    private val repo by lazy { SendBetaRepository.get(requireContext()) }
    private val routeId get() = arguments?.getLong(ARG_ROUTE_ID) ?: 0L

    private var editor: RoutePhotoView? = null
    private var marks: List<RouteMark> = emptyList()
    private val history = ArrayDeque<List<RouteMark>>() // for Undo
    private var changed = false

    private val backCallback = object : OnBackPressedCallback(true) {
        override fun handleOnBackPressed() = leave()
    }

    override fun onCreateView(inflater: LayoutInflater, container: ViewGroup?, savedInstanceState: Bundle?): View? =
        inflater.inflate(R.layout.fragment_route_photo, container, false)

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        requireActivity().onBackPressedDispatcher.addCallback(viewLifecycleOwner, backCallback)

        val photo = view.findViewById<RoutePhotoView>(R.id.route_photo_editor)
        editor = photo
        photo.editable = true
        photo.onPlace = { kind, point -> place(kind, point) }
        photo.onMarkTapped = { mark -> showMarkOptions(mark) }
        photo.onMarkMoved = { mark, point -> update(marks.map { if (it.id == mark.id) it.copy(point = point) else it }) }

        setUpTools(view.findViewById(R.id.photo_tools), photo)

        view.findViewById<View>(R.id.btn_photo_back).setOnClickListener { leave() }
        view.findViewById<View>(R.id.btn_photo_save).setOnClickListener { save() }
        view.findViewById<View>(R.id.btn_photo_undo).setOnClickListener {
            history.removeLastOrNull()?.let { marks = it; changed = true; refresh() }
        }
        view.findViewById<View>(R.id.btn_photo_clear).setOnClickListener {
            if (marks.isEmpty()) return@setOnClickListener
            MaterialAlertDialogBuilder(requireContext())
                .setTitle("Clear all markers?")
                .setMessage("You can still undo this before saving.")
                .setPositiveButton("Clear") { _, _ -> update(emptyList()) }
                .setNegativeButton("Cancel", null)
                .show()
        }

        // Load the route's photo and saved marks
        viewLifecycleOwner.lifecycleScope.launch {
            val route = repo.route(routeId).first() ?: run { parentFragmentManager.popBackStack(); return@launch }
            view.findViewById<TextView>(R.id.photo_route_name).text = "${route.name} · ${route.grade}"
            marks = RouteMarks.fromJson(route.photoMarks)
            photo.bitmap = RoutePhotoFiles.load(route.photoPath, RoutePhotoFiles.MAX_SIDE)
            refresh()
        }
    }

    /** One chip per marker kind; the selected one is placed by the next tap on the photo. */
    private fun setUpTools(group: ChipGroup, photo: RoutePhotoView) {
        RouteMarkKind.values().forEach { kind ->
            group.addView(Chip(requireContext()).apply {
                id = View.generateViewId()
                text = kind.label
                isCheckable = true
                chipIcon = android.graphics.drawable.GradientDrawable().apply {
                    shape = android.graphics.drawable.GradientDrawable.OVAL
                    setColor(kind.color)
                    setStroke((1.5f * resources.displayMetrics.density).toInt(), android.graphics.Color.WHITE)
                }
                isChipIconVisible = true
                isCheckedIconVisible = false
                // Selected tool = solid lime, the rest plain white, so it's clear what a tap places
                chipBackgroundColor = android.content.res.ColorStateList(
                    arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()),
                    intArrayOf(android.graphics.Color.parseColor("#D9FF52"), android.graphics.Color.parseColor("#F5F7F4"))
                )
                chipStrokeWidth = 0f
                setTextColor(android.graphics.Color.parseColor("#18201D"))
                tag = kind
            })
        }
        group.setOnCheckedStateChangeListener { g, ids ->
            photo.tool = ids.firstOrNull()?.let { g.findViewById<Chip>(it)?.tag as? RouteMarkKind }
        }
        (group.getChildAt(0) as? Chip)?.isChecked = true // start with Hand
    }

    private fun place(kind: RouteMarkKind, point: NormPoint) {
        if (kind == RouteMarkKind.NOTE) {
            askText("Add a note", null) { text -> add(kind, point, text) }
        } else {
            add(kind, point, null)
        }
    }

    private fun add(kind: RouteMarkKind, point: NormPoint, text: String?) {
        val id = (marks.maxOfOrNull { it.id } ?: 0L) + 1
        // Start / Crux / Top exist once: placing one again moves it
        val kept = if (kind.single) marks.filter { it.kind != kind } else marks
        update(kept + RouteMark(id, kind, point, text))
    }

    private fun showMarkOptions(mark: RouteMark) {
        val number = RouteMarks.moveNumbers(marks)[mark.id]
        val title = when {
            number != null -> "${mark.kind.label} · move $number"
            mark.kind == RouteMarkKind.NOTE -> "Note: ${mark.text}"
            else -> mark.kind.label
        }
        val options = mutableListOf<Pair<String, () -> Unit>>()
        if (mark.kind == RouteMarkKind.NOTE) {
            options += "Edit text" to {
                askText("Edit note", mark.text) { t -> update(marks.map { if (it.id == mark.id) it.copy(text = t) else it }) }
            }
        }
        if (mark.kind.isMove) {
            val other = if (mark.kind == RouteMarkKind.HAND) RouteMarkKind.FOOT else RouteMarkKind.HAND
            options += "Change to ${other.label.lowercase()}" to {
                update(marks.map { if (it.id == mark.id) it.copy(kind = other) else it })
            }
        }
        options += "Delete" to { update(marks.filter { it.id != mark.id }) }

        MaterialAlertDialogBuilder(requireContext())
            .setTitle(title)
            .setItems(options.map { it.first }.toTypedArray()) { _, which -> options[which].second() }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun askText(title: String, current: String?, onDone: (String) -> Unit) {
        val input = TextInputEditText(requireContext()).apply {
            hint = "e.g. heel hook here, drop knee"
            setText(current)
        }
        MaterialAlertDialogBuilder(requireContext())
            .setTitle(title)
            .setView(FrameLayout(requireContext()).apply { setPadding(48, 16, 48, 0); addView(input) })
            .setPositiveButton("OK") { _, _ ->
                input.text?.toString()?.trim()?.takeIf { it.isNotEmpty() }?.let(onDone)
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    /** Every change goes through here so Undo works. */
    private fun update(newMarks: List<RouteMark>) {
        history.addLast(marks)
        if (history.size > 50) history.removeFirst()
        marks = newMarks
        changed = true
        refresh()
    }

    private fun refresh() {
        editor?.marks = marks
        val moves = marks.count { it.kind.isMove }
        view?.findViewById<TextView>(R.id.photo_move_count)?.text = if (moves == 1) "1 move" else "$moves moves"
    }

    private fun save() {
        val appContext = requireContext().applicationContext
        // Activity scope: the save finishes even though this screen closes right away
        val json = RouteMarks.toJson(marks)
        requireActivity().lifecycleScope.launch { repo.updatePhotoMarks(routeId, json) }
        Toast.makeText(appContext, "Beta saved", Toast.LENGTH_SHORT).show()
        changed = false
        parentFragmentManager.popBackStack()
    }

    private fun leave() {
        if (!changed) { parentFragmentManager.popBackStack(); return }
        MaterialAlertDialogBuilder(requireContext())
            .setTitle("Save your markers?")
            .setPositiveButton("Save") { _, _ -> save() }
            .setNegativeButton("Discard") { _, _ -> changed = false; parentFragmentManager.popBackStack() }
            .setNeutralButton("Keep editing", null)
            .show()
    }

    // Full screen: hide the floating bottom bar while editing
    override fun onResume() {
        super.onResume()
        activity?.findViewById<View>(R.id.bottom_nav_card)?.visibility = View.GONE
    }

    override fun onPause() {
        super.onPause()
        activity?.findViewById<View>(R.id.bottom_nav_card)?.visibility = View.VISIBLE
    }

    override fun onDestroyView() {
        super.onDestroyView()
        editor = null
    }
}
