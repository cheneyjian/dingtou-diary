package org.dingtoudiary.nativeandroid

import com.google.gson.JsonNull
import com.google.gson.JsonParser
import org.junit.Assert.*
import org.junit.Test
import java.io.StringWriter
import java.time.LocalDate

class BackupContractTest {
    private fun raw(name: String) = requireNotNull(javaClass.getResourceAsStream("/$name.json")) { "Missing shared fixture $name" }
        .bufferedReader(Charsets.UTF_8).use { it.readText() }
    private fun rows(name: String) = Backup.decode(raw(name).reader())

    @Test fun validRoundTripsEveryFieldAndCanBeReimported() {
        val entries = rows("valid")
        assertEquals(2, entries.size)
        assertNull(entries.first().durationMinutes)
        assertEquals("重读「序言」\n记下一个问题。", entries.last().note)
        val output = StringWriter().also { Backup.encode(entries, it) }
        assertEquals(entries, Backup.decode(output.toString().reader()))
        assertEquals(emptyList<Entry>(), Backup.additions(entries, entries.reversed()))
    }

    @Test fun exactRepeatAddsJustOneRowAndRetainsUnrelatedRows() {
        val incoming = rows("duplicate")
        val unrelated = rows("valid").last()
        val additions = Backup.additions(listOf(unrelated), incoming)
        assertEquals(listOf(incoming.first()), additions)
        assertTrue(Backup.additions(listOf(unrelated) + additions, incoming).isEmpty())
    }

    @Test fun conflictsAreRejectedBothWithinFileAndAgainstStore() {
        assertThrows(BackupError::class.java) { Backup.additions(emptyList(), rows("conflict")) }
        val valid = rows("valid")
        assertThrows(BackupError::class.java) { Backup.additions(listOf(valid.last().copy(note = "另一个版本")), valid) }
    }

    @Test fun invalidOrUnsupportedBackupsRejectEntireFile() {
        for (name in listOf("unknown-version", "invalid-last", "v1-forbidden-workout", "v1-null-workout",
            "v1-forbidden-reading", "v2-valid-workout", "v2-mixed-entries", "v2-invalid-workout",
            "v2-forbidden-reading", "v3-mixed-entries", "v3-invalid-reading")) {
            assertThrows(name, BackupError::class.java) { rows(name) }
        }
    }

    @Test fun readingIsReservedOnlyOnEntriesEvenWhenNull() {
        val root = JsonParser.parseString(raw("valid")).asJsonObject
        root.add("reading", JsonNull.INSTANCE)
        assertEquals(rows("valid"), Backup.decode(root.toString().reader()))
        for (entry in root.getAsJsonArray("entries")) {
            entry.asJsonObject.add("reading", JsonNull.INSTANCE)
            assertThrows(BackupError::class.java) { Backup.decode(root.toString().reader()) }
            entry.asJsonObject.remove("reading")
        }
    }

    @Test fun rejectsMissingFieldsAndWrongTypes() {
        for (field in listOf("id", "category", "timeZoneID", "occurredAt", "createdAt", "updatedAt", "durationMinutes", "note")) {
            val root = JsonParser.parseString(raw("valid")).asJsonObject
            root.getAsJsonArray("entries")[1].asJsonObject.remove(field)
            assertThrows(field, BackupError::class.java) { Backup.decode(root.toString().reader()) }
        }
        val bad = listOf("id" to "\"00000000-0000-4000-8000-00000000000A\"", "timeZoneID" to "\"+02:00\"",
            "note" to "null", "category" to "true", "createdAt" to "\"2025-02-29T00:00:00.000Z\"",
            "updatedAt" to "\"2026-01-01T24:00:00.000Z\"", "occurredAt" to "\"2025-02-28T00:00:00Z\"",
            "durationMinutes" to "0", "durationMinutes" to "2147483648", "durationMinutes" to "\"3\"", "durationMinutes" to "1.0")
        for ((field, value) in bad) {
            val root = JsonParser.parseString(raw("valid")).asJsonObject
            root.getAsJsonArray("entries")[1].asJsonObject.add(field, JsonParser.parseString(value))
            assertThrows("$field=$value", BackupError::class.java) { Backup.decode(root.toString().reader()) }
        }
    }

    @Test fun envelopeIsStrictButAdditionalKeysAreIgnored() {
        val root = JsonParser.parseString(raw("valid")).asJsonObject
        root.add("extra", JsonNull.INSTANCE)
        root.getAsJsonArray("entries")[0].asJsonObject.addProperty("future", true)
        assertEquals(rows("valid"), Backup.decode(root.toString().reader()))
        for (bad in listOf("\"1\"", "true", "1.0")) {
            root.add("schemaVersion", JsonParser.parseString(bad))
            assertThrows(BackupError::class.java) { Backup.decode(root.toString().reader()) }
        }
        for (bad in listOf(raw("valid") + " {}", "{schemaVersion:1,entries:[]}")) {
            assertThrows(Exception::class.java) { Backup.decode(bad.reader()) }
        }
    }

    @Test fun mondayWeekAndTimelineUseEachEventsOwnDate() {
        val (sunday, monday) = rows("valid")
        val west = monday.copy(id = "another", timeZoneID = "America/Los_Angeles")
        val all = listOf(west, monday, sunday)
        val reference = LocalDate.parse("2026-12-13")
        val groups = timeline(all, null, null)
        assertEquals(listOf(LocalDate.parse("2026-12-07"), LocalDate.parse("2026-12-06")), groups.keys.toList())
        assertEquals(listOf(west, sunday), groups.values.last())
        assertEquals(listOf(monday), timeline(all, "reading", reference).values.flatten())
        assertTrue(timeline(all, "family", reference).isEmpty())
    }
}
