package org.dingtoudiary.nativeandroid

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.delay
import java.time.LocalDate
import java.time.format.DateTimeFormatter

class MainActivity : ComponentActivity() {
    private val model: DiaryModel by viewModels()
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            MaterialTheme(colorScheme = lightColorScheme(primary = Color(0xff315e51),
                primaryContainer = Color(0xffdaece2), surface = Color(0xfffaf9f5), background = Color(0xfffaf9f5))) {
                DiaryApp(model)
            }
        }
    }
}

@Composable
private fun DiaryApp(model: DiaryModel) {
    val records by model.records.collectAsStateWithLifecycle(initialValue = emptyList())
    val editor by model.editor.collectAsStateWithLifecycle()
    val notice by model.notice.collectAsStateWithLifecycle()
    val busy by model.busy.collectAsStateWithLifecycle()
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var warning by rememberSaveable { mutableStateOf(false) }
    val pageState = rememberSaveableStateHolder()
    val snackbar = remember { SnackbarHostState() }
    LaunchedEffect(notice) { notice?.let { snackbar.showSnackbar(it); model.clearNotice() } }
    val load = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { it?.let(model::importFile) }
    val store = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { it?.let(model::export) }
    BackHandler(editor != null || tab != 0) { if (editor != null) model.close() else tab = 0 }
    Scaffold(snackbarHost = { SnackbarHost(snackbar) }, bottomBar = {
        if (editor == null) NavigationBar {
            listOf("随手记", "回顾", "备份").forEachIndexed { i, title ->
                NavigationBarItem(selected = tab == i, onClick = { tab = i }, icon = { Text(title) }, enabled = !busy)
            }
        }
    }) { padding ->
        Box(Modifier.fillMaxSize().padding(padding).consumeWindowInsets(padding).imePadding().padding(horizontal = 18.dp)) {
            val draft = editor
            if (draft != null) key(draft.id) {
                Editor(draft, model.isNew(), busy, model::close, model::save, model::remove)
            } else when (tab) {
                0 -> Home(records.maxByOrNull { it.updatedAt }, model::start, model::edit)
                1 -> pageState.SaveableStateProvider("review") { Review(records, model::edit) }
                else -> Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    Heading("日记备份", "仅保存在此设备，不会自动同步。")
                    Text("导入会保留现有日记，跳过完全相同的记录。如有冲突，整份文件都不会导入。")
                    Button(onClick = { load.launch(arrayOf("application/json", "text/*", "application/octet-stream")) }, enabled = !busy) { Text("从文件导入") }
                    OutlinedButton(onClick = { warning = true }, enabled = !busy) { Text("导出全部日记") }
                    if (busy) Text("正在处理文件…")
                }
            }
        }
    }
    if (warning) AlertDialog(onDismissRequest = { warning = false }, title = { Text("导出明文备份？") },
        text = { Text("能访问文件的人都能阅读日记。请选择可信的保存位置。") },
        confirmButton = { TextButton(onClick = { warning = false; store.launch("定投日记-${LocalDate.now()}.json") }) { Text("选择位置") } },
        dismissButton = { TextButton(onClick = { warning = false }) { Text("取消") } })
}

@Composable
private fun Heading(title: String, caption: String) {
    Column(Modifier.padding(top = 18.dp, bottom = 8.dp)) {
        Text(title, style = MaterialTheme.typography.headlineMedium)
        Text(caption, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun Home(recent: Entry?, start: (Category) -> Unit, edit: (Entry) -> Unit) {
    BoxWithConstraints(Modifier.fillMaxSize()) {
        Column(Modifier.verticalScroll(rememberScrollState()).heightIn(min = maxHeight).fillMaxWidth(),
            verticalArrangement = Arrangement.SpaceBetween) {
            Column {
                Heading("定投日记", "一件小事，留下一笔。仅保存在此设备。")
                if (recent != null) {
                    Text("最近保存", Modifier.padding(top = 14.dp), style = MaterialTheme.typography.labelLarge)
                    EntryRow(recent, edit)
                }
            }
            Column(Modifier.padding(vertical = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("刚做了什么？", style = MaterialTheme.typography.titleLarge)
                Category.entries.chunked(2).forEach { pair -> Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    pair.forEach { c -> FilledTonalButton(onClick = { start(c) }, modifier = Modifier.weight(1f).heightIn(min = 54.dp)) { Text(c.title) } }
                } }
            }
        }
    }
}

@Composable
private fun EntryRow(entry: Entry, edit: (Entry) -> Unit) {
    val time = entry.localTime().format(DateTimeFormatter.ofPattern("MM-dd HH:mm"))
    ListItem(modifier = Modifier.clickable { edit(entry) }, headlineContent = { Text(Category.of(entry.category).title) },
        overlineContent = { Text(time + (entry.durationMinutes?.let { " · $it 分钟" } ?: "")) },
        supportingContent = if (entry.note.isEmpty()) null else { { Text(entry.note, maxLines = 3, overflow = TextOverflow.Ellipsis) } })
}

@Composable
private fun Review(records: List<Entry>, edit: (Entry) -> Unit) {
    var category by rememberSaveable { mutableStateOf<String?>(null) }
    var weekOnly by rememberSaveable { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    val today by produceState(LocalDate.now()) { while (true) { value = LocalDate.now(); delay(30_000) } }
    val week = remember(records, today) { timeline(records, null, today).values.flatten().groupingBy { it.category }.eachCount() }
    val groups = remember(records, category, weekOnly, today) { timeline(records, category, if (weekOnly) today else null) }
    LazyColumn(verticalArrangement = Arrangement.spacedBy(4.dp), contentPadding = PaddingValues(bottom = 12.dp)) {
        item {
            Heading("本周小结", "${weekStart(today)} 起 · 点类别查看本周原文")
            Category.entries.chunked(2).forEach { pair -> Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                pair.forEach { c -> OutlinedButton(onClick = { weekOnly = true; category = c.key }, modifier = Modifier.weight(1f)) {
                    Text("${c.title} ${week[c.key] ?: 0} 条")
                } }
            } }
            Text("日记时间线", Modifier.padding(top = 14.dp), style = MaterialTheme.typography.titleLarge)
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                FilterChip(selected = weekOnly, onClick = { weekOnly = !weekOnly }, label = { Text(if (weekOnly) "仅本周" else "全部日期") })
                Box {
                    FilterChip(selected = category != null, onClick = { menu = true }, label = { Text(category?.let { Category.of(it).title } ?: "全部类别") })
                    DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                        DropdownMenuItem(text = { Text("全部类别") }, onClick = { category = null; menu = false })
                        Category.entries.forEach { c -> DropdownMenuItem(text = { Text(c.title) }, onClick = { category = c.key; menu = false }) }
                    }
                }
            }
        }
        if (groups.isEmpty()) item { Text("还没有符合条件的日记。") }
        groups.forEach { (date, rows) ->
            item(key = date.toString()) { Text(date.toString(), Modifier.padding(top = 8.dp), style = MaterialTheme.typography.labelLarge) }
            items(rows, key = { it.id }) { EntryRow(it, edit) }
        }
    }
}
