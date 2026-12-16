package org.dingtoudiary.nativeandroid

import android.app.Application
import android.net.Uri
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.*
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException
import java.io.InputStreamReader

class DiaryModel(app: Application) : AndroidViewModel(app) {
    private val dao = DiaryDb.open(app).diary()
    private val resolver = app.contentResolver
    val records = dao.observe()
    private val _editor = MutableStateFlow<Entry?>(null)
    val editor = _editor.asStateFlow()
    private var creating = false
    private val _busy = MutableStateFlow(false)
    val busy = _busy.asStateFlow()
    private val _notice = MutableStateFlow<String?>(null)
    val notice = _notice.asStateFlow()
    fun clearNotice() { _notice.value = null }
    fun start(category: Category) { creating = true; _editor.value = Entry.new(category) }
    fun edit(entry: Entry) { creating = false; _editor.value = entry }
    fun close() { if (!_busy.value) _editor.value = null }

    private fun perform(action: suspend () -> String) {
        if (_busy.value) return
        _busy.value = true
        viewModelScope.launch {
            try { _notice.value = action() }
            catch (e: CancellationException) { throw e }
            catch (e: Exception) { _notice.value = e.localizedMessage ?: "操作失败，请重试" }
            finally { _busy.value = false }
        }
    }

    fun save(entry: Entry) = perform {
        if (creating) dao.insert(listOf(entry)) else check(dao.update(entry) == 1) { "找不到这条记录" }
        _editor.value = null
        "已保存"
    }
    fun remove(entry: Entry) = perform {
        check(dao.delete(entry) == 1) { "找不到这条记录" }
        _editor.value = null
        "已删除"
    }
    fun isNew() = creating
    fun importFile(uri: Uri) = perform {
        withContext(Dispatchers.IO) {
            val rows = resolver.openInputStream(uri)?.use { stream ->
                InputStreamReader(stream, Charsets.UTF_8.newDecoder()).buffered().use(Backup::decode)
            } ?: throw IOException("无法读取所选文件")
            val n = dao.merge(rows)
            "导入 $n 条，跳过 ${rows.size - n} 条重复记录"
        }
    }
    fun export(uri: Uri) = perform {
        withContext(Dispatchers.IO) {
            val rows = dao.snapshot()
            val stream = resolver.openOutputStream(uri, "wt") ?: throw IOException("无法写入所选位置")
            stream.writer(Charsets.UTF_8).buffered().use { Backup.encode(rows, it) }
            "已导出 ${rows.size} 条记录"
        }
    }
}
