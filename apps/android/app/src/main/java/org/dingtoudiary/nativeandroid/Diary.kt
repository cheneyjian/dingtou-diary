package org.dingtoudiary.nativeandroid

import androidx.room.Entity
import androidx.room.PrimaryKey
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatterBuilder
import java.time.temporal.TemporalAdjusters
import java.util.UUID

enum class Category(val key: String, val title: String, val prompt: String) {
    Reading("reading", "读书", "哪句话想留下？"), Exercise("exercise", "健身", "今天做了什么运动？"),
    Investment("investment", "投资", "这次投资有什么值得记下？"), Friends("friends", "帮朋友", "帮上了什么忙？"), Family("family", "陪家人", "一起做了什么？");
    companion object { fun of(key: String) = entries.first { it.key == key } }
}

private val milliseconds = DateTimeFormatterBuilder().appendInstant(3).toFormatter()
fun timestamp(instant: Instant = Instant.now()): String = milliseconds.format(instant)
val knownZones: Set<String> = ZoneId.getAvailableZoneIds() + "UTC"

@Entity(tableName = "entries")
data class Entry(
    @PrimaryKey val id: String,
    val category: String,
    val occurredAt: String,
    val timeZoneID: String,
    val note: String,
    val durationMinutes: Int?,
    val createdAt: String,
    val updatedAt: String
) {
    fun localTime() = Instant.parse(occurredAt).atZone(ZoneId.of(timeZoneID))
    companion object {
        fun new(category: Category): Entry {
            val now = timestamp()
            val zone = ZoneId.systemDefault().id.takeIf { it in knownZones } ?: "UTC"
            return Entry(UUID.randomUUID().toString(), category.key, now, zone, "", null, now, now)
        }
    }
}

fun weekStart(today: LocalDate): LocalDate = today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))

/** Group first by the date where the event happened, then by instant within that date. */
fun timeline(entries: List<Entry>, category: String?, weekOf: LocalDate?): Map<LocalDate, List<Entry>> {
    val monday = weekOf?.let(::weekStart)
    return entries.asSequence().filter { category == null || it.category == category }
        .sortedWith(compareByDescending<Entry> { it.occurredAt }.thenBy { it.id })
        .groupBy { it.localTime().toLocalDate() }
        .filterKeys { monday == null || (!it.isBefore(monday) && it.isBefore(monday.plusWeeks(1))) }
        .toSortedMap(reverseOrder())
}
