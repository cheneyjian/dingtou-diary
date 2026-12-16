# 阅读明细备份 v3

UTF-8 JSON 对象：`{"schemaVersion":3,"entries":[...]}`。版本为整数。通用字段、时间格式和事务合并沿用 [v1](backup-v1.md)，`workout` 完整沿用 [v2](backup-v2.md)，仍只允许在 `exercise` 记录上出现。v3 仅新增记录级可选键 `reading`，不增加书表或轮次表。

- 仅 `category` 为 `reading` 的记录可带 `reading`，出现时必须是对象，不能为 `null`。省略表示普通读书日记，不从备注推断明细。普通、训练、阅读记录可以混合，读取 v3 不要求至少一条阅读明细。根对象和记录上其他未知键仍可忽略。
- v1 和 v2 中任一记录出现 `reading`（包括 `null`）均拒绝整批。只支持旧版本的客户端必须整批拒绝 v3。
- 导出按整份数据选版本：有阅读明细用 v3，否则有训练明细用 v2，其余（含空库）用 v1。无法解码的本地明细不能静默丢弃或降级导出。

## 阅读明细

`reading` 必须恰好包含以下六个键，不接受额外键。

| 键 | 约束 |
|---|---|
| `bookID` | 与 v1 `id` 同格式的小写连字符 UUID 字符串 |
| `title` | 书名字符串，无首尾空白且非空 |
| `roundID` | 本轮阅读的小写连字符 UUID 字符串 |
| `roundStartedAt` | 本轮开始时刻，v1 UTC 公历字符串 `YYYY-MM-DDTHH:mm:ss.SSSZ`，固定三位毫秒 |
| `position` | `null`（未记录）或下述进度对象；不能缺键 |
| `finished` | JSON 布尔值 `true` 或 `false`，不接受数字或字符串 |

进度对象必须恰好包含 `unit` 和 `value` 两个字符串键值对。单位区分大小写，值按下表校验。

| `unit` | `value` |
|---|---|
| `page` | `1` 至 `2147483647` 的规范十进制整数字符串，例如 `"42"` |
| `percent` | `0` 至 `100` 的规范十进制整数字符串，例如 `"0"`、`"100"` |
| `chapter` | 无首尾空白且非空的章节字符串，例如 `"第三章"` |

规范十进制仅用 ASCII 数字，不接受前导零（单独的 `"0"` 除外）、符号、空白、小数、指数或百分号。不得把 JSON 数字转为字符串。书名和章节在写入前去除首尾空白，导入时拒绝非规范值。

## 判等与整批校验

同一 `bookID` 必须对应同一 `title`；同一 `roundID` 必须对应同一 `bookID` 和 `roundStartedAt`。同书可以有多轮，同轮可以有不同进度和完成状态。先检查文件内部，再与库内记录一起检查，不能只比较相同记录 ID 的行。

同一记录 `id` 除比较 v2 的全部内容外，还比较 `reading` 的有无及所有字段值（含进度单位和值），不比较 JSON 键顺序。完全一致跳过，内容不同即冲突。格式错误、书或轮次不一致、记录冲突均拒绝整批，原库不变。

## 共享样例

- [v3-mixed-entries.json](fixtures/v3-mixed-entries.json)：按记录 ID 升序，含普通读书日记、三组训练和同书同轮的两次阅读。
- [v3-invalid-reading.json](fixtures/v3-invalid-reading.json)：仅将混合样例末条的百分比改为 `"101"`，前三条也不得写入。
- [v1-forbidden-reading.json](fixtures/v1-forbidden-reading.json)、[v2-forbidden-reading.json](fixtures/v2-forbidden-reading.json)：普通日记之后出现合法的阅读明细，因版本不允许而整批拒绝。
