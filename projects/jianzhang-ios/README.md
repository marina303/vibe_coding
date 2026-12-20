# 简账 JianZhang

**iOS 原生应用 · v1.1（Build 8） · 更新于 2026-12-20**

[作品集总览](../../README.md) · [构建与测试说明](04_App/README.md)

## 产品定位

希望让日常记账回归快速记录和查看收支的核心价值，减少广告、复杂功能以及不必要的登录或云同步步骤带来的干扰。定位为个人使用的轻量离线账本，不涉及资产管理、多人共享和商业化功能。

## 核心能力

- **快速记账**：在首页直接记一笔，支持新增、编辑、备注搜索及自定义分类；首页默认展示支出，可以切换收入明细，切换不影响整月收支汇总。
- **高效查找与纠错**：分类筛选随收支类型切换；同日明细优先展示最新提交的账单。左滑后点击删除，或在编辑页直接删除，5 秒内可撤销，避免误删。
- **收支分析**：按日、周、月、年或自定义日期查看收支与结余、分类占比和时间趋势。收入使用绿色、支出使用红色，同时保留正负号。
- **本地数据管理**：SQLite 离线存储、Excel 兼容的 CSV 导出、JSON 备份与覆盖恢复；不需要登录或云同步。

## v1.1 迭代｜从能用到更好用

| 版本 | 产品改进 | 设计取舍 |
| :--- | :--- | :--- |
| Build 2 | 增加首次提交时间 | 账单日期与记录时间分离，兼容旧账单及旧备份 |
| Build 3 | 左滑删除、编辑页直接删除与撤销 | 减少操作步骤，长滑不能直接删除；保留 5 秒撤销 |
| Build 4 | 收入 / 支出明细切换 | 冷启动默认支出；新增或改类型后定位对应明细，整月汇总保持不变 |
| Build 5–6 | 视觉统一及收支颜色反馈迭代 | 连续白底、20 pt 对齐、原生列表和导航；依据反馈保留红绿金额及趋势辨识 |
| Build 7–8 | 个人使用版桌面图标适配与居中优化 | 仅调整图标；业务逻辑不变，公开版暂不包含第三方图标素材 |

[完整版本变更记录](01_Product/ChangeLog_v1.1.md) · [视觉改版设计及反馈](02_Design/Visual_Refresh_v1.1_Draft.md)

## 界面展示

以下为 iPhone 17 模拟器的虚构测试账本。Build 6 是目前最新的业务界面截图；Build 7–8 仅迭代个人使用版桌面图标。

| 支出明细 | 收入明细 | 编辑账单 |
| :---: | :---: | :---: |
| <img src="05_Test/Evidence/iphone17-v1.1-build6-ledger.png" width="210" alt="支出明细及本月汇总"> | <img src="05_Test/Evidence/iphone17-v1.1-build6-income.png" width="210" alt="收入明细及本月汇总"> | <img src="05_Test/Evidence/iphone17-v1.1-build6-editor.png" width="210" alt="编辑账单、提交时间及删除入口"> |

| 周期统计与分类占比 | 收支时间趋势 | 数据 / 设置（Build 5） |
| :---: | :---: | :---: |
| <img src="05_Test/Evidence/iphone17-v1.1-build6-statistics.png" width="210" alt="统计总额与分类占比"> | <img src="05_Test/Evidence/iphone17-v1.1-build6-trend.png" width="210" alt="收支与结余的时间趋势"> | <img src="05_Test/Evidence/iphone17-v1.1-build5-settings.png" width="210" alt="分类、导出及本地备份入口"> |

早期交互及改版前后对照见 [历次验证记录](05_Test/Verification_v1.1.md)。

## 技术架构

SwiftUI 构建 iOS 界面；应用使用内置 Swift Package `LedgerCore`，管理 SQLite 持久化、金额与日期规则、分类、统计及备份文件格式。金额以整数分存储，覆盖恢复使用数据库事务保护原账本。

```text
JianZhang（SwiftUI 页面） → LedgerCore（业务规则） → SQLite（本地账本）
                              └── CSV / JSON 文件管理
```

## 产品研发文档

| 阶段 | 内容 |
| :--- | :--- |
| 需求分析 | [需求澄清工作表](01_Product/需求澄清工作表_v0.1.md) · [PRD v1.0](01_Product/PRD_v1.0.md) · [v1.1 变更记录](01_Product/ChangeLog_v1.1.md) |
| 体验设计 | [用户流程](02_Design/UserFlow_v1.0.md) · [UI 规格](02_Design/UI_Specification_v1.0.md) · [视觉改版记录 v1.1](02_Design/Visual_Refresh_v1.1_Draft.md) |
| 技术设计 | [技术架构](03_Architecture/TechnicalDesign_v1.0.md) · [数据模型](03_Architecture/DataModel_v1.0.md) · [提交时间迁移](03_Architecture/SubmissionTime_v1.1.md) |
| 研发实现 | [正式 Xcode 工程](04_App/) · [LedgerCore](04_App/LedgerCore/) |
| 测试验收 | [测试计划](05_Test/TestPlan_v1.0.md) · [v1.0 验证](05_Test/Verification_v1.0.md) · [v1.1 验证](05_Test/Verification_v1.1.md) |

## 运行与验证

1. 在 Mac 的 Xcode 中打开 `04_App/JianZhang.xcodeproj`。
2. 选择 `JianZhang` scheme 与 iPhone 17（iOS 26）模拟器，按 `⌘R` 运行。
3. 可用 `swift test --package-path 04_App/LedgerCore` 执行核心模块测试。在 Xcode 内按 `⌘U` 执行 UI 测试。

如需真机安装，请设置自己的签名团队以及唯一 Bundle Identifier；公开版工程采用示例标识，不包含个人签名信息。

**验证进度**：Build 5 全量回归（9 组核心测试、6 条模拟器 UI 测试）通过；Build 6 跨页面视觉复验通过；Build 7–8 个人使用版无签名真机 SDK Release 编译及图标产物检查通过。公开工程同步时核心测试 9/9 与无签名 Simulator 构建复验通过；未重新执行 UI 自动化。v1.1 完整真机增量验收仍待完成。详见 [验证记录](05_Test/Verification_v1.1.md)。

> 本目录为公开作品集版本，包含正式业务工程、产品设计、技术文档与虚构测试证据。为保护隐私及第三方素材权利，不包含真实账本、个人签名、历史原型、安装包或个人使用版的定制图标。它不是已上架的 App Store 产品。
