package app.airhand.android.data

import android.content.Context
import androidx.annotation.StringRes
import app.airhand.android.R
import app.airhand.android.core.OsKind
import app.airhand.android.core.optStringOrNull
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

/** Controller-side shortcut; codes are W3C KeyboardEvent.code values sent by the existing input protocol. */
data class SavedShortcut(val id: String, val title: String?, val codes: List<String>) {
    fun toJson(): JSONObject = JSONObject().put("id", id).put("title", title ?: JSONObject.NULL).put("codes", JSONArray(codes))

    companion object {
        fun custom() = SavedShortcut("custom:${UUID.randomUUID()}", "", emptyList())

        fun parse(o: JSONObject): SavedShortcut? {
            val id = o.optString("id").takeIf { it.isNotBlank() } ?: return null
            val a = o.optJSONArray("codes") ?: return null
            val codes = (0 until a.length()).map { a.optString(it) }
            if (codes.isEmpty() || codes.size > 4 || codes.any { !GameBind.valid(it) || it.startsWith("mouse:") || it.startsWith("wheel:") }) return null
            return SavedShortcut(id, o.optStringOrNull("title")?.takeIf { it.isNotBlank() }, codes)
        }
    }
}

data class ShortcutPreset(val id: String, @StringRes val label: Int, val codes: List<String>) {
    fun saved() = SavedShortcut(id, null, codes)
}

object ShortcutDefaults {
    fun forOs(os: OsKind): List<ShortcutPreset> = when (os) {
        OsKind.MAC -> listOf(
            ShortcutPreset("combo_cmd_tab", R.string.combo_cmd_tab, listOf("MetaLeft", "Tab")),
            ShortcutPreset("combo_spotlight", R.string.combo_spotlight, listOf("MetaLeft", "Space")),
            ShortcutPreset("combo_mission_control", R.string.combo_mission_control, listOf("ControlLeft", "ArrowUp")),
            ShortcutPreset("combo_cmd_w", R.string.combo_cmd_w, listOf("MetaLeft", "KeyW")),
            ShortcutPreset("combo_cmd_q", R.string.combo_cmd_q, listOf("MetaLeft", "KeyQ")),
            ShortcutPreset("combo_force_quit", R.string.combo_force_quit, listOf("MetaLeft", "AltLeft", "Escape")),
            ShortcutPreset("combo_lock_mac", R.string.combo_lock_mac, listOf("ControlLeft", "MetaLeft", "KeyQ")),
            ShortcutPreset("combo_screenshot_mac", R.string.combo_screenshot_mac, listOf("MetaLeft", "ShiftLeft", "Digit5")),
            ShortcutPreset("combo_copy_mac", R.string.combo_copy_mac, listOf("MetaLeft", "KeyC")),
            ShortcutPreset("combo_paste_mac", R.string.combo_paste_mac, listOf("MetaLeft", "KeyV")),
            ShortcutPreset("combo_undo_mac", R.string.combo_undo_mac, listOf("MetaLeft", "KeyZ")),
        )
        OsKind.WINDOWS -> listOf(
            ShortcutPreset("combo_ctrl_alt_del", R.string.combo_ctrl_alt_del, listOf("ControlLeft", "AltLeft", "Delete")),
            ShortcutPreset("combo_alt_tab", R.string.combo_alt_tab, listOf("AltLeft", "Tab")),
            ShortcutPreset("combo_win", R.string.combo_win, listOf("MetaLeft")),
            ShortcutPreset("combo_win_d", R.string.combo_win_d, listOf("MetaLeft", "KeyD")),
            ShortcutPreset("combo_win_e", R.string.combo_win_e, listOf("MetaLeft", "KeyE")),
            ShortcutPreset("combo_win_l", R.string.combo_win_l, listOf("MetaLeft", "KeyL")),
            ShortcutPreset("combo_alt_f4", R.string.combo_alt_f4, listOf("AltLeft", "F4")),
            ShortcutPreset("combo_task_manager", R.string.combo_task_manager, listOf("ControlLeft", "ShiftLeft", "Escape")),
            ShortcutPreset("combo_copy", R.string.combo_copy, listOf("ControlLeft", "KeyC")),
            ShortcutPreset("combo_paste", R.string.combo_paste, listOf("ControlLeft", "KeyV")),
            ShortcutPreset("combo_undo", R.string.combo_undo, listOf("ControlLeft", "KeyZ")),
            ShortcutPreset("combo_print_screen", R.string.combo_print_screen, listOf("PrintScreen")),
        )
        OsKind.LINUX -> listOf(
            ShortcutPreset("combo_alt_tab", R.string.combo_alt_tab, listOf("AltLeft", "Tab")),
            ShortcutPreset("combo_copy", R.string.combo_copy, listOf("ControlLeft", "KeyC")),
            ShortcutPreset("combo_paste", R.string.combo_paste, listOf("ControlLeft", "KeyV")),
            ShortcutPreset("combo_undo", R.string.combo_undo, listOf("ControlLeft", "KeyZ")),
        )
        else -> emptyList()
    }
}

/** Profiles are keyed by remote OS so editing a Mac shortcut never changes the Windows list. */
class ShortcutStore(context: Context) {
    private val file = File(context.filesDir, "shortcuts.json")

    @Synchronized
    fun list(os: OsKind): List<SavedShortcut> {
        val saved = runCatching { JSONObject(JsonFile.read(file) ?: "{}") }.getOrDefault(JSONObject()).optJSONArray(os.wire)
        return saved?.let { a -> (0 until a.length()).mapNotNull { i -> a.optJSONObject(i)?.let { SavedShortcut.parse(it) } } }
            ?: ShortcutDefaults.forOs(os).map(ShortcutPreset::saved)
    }

    @Synchronized
    fun save(os: OsKind, items: List<SavedShortcut>) {
        val profiles = runCatching { JSONObject(JsonFile.read(file) ?: "{}") }.getOrDefault(JSONObject())
        profiles.put(os.wire, JSONArray(items.map(SavedShortcut::toJson)))
        JsonFile.write(file, profiles.toString())
    }
}
