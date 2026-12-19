# 简账 JianZhang

**iOS 原生应用 · v1.1（Build 2）**

[作品集总览](../../README.md) · [构建与测试说明](04_App/README.md)

## 产品定位

希望让日常记账回归快速记录和查看收支的核心价值，减少广告、复杂功能以及不必要的登录或云同步步骤带来的干扰。定位为个人使用的轻量离线账本，不涉及资产管理、多人共享和商业化功能。

## 核心能力

- **记账**：新增、编辑、删除和搜索收支记录，自定义分类；删除后短时间内支持撤销。
- **统计**：按日、周、月、年或自定义时间范围统计，呈现收支与分类分布。
- **数据管理**：本地 SQLite 存储、Excel 兼容的 CSV 导出，以及 JSON 备份与覆盖恢复。
- **版本迭代**：v1.1 增加账单首次提交时间；编辑时保留原值，为旧数据与旧备份提供兼容处理。

## 界面展示

下列图片均来自模拟器的虚构测试账本，而非个人财务记录。

| 账单页（重启后） | 长列表回归 | 编辑账单（v1.1） |
| :---: | :---: | :---: |
| <img src="05_Test/Evidence/iphone17-relaunch.png" width="210" alt="账单页，虚构测试数据"> | <img src="05_Test/Evidence/iphone17-oldest-entry.png" width="210" alt="长列表，虚构测试数据"> | <img src="05_Test/Evidence/iphone17-v1.1-submission-time.png" width="210" alt="编辑账单及提交时间，虚构测试数据"> |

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
| 体验设计 | [用户流程](02_Design/UserFlow_v1.0.md) · [UI 规格](02_Design/UI_Specification_v1.0.md) |
| 技术设计 | [技术架构](03_Architecture/TechnicalDesign_v1.0.md) · [数据模型](03_Architecture/DataModel_v1.0.md) · [提交时间迁移](03_Architecture/SubmissionTime_v1.1.md) |
| 研发实现 | [正式 Xcode 工程](04_App/) · [LedgerCore](04_App/LedgerCore/) |
| 测试验收 | [测试计划](05_Test/TestPlan_v1.0.md) · [v1.0 验证](05_Test/Verification_v1.0.md) · [v1.1 验证](05_Test/Verification_v1.1.md) |

## 运行与验证

1. 在 Mac 的 Xcode 中打开 `04_App/JianZhang.xcodeproj`。
2. 选择 `JianZhang` scheme 与 iPhone 17（iOS 26）模拟器，按 `⌘R` 运行。
3. 可用 `swift test --package-path 04_App/LedgerCore` 执行核心模块测试。在 Xcode 内按 `⌘U` 执行 UI 测试。

如需真机安装，请设置自己的签名团队以及唯一 Bundle Identifier；公开版工程采用示例标识，不包含个人签名信息。

**验证基线（2026-12-17）**：8 组核心测试、3 条模拟器 UI 自动化测试通过；无签名真机 SDK Release 构建成功。v1.1 的真机完整业务链路仍待增量验收。详见 [验证记录](05_Test/Verification_v1.1.md)。

> 本目录仅包含正式工程、产品设计、技术文档与测试证据，不包含历史原型、安装包或真实账本。它不是已上架的 App Store 产品。
