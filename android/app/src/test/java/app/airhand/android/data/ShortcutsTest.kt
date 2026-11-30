package app.airhand.android.data

import app.airhand.android.core.OsKind
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ShortcutsTest {
    @Test fun copyUsesTheRemoteOperatingSystem() {
        assertEquals(listOf("MetaLeft", "KeyC"), ShortcutDefaults.forOs(OsKind.MAC).first { it.id == "combo_copy_mac" }.codes)
        assertEquals(listOf("ControlLeft", "KeyC"), ShortcutDefaults.forOs(OsKind.WINDOWS).first { it.id == "combo_copy" }.codes)
        assertEquals(listOf("ControlLeft", "KeyC"), ShortcutDefaults.forOs(OsKind.LINUX).first { it.id == "combo_copy" }.codes)
    }

    @Test fun savedShortcutRejectsNonKeyboardInput() {
        val bad = JSONObject().put("id", "custom:bad").put("title", "Bad").put("codes", JSONArray(listOf("mouse:left")))
        assertNull(SavedShortcut.parse(bad))
        val good = JSONObject().put("id", "custom:copy").put("title", "Copy").put("codes", JSONArray(listOf("MetaLeft", "KeyC")))
        assertEquals(listOf("MetaLeft", "KeyC"), SavedShortcut.parse(good)?.codes)
    }
}
