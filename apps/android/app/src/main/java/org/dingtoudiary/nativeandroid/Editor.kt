package org.dingtoudiary.nativeandroid

import android.app.DatePickerDialog
import android.app.TimePickerDialog
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import java.time.*
import java.time.format.DateTimeFormatter

@Composable
fun Editor(original: Entry, isNew: Boolean, busy: Boolean, close: () -> Unit, save: (Entry) -> Unit, delete: (Entry) -> Unit) {
    val context = LocalContext.current
    val initial = remember(original) { original.localTime() }
    var category by rememberSaveable { mutableStateOf(original.category) }
    var note by rememberSaveable { mutableStateOf(original.note) }
    var minutes by rememberSaveable { mutableStateOf(original.durationMinutes?.toString().orEmpty()) }
    var date by rememberSaveable { mutableStateOf(initial.toLocalDate().toString()) }
    var hour by rememberSaveable { mutableIntStateOf(initial.hour) }
    var minute by rememberSaveable { mutableIntStateOf(initial.minute) }
    var zone by rememberSaveable { mutableStateOf(original.timeZoneID) }
    var advanced by rememberSaveable { mutableStateOf(false) }
    var confirmDelete by rememberSaveable { mutableStateOf(false) }
    var error by rememberSaveable { mutableStateOf<String?>(null) }
    var chooseCategory by remember { mutableStateOf(false) }
    val c = Category.of(category)

    Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(if (isNew) "记一笔" else "编辑日记", Modifier.padding(top = 16.dp), style = MaterialTheme.typography.headlineMedium)
            Box {
                OutlinedButton(onClick = { chooseCategory = true }) { Text("类别：${c.title}") }
                DropdownMenu(expanded = chooseCategory, onDismissRequest = { chooseCategory = false }) {
                    Category.entries.forEach { option -> DropdownMenuItem(text = { Text(option.title) }, onClick = { category = option.key; chooseCategory = false }) }
                }
            }
            OutlinedTextField(note, { note = it }, Modifier.fillMaxWidth(), minLines = 2, label = { Text("原文（选填）") }, placeholder = { Text(c.prompt) })
            OutlinedTextField(minutes, { minutes = it }, Modifier.fillMaxWidth(), singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), label = { Text("时长（分钟，选填）") })
            val clock = LocalTime.of(hour, minute).format(DateTimeFormatter.ofPattern("HH:mm"))
            Text("发生于 $date $clock\n$zone", style = MaterialTheme.typography.bodyMedium)
            TextButton(onClick = { advanced = !advanced }) { Text(if (advanced) "收起时间设置" else "补记 / 修改发生时间") }
            if (advanced) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = {
                        val day = LocalDate.parse(date)
                        DatePickerDialog(context, { _, y, m, d -> date = LocalDate.of(y, m + 1, d).toString() }, day.year, day.monthValue - 1, day.dayOfMonth).show()
                    }) { Text("选日期") }
                    OutlinedButton(onClick = { TimePickerDialog(context, { _, h, m -> hour = h; minute = m }, hour, minute, true).show() }) { Text("选时间") }
                }
                OutlinedTextField(zone, { zone = it }, Modifier.fillMaxWidth(), singleLine = true, label = { Text("发生地时区，例如 Asia/Shanghai") })
            }
            if (!isNew) TextButton(onClick = { confirmDelete = true }, enabled = !busy) { Text("删除记录", color = MaterialTheme.colorScheme.error) }
        }
        error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        Row(Modifier.fillMaxWidth().padding(bottom = 8.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            OutlinedButton(onClick = close, enabled = !busy) { Text("取消") }
            Button(modifier = Modifier.weight(1f), enabled = !busy, onClick = {
                val duration = minutes.toIntOrNull()
                if (minutes.isNotEmpty() && (duration == null || duration < 1)) { error = "时长请填 1 至 2147483647 之间的整数，或留空。"; return@Button }
                if (zone !in knownZones) { error = "请输入有效的发生地时区。"; return@Button }
                val sameTime = date == initial.toLocalDate().toString() && hour == initial.hour && minute == initial.minute
                val time = if (sameTime) initial.toLocalTime() else LocalTime.of(hour, minute)
                val local = LocalDate.parse(date).atTime(time)
                val offsets = ZoneId.of(zone).rules.getValidOffsets(local)
                if (offsets.isEmpty()) { error = "该当地时间因夏令时调整不存在，请重新选择。"; return@Button }
                val occurred = timestamp(local.toInstant(initial.offset.takeIf { it in offsets } ?: offsets.first()))
                val updated = original.copy(category = category, note = note, durationMinutes = duration, occurredAt = occurred, timeZoneID = zone)
                save(if (!isNew && updated == original) original else updated.copy(updatedAt = timestamp()))
            }) { Text(if (busy) "保存中…" else "保存") }
        }
    }
    if (confirmDelete) AlertDialog(onDismissRequest = { confirmDelete = false }, title = { Text("删除这条日记？") }, text = { Text("无法撤销此操作。") },
        confirmButton = { TextButton(onClick = { confirmDelete = false; delete(original) }) { Text("删除") } },
        dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text("取消") } })
}
