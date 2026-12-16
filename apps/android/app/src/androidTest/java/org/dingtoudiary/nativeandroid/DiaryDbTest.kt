package org.dingtoudiary.nativeandroid

import androidx.room.Room
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.StringWriter
import java.util.UUID

@RunWith(AndroidJUnit4::class)
class DiaryDbTest {
    private inline fun <T> DiaryDb.withDb(block: (DiaryDb) -> T): T = try { block(this) } finally { close() }
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private fun fixture(name: String) = instrumentation.context.assets.open("$name.json").bufferedReader(Charsets.UTF_8).use(Backup::decode)

    @Test fun crudSurvivesReopenAndWeekCountsTrackEdits() = runBlocking {
        val file = "test-${UUID.randomUUID()}.db"
        fun open() = Room.databaseBuilder(context, DiaryDb::class.java, file).build()
        val rows = (Category.entries + Category.Reading).map { Entry.new(it) }
        try {
            open().withDb { db -> db.diary().insert(rows) }
            open().withDb { db ->
                val dao = db.diary()
                assertEquals(rows.toSet(), dao.snapshot().toSet())
                // Use a captured local day rather than depending on the test finishing before midnight.
                val today = rows.first().localTime().toLocalDate()
                assertEquals(2, timeline(dao.snapshot(), "reading", today).values.flatten().size)
                dao.update(rows.first().copy(category = "family", note = "改记陪家人"))
                dao.delete(rows.last())
                val after = dao.snapshot()
                assertEquals(Category.entries.size, after.size)
                assertTrue(timeline(after, "reading", today).isEmpty())
                assertEquals(2, timeline(after, "family", today).values.flatten().size)
            }
        } finally { context.deleteDatabase(file) }
        Unit
    }

    @Test fun fixtureImportsAreAtomicAgainstActualRoomStore() = runBlocking {
        Room.inMemoryDatabaseBuilder(context, DiaryDb::class.java).build().withDb { db ->
            val dao = db.diary()
            val unrelated = Entry.new(Category.Exercise)
            dao.insert(listOf(unrelated))
            assertEquals(1, dao.merge(fixture("duplicate")))
            assertEquals(1, dao.merge(fixture("valid")))
            assertEquals(0, dao.merge(fixture("valid")))
            val baseline = dao.snapshot()
            assertEquals((fixture("valid") + unrelated).toSet(), baseline.toSet())
            val wire = StringWriter().also { Backup.encode(baseline, it) }.toString()
            assertEquals(baseline, Backup.decode(wire.reader()))
            for (file in listOf("unknown-version", "conflict", "invalid-last", "v1-forbidden-workout",
                "v1-null-workout", "v1-forbidden-reading", "v2-valid-workout", "v2-mixed-entries",
                "v2-invalid-workout", "v2-forbidden-reading", "v3-mixed-entries", "v3-invalid-reading")) {
                try { dao.merge(fixture(file)); fail("Expected rejection for $file") } catch (_: BackupError) { }
                assertEquals(baseline, dao.snapshot())
            }
            val novel = Entry.new(Category.Friends)
            try { dao.merge(listOf(novel, unrelated.copy(note = "冲突"))); fail("Expected local conflict") } catch (_: BackupError) { }
            assertEquals(baseline, dao.snapshot())
            // Even a DB-level failure after the first INSERT must leave no partial import.
            db.openHelper.writableDatabase.execSQL("CREATE TRIGGER reject_test BEFORE INSERT ON entries WHEN NEW.note = 'reject' BEGIN SELECT RAISE(ABORT, 'test'); END")
            val result = runCatching { dao.merge(listOf(novel, Entry.new(Category.Family).copy(note = "reject"))) }
            assertTrue(result.isFailure)
            assertEquals(baseline, dao.snapshot())
        }
    }
}
