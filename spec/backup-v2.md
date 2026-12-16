# 训练明细备份 v2

`schemaVersion` 为整数 `2` 的 UTF-8 JSON。根对象、`entries` 和记录的通用必填字段沿用 [v1](backup-v1.md)。无明细导出 v1；含训练明细且无阅读明细导出 v2；含阅读明细导出 [v3](backup-v3.md)。v2 中任何记录出现 `reading` 键（包括 `null`）均拒绝整批，其他未知记录键仍可忽略。只支持 v1 的客户端应拒绝 v2，不要降级并丢弃明细。

| 记录 | 省略 `workout` | `workout` 为训练对象 | `workout: null` |
|---|---|---|---|
| v1（任意类别） | 允许 | 拒绝 | 拒绝 |
| v2 `exercise` | 允许 | 允许 | 拒绝 |
| v2 其他类别 | 允许 | 拒绝 | 拒绝 |

`workout` 是 v1 额外键规则的保留键。v2 可只含普通日记，不要求文件中至少有一个 `workout`。普通记录不从备注推断训练数据。

以下为健身记录的 `workout` 值（对象，不是字符串或 Base64）：

```json
{"sets":[{"exerciseID":"benchPress","reps":8,"weightGrams":40000},{"exerciseID":"pushUp","reps":12,"weightGrams":null}]}
```

- `workout` 只含必填的 `sets` 数组：1 至 1000 组，数组顺序即完成顺序，可重复同一动作。
- 每组只接受 `exerciseID`、`reps` 和可选的 `weightGrams`。`exerciseID` 是区分大小写的字符串：`benchPress`、`squat`、`deadlift`、`overheadPress`、`row`、`pullUp`、`pushUp`。
- `reps` 是 1 至 999 的整数。`weightGrams` 是 0 至 1,000,000 的整数（克）；缺键和 `null` 均为未记录，与 `0` 不同。导出统一写 `null`。
- 对所有整数字段，拒绝布尔值、字符串、小数或指数写法（即使数值等于整数）。缺少必填键、类型错误、未知动作、越界均拒绝整批。

合并仍按 ID 比较通用字段，同时逐组比较动作、次数和可选重量，而不是比较本地编码字节。字段顺序、缩进、未记录重量的两种表示不影响判等；组序、组数或内容变化、明细有无不同均为冲突。文件内与库内重复遵循同一规则；解析或冲突失败不写入任何记录。无法解码的本地训练明细应导致导出失败，而不是静默导出成普通健身记录。
