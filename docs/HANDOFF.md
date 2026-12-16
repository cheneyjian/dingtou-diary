# 定投日记 · 开发交接｜2026-12-14

**接手位置：Apple P5.1 已通过模拟器验收。P6「写给自己的回应」是建议，尚未确认开发，未实现。** 本次交接没有待续的测试进程。先读 [PROGRESS.md](PROGRESS.md) 获取最新状态；本文是交接时的快照。项目根目录不是 Git 仓库，没有可引用的提交或分支。

## 先体验现有功能

打开 `apps/apple/DingtouDiary.xcodeproj`，选择 `Diary` scheme。首页 → 回顾 → 近 30 天或近 90 天 → 展开「自我观察」→ 点片段查看原文。**只有当前范围和类别有合适的记录时才有入口**。在隔离测试库里写一条有备注的「陪家人」日记即可快速验证；空白快记不会自动生成一段感想。

- P5.1 在本机按规则取样，不上传、改写或另存日记。优先同书同轮、不同日期的两段笔记，其次单笔记，再考虑位置与间隔。只有页码不能推断阅读量，14 天没有新记录不等于没有阅读。
- 同一动作在不同天才对照首组，未填重量不等于零。生活类先展示具体片段；同类覆盖至少三个自然周时才考虑节奏，空快记只留一个原文入口。每条观察都可回到来源。
- 保持五类两步快记。专业明细按需填写，`Entry.note` 只存原文，摘要在展示时生成。切换类别、改删记录后重新计算，不缓存历史结论。

## 从哪里改

以下路径相对 `apps/apple/Diary/`：

| 入口 | 职责 |
|---|---|
| `Review.swift` → `Review.report` | 按发生地自然日分组，设备今天决定范围；筛选后的时间线和观察共用数据。 |
| `Reflections.swift` → `Review.Reflections.include/make` | 取样、分类提问、优先级；`Reflection.Source.id` 是日记 ID，`Reflection.id` **只是主题标识**，不是可持久化的观察 ID。 |
| `JournalView.swift` → `ReflectionSection`、`openEntry`、`EntryDetail` | 展开、打开原文、编辑和删除。 |
| `Storage.swift`、`DiaryApp.swift` | `Entry`、`DiaryStore`、`commitDiaryChanges`、备份预检、容器及隔离测试库。 |
| `ReadingLog.swift`、`WorkoutLog.swift` | 书籍与轮次、训练明细及草稿；不从备注解析数据。 |

## 下一步与待决事项

1. 先在真机验证中文输入法、大字号、VoiceOver、点回原文及返回体验；Mac 实际交互和跨设备文件互导尚未完成。参见 [移动端验收](MOBILE-QA.md)。
2. 如果用户决定推进 P6，先确定：回应是否保存当时的问题文本；关联多条来源时，来源改删或筛选变化后如何显示；回应是否参与统计；如何备份、合并及兼容旧端。建议回应独立保存、可选填写，不覆盖原文，不默认复制被删除的私人内容。不要直接使用主题字符串作为关联键。
3. Apple 按内容选版本：[v1](../spec/backup-v1.md) 普通日记、[v2](../spec/backup-v2.md) 含训练无阅读明细、[v3](../spec/backup-v3.md) 含阅读明细，可混合训练。Flutter 和 Android 原生只支持 v1。改契约前按 [贡献说明](../CONTRIBUTING.md) 讨论兼容性并同步三端测试和共享样例，不能静默丢弃明细。

## 验证基线与复跑

P5.1 最终在独立 iPhone 16e 模拟器（iOS 26.3.1，辅助字号）同一构建**整轮 62/62**：45 单测、17 界面，0 跳过。此前共享构建产物缺失、旋转超时及输入焦点失败，最终未放宽断言。P5 的 Mac 无签名构建和 P2 的 Flutter 31/31、Android JVM 8/8 是历史结果，不代表 P5.1 三端均已复验。

从项目根目录运行。先检查磁盘余量并选择空闲的专用模拟器；上次临时设备已删除，不复用旧 UUID。不要清理其他会话的进程或模拟器。

```sh
df -h .
xcrun simctl list devices available
# 将下方占位值换成实际设备 UUID
DEVICE_ID='替换为专用模拟器 UUID'
RUN=$(mktemp -d /tmp/diary-review.XXXXXX)
xcodebuild test -project apps/apple/DingtouDiary.xcodeproj -scheme Diary \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" -parallel-testing-enabled NO \
  -derivedDataPath "$RUN/derived" -resultBundlePath "$RUN/all.xcresult"
xcrun xcresulttool get test-results summary --path "$RUN/all.xcresult"
```

只跑观察专项时，给 `xcodebuild test` 增加 `-only-testing:DiaryTests/ReviewTests` 和 `-only-testing:DiaryUITests/DiaryUITests/testReflectionOpensOriginalAndDisappearsWhenDeleted`。每次使用新的结果路径。界面测试使用 `-ui-test-store` 隔离库；不用个人日记做导入、删除或迁移实验。

新增 Swift 文件或共享样例时用 `xcodegen generate -s apps/apple/project.yml` 更新工程并核对差异。每个阶段更新 `docs/PROGRESS.md`，保留目标、验收、已完成和下一步，限 40 行。
