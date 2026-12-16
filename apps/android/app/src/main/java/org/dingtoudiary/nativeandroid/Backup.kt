package org.dingtoudiary.nativeandroid

import com.google.gson.*
import com.google.gson.stream.JsonReader
import com.google.gson.stream.JsonToken
import java.io.Reader
import java.io.Writer
import java.time.Instant

class BackupError(message: String) : IllegalArgumentException(message)

object Backup {
    private val uuid = Regex("[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
    private val instant = Regex("[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\\.[0-9]{3}Z")
    private val gson = GsonBuilder().serializeNulls().disableHtmlEscaping().create()

    fun decode(input: Reader): List<Entry> {
        val reader = JsonReader(input).apply { strictness = Strictness.STRICT }
        val root = JsonParser.parseReader(reader)
        if (reader.peek() != JsonToken.END_DOCUMENT || !root.isJsonObject) throw BackupError("不是完整的备份对象")
        val obj = root.asJsonObject
        val version = obj["schemaVersion"]
        if (version?.isJsonPrimitive != true || !version.asJsonPrimitive.isNumber || version.asString != "1")
            throw BackupError("不支持的备份版本")
        val rows = obj["entries"]
        if (rows?.isJsonArray != true) throw BackupError("缺少记录数组")
        return rows.asJsonArray.mapIndexed { index, value ->
            fun invalid(field: String): Nothing = throw BackupError("第 ${index + 1} 条记录的 $field 无效")
            if (!value.isJsonObject) invalid("格式")
            val row = value.asJsonObject
            // Reserved even when null: a v1 import must never discard details.
            if (row.has("workout")) invalid("workout")
            if (row.has("reading")) invalid("reading")
            fun text(key: String): String {
                val v = row[key]
                if (v?.isJsonPrimitive != true || !v.asJsonPrimitive.isString) invalid(key)
                return v.asString
            }
            fun date(key: String): String = text(key).also {
                if (!instant.matches(it) || it.startsWith("0000") || runCatching { timestamp(Instant.parse(it)) }.getOrNull() != it) invalid(key)
            }
            val duration = row["durationMinutes"] ?: invalid("durationMinutes")
            val minutes = if (duration.isJsonNull) null else {
                if (!duration.isJsonPrimitive || !duration.asJsonPrimitive.isNumber) invalid("durationMinutes")
                duration.asString.toIntOrNull()?.takeIf { it > 0 } ?: invalid("durationMinutes")
            }
            Entry(text("id").also { if (!uuid.matches(it)) invalid("id") },
                text("category").also { key -> if (Category.entries.none { it.key == key }) invalid("category") },
                date("occurredAt"), text("timeZoneID").also { if (it !in knownZones) invalid("timeZoneID") },
                text("note"), minutes, date("createdAt"), date("updatedAt"))
        }
    }

    fun encode(entries: List<Entry>, output: Writer) {
        val rows = JsonArray()
        entries.forEach { e -> rows.add(JsonObject().apply {
            addProperty("id", e.id); addProperty("category", e.category); addProperty("occurredAt", e.occurredAt)
            addProperty("timeZoneID", e.timeZoneID); addProperty("note", e.note); addProperty("durationMinutes", e.durationMinutes)
            addProperty("createdAt", e.createdAt); addProperty("updatedAt", e.updatedAt)
        }) }
        gson.toJson(JsonObject().apply { addProperty("schemaVersion", 1); add("entries", rows) }, output)
    }

    /** Pure preflight: no writer receives a row until all conflicts have been ruled out. */
    fun additions(existing: List<Entry>, incoming: List<Entry>): List<Entry> {
        val seen = existing.associateBy { it.id }.toMutableMap()
        return incoming.filter { row ->
            val old = seen.putIfAbsent(row.id, row)
            if (old != null && old != row) throw BackupError("记录 ${row.id} 内容冲突，未导入任何记录")
            old == null
        }
    }
}
