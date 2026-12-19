# 简账｜数据模型 v1.0

状态为设计稿。数据库和 JSON 备份的初始版本均为 1，各自演进。实现方式见[技术设计 v1.0](TechnicalDesign_v1.0.md)。

## 1. 账单

| 逻辑字段 | SQLite 列 | 格式和规则 |
| --- | --- | --- |
| `id` | `id` | UUID，规范化为小写字符串。创建后稳定 |
| `kind` | `kind` | `income` 或 `expense` |
| `amountMinor` | `amount_minor` | 正整数，单位为人民币分。`¥12.50` 保存为 `1250` |
| `date` | `entry_date` | 公历 `YYYY-MM-DD`，严格检查是否真实存在，例如拒绝 `2026-02-30` |
| `categoryId` | `category_id` | 对应同一收支类型的分类 ID |
| `note` | `note` | 可选字符串，空备注保存为 `NULL` |

金额输入接受正金额和至多两位小数，按十进制文本换算，超过两位提示修正。写入、导入都检查单笔及同一收支方向的总额是否在整数分的可表示范围内。日期仅保存年月日。设备时区影响当前日期的选择，已有账单日期始终按保存的日期统计。列表按日期倒序，同日用 ID 稳定排序，新增后按 ID 定位。

## 2. 分类

| 逻辑字段 | SQLite 列 | 格式和规则 |
| --- | --- | --- |
| `id` | `id` | UUID，规范化为小写字符串。新建同名分类时分配新 ID |
| `kind` | `kind` | `income` 或 `expense`，创建后固定 |
| `name` | `name` | 去除首尾空白并进行 Unicode NFC 规范化，规范化后须有内容。同一收支类型的在用分类避免重名 |
| `isArchived` | `is_archived` | 逻辑布尔值，SQLite 用 `0` 或 `1` |

- 首次创建账本植入默认支出分类「正餐、零食、交通、购物、娱乐、居住、医疗、学习、人情、其他」和默认收入分类「工资、奖学金、助学金、红包、其他收入」。账本创建标记随数据库版本持久化，恢复空账本或删除所有分类后仍尊重账本现状。
- 在用分类重命名后，关联历史账单显示新名称。删除分类时，将其归档，并以归档行的名称作为历史名称快照。历史账单继续引用原分类 ID，重建同名分类生成独立 ID。汇总按 ID 分组，筛选和分类汇总为归档项标注「已删除」。
- 在用分类按中文本地化名称排序，以 ID 处理同序情况。分类归档只影响新增或改选时的可选范围，已有账单、统计和导出照常使用原分类。

## 3. 数据库约束

数据库打开时启用 `PRAGMA foreign_keys = ON`。`PRAGMA user_version` 记录数据库结构版本。初始化和迁移分别使用事务提交。下列是 v1 表、索引和外键的定义，UUID 规范、真实日历日期及金额输入规则由应用层校验。

```sql
CREATE TABLE categories (
    id TEXT NOT NULL PRIMARY KEY,
    kind TEXT NOT NULL CHECK (kind IN ('income', 'expense')),
    name TEXT NOT NULL CHECK (length(name) > 0),
    is_archived INTEGER NOT NULL CHECK (is_archived IN (0, 1)),
    UNIQUE (id, kind)
);

CREATE UNIQUE INDEX categories_active_name
    ON categories (kind, name) WHERE is_archived = 0;

CREATE TABLE entries (
    id TEXT NOT NULL PRIMARY KEY,
    kind TEXT NOT NULL CHECK (kind IN ('income', 'expense')),
    amount_minor INTEGER NOT NULL CHECK (typeof(amount_minor) = 'integer' AND amount_minor > 0),
    entry_date TEXT NOT NULL CHECK (length(entry_date) = 10),
    category_id TEXT NOT NULL,
    note TEXT,
    FOREIGN KEY (category_id, kind) REFERENCES categories (id, kind) ON DELETE RESTRICT
);

CREATE INDEX entries_date ON entries (entry_date DESC, id ASC);
CREATE INDEX entries_category_date ON entries (category_id, entry_date DESC, id ASC);
```

复合外键约束账单类别与分类类型一致。部分唯一索引约束在用分类名称，允许归档分类保有同名记录。参见 [SQLite 外键](https://sqlite.org/foreignkeys.html)和[部分索引](https://www.sqlite.org/partialindex.html)。

## 4. JSON 备份版本 1

备份使用 UTF-8 编码。字段名使用下表中的大小写。

| 字段 | 规则 |
| --- | --- |
| `format` | 固定字符串 `jianzhang-ledger` |
| `schemaVersion` | 正整数，当前为 `1` |
| `exportedAt` | ISO 8601 UTC 导出时间，用于恢复预览 |
| `currency` | 固定字符串 `CNY` |
| `entryCount` 和 `categoryCount` | 对应数组长度，允许为 0 |
| `categories` | 全量分类，包含归档记录 |
| `entries` | 已提交的全量账单。`amountMinor` 序列化为十进制整数字符串以保留整数精度。`note` 可为空 |
| `settings` | v1 使用空对象 `{}`，为未来随账本恢复的设置预留位置 |

一份包含一笔历史支出的最小非空示例。

```json
{
  "format": "jianzhang-ledger",
  "schemaVersion": 1,
  "exportedAt": "2026-12-14T09:30:00Z",
  "currency": "CNY",
  "entryCount": 1,
  "categoryCount": 1,
  "categories": [
    {
      "id": "0cf5129b-2e00-4e60-b226-e918826e15af",
      "kind": "expense",
      "name": "正餐",
      "isArchived": true
    }
  ],
  "entries": [
    {
      "id": "ff4c5eb2-9f80-4502-aa68-1104d09241df",
      "kind": "expense",
      "amountMinor": "1250",
      "date": "2026-12-14",
      "categoryId": "0cf5129b-2e00-4e60-b226-e918826e15af",
      "note": "午餐"
    }
  ],
  "settings": {}
}
```

导入验证必需字段、格式标识、币种、版本、UTC 时间和数组数量。检查账单 ID 和分类 ID 各自唯一，账单金额、日期合法，且每笔账单引用的分类存在并且类型匹配。在用分类的名称经规范化后按类型验证唯一。合法空备份在预览明确显示 0 条账单，仍按已确认的覆盖流程处理。

未来增加版本时，根据 `schemaVersion` 选择相应解析器，在内存中迁移后按当前规则验证。遇到当前 App 无法读取的新版本，提示用户使用支持此备份版本的 App 后再恢复。CSV 的对外列定义见[技术设计](TechnicalDesign_v1.0.md#4-文件导出与备份)。
