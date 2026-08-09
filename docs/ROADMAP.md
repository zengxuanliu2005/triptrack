# TripTrack 产品路线图

## 文档职责

本文件只定义 Iteration 1、Iteration 1.5 与 Iteration 2 的能力归属、先后关系和版本门槛。稳定产品行为以 `docs/PRODUCT_SPEC.md` 为准；Iteration 1 的执行顺序以 `docs/PLAN_ITERATION_1.md` 为准；本文件不定义详细 API、数据库 schema、测试代码或 session 级步骤。

## 总体依赖

```text
Iteration 1 完成、review、冻结
                ↓
Iteration 1.5 正式规划与产品化
                ↓
Iteration 2 增强能力
```

Iteration 1.5 当前只有高层方向，不是实施阶段。Iteration 2 不得被提前用于补偿 Iteration 1 未完成的核心闭环。

## Iteration 1：私人旅行规划闭环

Iteration 1 的目标是交付一个可在手机和私网 VM 上实际使用、可持久化和可恢复的单用户旅行规划与现场执行闭环，包括：

- Category-first、manual-first 的结构化事项创建。
- `TripEvent` canonical entity 与单日/多日 `ItineraryItem` projections。
- AMap 地点搜索、选择和本地 Place 复用，以及与 Event transaction 原子保存的完整 Manual Place 兜底。
- 按日时间线、任意插入、稳定排序和跨日期业务操作。
- planned/completed/skipped、评分、体验和跳过反馈。
- JSON 导出、空库导入和恢复验证。
- 每日文字、清单和链接 notes。
- 每日 alternatives、独立草稿及 legacy 主行程转换；Iteration 1 不支持 Event-backed projection 转入备选池。
- 地图标记和简单计划折线。
- 云南正式种子数据和幂等导入。
- 360px、390px、430px 手机体验、目标 VM 部署和 Tailscale 私网发布验证。

Iteration 1 不包含交通班次自动识别、管理员 Dashboard、Google Place 实际调用、Docker、真实道路路线、图片或 PWA。

AMap configured provider 的完整完成声明需要在核心 manual-first 集成之后取得合法 Key 和目标 VM live acceptance。缺 Key 不阻断 manual provider、Event CRUD、mixed timeline 或手机 QA，但在当前 requirements source 下，12F skipped、deferred 或 unavailable 均为 `BLOCKED / NOT PASSED`：M2.5 保持未完成，依赖其完成的 M3 不得开始。若用户希望正式缩减该范围，必须另开 requirements change session，明确批准并按实际影响修改 `PRODUCT_SPEC.md`、Iteration 1 与 M2.5 plans、ADR、测试、本路线图及 STATUS；其中产品要求与 Iteration 1 completion gate 必须实质重定义，经定向 review 且由用户提交后，才可按新合同判断完成。仅在 STATUS/ROADMAP 记录 deferred 不改变范围，Codex 也不得因外部环境缺失自动降级要求。

## Iteration 1.5：未来产品化方向

Iteration 1.5 面向可发布、可自托管和可扩展的产品化形态，当前只记录以下需求方向：

- Apple/SwiftUI-inspired Web UI。
- 简体中文与英语。
- locale、region 与 Trip map provider。
- AMap/Google provider 产品化切换。
- Planner Skill。
- `TripTrackDraftV1` 安全导入。
- source-available license。
- commercial-use authorization boundary。
- Docker self-hosting（contingent candidate，尚未获准实施）。
- GitHub public release 与 governance。
- provider/admin settings Dashboard、管理员认证与网页 credential management（contingent candidates，尚未获准实施）。
- possible non-environment credential storage 与 secure credential management（contingent candidates，尚未获准实施）。

当前不是 Iteration 1.5 实施阶段，不创建最终 `PLAN_ITERATION_1_5.md`。只有 Iteration 1 全部完成、review 通过并冻结后，才建立正式可执行计划。

Docker 方向目前只是有条件候选。当前 `AGENTS.md` 与 D-003 对 Iteration 1 的无 Docker 部署合同继续有效；在 Iteration 1.5 正式规划前，必须以独立 review 验证 D-003 的 reconsideration conditions，并显式修改或替代相应治理规则。该治理变更获批前不得开始 Docker 实现，本路线图也不反向改变 Iteration 1 的部署合同。

Admin/credential 产品化方向同样只是有条件候选。当前 `AGENTS.md`、D-001 和 D-021 的 no-account、secrets environment-only 合同继续有效；在正式 `PLAN_ITERATION_1_5.md` 把 admin auth、credential CRUD 或非环境变量 secret storage 写成可执行范围前，必须独立完成 governance/security review，明确管理员运维身份与 account-system 边界，显式修改、替代或限定相应工程规则，并重新评估 secret threat model、backup 及 Docker/self-hosting 场景。治理变更获批前不得实现上述候选，本路线图不构成授权，也不改变 Iteration 1/M2.5 的 env-only secret 合同。

Flight、Train、Ferry 自动识别不是 Iteration 1.5 或任何整体版本的强制 gate。每个 provider 必须在数据源合法、稳定且经用户批准后单独规划；后端 adapter 完成 review 和 commit 后，才能在新的 session 增加对应前端入口。不得以抓取或未授权网页接口替代批准的数据源。

结构化 Event alternatives 当前没有版本承诺；只有独立冻结 canonical Event reference/lifecycle、转换事务和 backup 合同后，才能加入未来路线，不能通过复制 projection 或 `details_json` 临时实现。

## Iteration 2：现场与数据保护增强

Iteration 2 保留以下能力：

- 真实驾车和步行道路路线。
- 路线缓存及局部重新计算。
- 图片、说明、排序、压缩和缩略图。
- 当前手机位置。
- PWA 与基础离线查看。
- 软删除、回收站和恢复界面。
- 备份、恢复和诊断能力完善。

获批的 Flight、Train 或 Ferry provider 可以作为独立可选轨道安排，但不得写成 Iteration 2 全部完成的强制门槛。

持续交通跟踪、通知、预订、支付、第三方网页抓取、多人协作和复杂账号权限仍不属于已承诺范围。

## 路线维护规则

- `PRODUCT_SPEC.md` 定义稳定业务合同，本路线图不得改变其语义。
- `PLAN_ITERATION_1.md` 可以细化 Iteration 1 顺序，但不得把 Iteration 1.5 或 Iteration 2 功能提前计入。
- 未来 Iteration 1.5 需求基线应在独立 Codex session 建立；在此之前，本文件中的方向不得被描述为已实现或已承诺的详细范围。
- 任何 provider 自动识别均以合法数据源批准为前置条件，且采用独立 review、commit 和前端启用 session。
