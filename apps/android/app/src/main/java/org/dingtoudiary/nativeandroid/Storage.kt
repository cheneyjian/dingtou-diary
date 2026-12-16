package org.dingtoudiary.nativeandroid

import android.content.Context
import androidx.room.*
import kotlinx.coroutines.flow.Flow

@Dao
interface DiaryDao {
    @Query("SELECT * FROM entries ORDER BY occurredAt DESC, id") fun observe(): Flow<List<Entry>>
    @Query("SELECT * FROM entries ORDER BY occurredAt DESC, id") suspend fun snapshot(): List<Entry>
    @Insert suspend fun insert(entries: List<Entry>)
    @Update suspend fun update(entry: Entry): Int
    @Delete suspend fun delete(entry: Entry): Int

    @Transaction
    suspend fun merge(incoming: List<Entry>): Int {
        val additions = Backup.additions(snapshot(), incoming)
        insert(additions)
        return additions.size
    }
}

@Database(entities = [Entry::class], version = 1, exportSchema = false)
abstract class DiaryDb : RoomDatabase() {
    abstract fun diary(): DiaryDao
    companion object {
        @Volatile private var instance: DiaryDb? = null
        fun open(context: Context) = instance ?: synchronized(this) {
            instance ?: Room.databaseBuilder(context.applicationContext, DiaryDb::class.java, "diary.db").build().also { instance = it }
        }
    }
}
