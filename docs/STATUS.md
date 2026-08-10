# TripTrack 项目状态

- 当前日期：2026-08-10
- 当前阶段：Iteration 1 — M0、M1、M2 已完成并冻结；M2.5-01 已冻结于 `81abb9f`；M2.5-02 已冻结于 `eac5fba`；M2.5-03 已冻结于 `5f9dc5d`；M2.5-04A implementation、review closure 和 full verify 已完成，尚待用户提交
- 当前迭代：Iteration 1
- 当前分支：`iteration-1`
- M2.5-01 planning 冻结提交：`81abb9f`
- M2.5-02 compatibility cleanup 冻结提交：`eac5fba`
- M2.5-03 Place provider metadata 冻结提交：`5f9dc5d`
- M2.5-04A 提交前基线：`5f9dc5dc68b6b51b53d2cb0152bec50e4c04c4e9`
- M0 基线提交：`f3fa5e7 chore: establish minimal application and verification baseline`
- M1 基线提交：`1a53328 feat: add core itinerary persistence and read APIs`
- M2 基线提交：`e6d2107 feat: complete and harden M2 Today itinerary CRUD`
- Git 状态摘要：M2.5-04A 的 6 个 implementation/migration/test/smoke 文件及本次 `docs/STATUS.md` closure 更新尚未提交；没有 staged 文件。
- 数据文件状态：M2.5-04A migration/schema tests、production smoke 和 full verify 均使用 disposable temporary SQLite database；未读取、连接、迁移或修改正式数据及 WAL/SHM sidecar。
- 冻结合同：M0、M1、M2、`0001_core_schema.sql`、canonical 时间与 UTC 格式、M1 九个 GET、M2 CRUD 路径与结构化错误响应均未改变。

## M2.5 当前状态

已经确认的产品决策基线：

- Manual-first；全部 category/subtype 不依赖交通 provider 即可完整 CRUD。
- `TripEvent` 是 canonical entity，`ItineraryItem` 是 daily projection。
- Legacy M2 item 保持 `event_id=NULL` 且旧 API 继续工作。
- Event-backed projection 只通过 Event API 管理。
- 新 UI 隐藏、后端推导兼容 `time_mode`。
- 同日 transport single、跨日 transport departure/arrival、lodging check-in/check-out、其他 single。
- M2.5 只追加 projection 到 Day 尾部；M3 尚未开始。
- Place provider 为 AMap 与 manual；Google 延后。
- Manual Place 使用 Event mutation 中的嵌套 draft，与 Event/projections/Day versions 原子保存；无 Key 核心路径不依赖 configured AMap live test。
- Legacy provider identity 与 coordinate trust 独立回填；M2 已复核的合法 Gaode coordinates 保持可导航，新 ManualPlaceDraft 仍默认待复核。
- Event create 使用不可变、带版本的原始规范化请求 fingerprint；persisted Event 的 category/subtype 不可变。
- AMap Key 在 Iteration 1 仅使用环境变量。
- Transport 自动识别和管理员 Dashboard 不属于 M2.5。

### M2.5-01 — planning/documentation gate

- Planning 已在 commit `81abb9f` 冻结。
- 该提交只完成 M2.5 规划冻结；M2.5 整体仍未完成。

### M2.5-02 — SELECT * compatibility cleanup

- Implementation complete：`places` 与 `itinerary_items` 的受影响冻结读取路径已改为 explicit legacy projections；当前 M1/M2 API shape、排序、CRUD、Today 行为及 authoritative snapshot 语义保持不变。
- Targeted tests passed：覆盖 Place list/detail、nested Place、Day itinerary、item detail、create/update/delete authoritative snapshot，以及 disposable SQLite future-extra-column compatibility regression。
- Future-column regression 在当前真实测试 schema 上对 `places` 和 `itinerary_items` 执行 `ALTER TABLE`，写入非空 sentinel，并通过 production read/API path 确认 future columns 不进入冻结 model/API shape。
- Adversarial review passed：No P0 findings、No P1 findings、No P2 findings；结论为 `PASS — M2.5-02 may proceed to full verify`。
- Full verify passed：
  - frontend lint PASS
  - frontend typecheck PASS
  - frontend tests：57 passed
  - frontend production build PASS
  - backend lint PASS
  - backend unit tests：257 passed
  - backend API tests：70 passed
  - backend static integration tests：58 passed
  - same-origin production smoke PASS
  - All configured verification steps passed
- Implementation/review/verification complete；M2.5-02 已由用户提交并冻结于 `eac5fba`。
- 该 milestone 本身没有 migration、frontend、dependency 或 production data changes；它在 0002 应用前完成并冻结 explicit legacy projections。

### M2.5-03 — immutable 0002 Place provider metadata migration

- Implementation complete：新增最终 `0002_place_provider_metadata.sql`，为 Place 增加 `source_provider`、`source_ref`、`source_fetched_at` 和 `coordinate_system`，保留 legacy `amap_poi_id` 和冻结 M2 API shape。
- 当前 production migration chain 为 `0001 → 0002`；isolated production startup 的 `current_version=2`，applied versions 为 `(1, 2)`，0002 schema 已实际存在。
- 最终 0002 SHA-256：`e25640c82b80a619f20e3192e4ce894072b376821eef27b95bb824df8bba75c2`。0001 内容与 checksum 未修改。
- Legacy provider backfill 对 nonblank duplicate `amap_poi_id` 按 `created_at ASC`、再按 `id` lexical ASC 确定唯一 canonical row；其他 duplicate 完整保留并降级为 manual/null authoritative identity，不删除、不合并、不改引用。
- Provider identity 与 coordinate trust 独立；legacy review=false 的合法成对坐标保留为 `gcj02`/review=false，unreviewed、缺失或非法坐标保持 `unknown`/review=true。
- Provider/ref INSERT 与 UPDATE trigger 拒绝非法、blank/whitespace 和 binary AMap identity；partial unique index 只约束 authoritative non-null AMap provider/ref。
- Migration runner 建立 `ignore_check_constraints=OFF` safety invariant：正常 success/failure 保持经验证的安全连接；cleanup 无法恢复或验证时 fail closed。Primary migration failure 保持为主要异常；post-commit cleanup failure 明确要求用新连接检查真实 history。
- Adversarial review、narrow re-review 和 final narrow closure 已关闭全部 findings：No P0、No P1、No P2；结论为 `PASS — M2.5-03 may proceed to full verify`。
- Full verify passed：
  - frontend lint PASS
  - frontend typecheck PASS
  - frontend tests：57 passed
  - frontend production build PASS
  - backend lint PASS
  - backend unit tests：285 passed
  - backend API tests：70 passed
  - backend static integration tests：58 passed
  - same-origin production smoke PASS
  - All configured verification steps passed
- Production smoke 首次因 stale `migration_status.current_version == 1` expectation 失败；isolated production audit 证明实际 version 2 与 0002 schema 正常，最小更新 expectation 为 2 后 targeted smoke 和完整 verify 均通过。
- M2.5-03 implementation/review/verification complete，已由用户提交并冻结于 `5f9dc5d`；0002 永久 immutable，不得由后续 milestone 回改。

### M2.5-04A — immutable 0003 TripEvent canonical schema

- Implementation complete：新增最终 candidate `0003_trip_events.sql`，建立 18 列 `trip_events` canonical business entity storage。当前 M2 application 尚不读写该表，migration 完成后表为空。
- 当前 production migration chain 为 `0001 → 0002 → 0003`，current production migration version 为 `3`。
- `TripEvent` 是新结构化旅行事项的 canonical business entity；`ItineraryItem` 仍是未来 daily timeline projection。`itinerary_items.event_id/event_role` 尚未增加，`0004` projection links/constraints 尚未开始。
- Frozen category/subtype pair matrix 由 table-level DB `CHECK` 强制：transport 对应 flight/train/ferry，lodging 对应 lodging，activity 对应 attraction/check_in_spot/experience，dining 对应 breakfast/lunch/dinner/cafe/other_dining，other 对应 other。测试覆盖 13 个合法 pair 成功及其余 52 个 Cartesian cross-pairs 拒绝。
- `details_json` 必须是 JSON object，且 `details_json.kind` 必须是 TEXT 并与 `subtype` 一致；subtype-specific 内部业务校验仍属于后续 details models，不在 0003 重复实现。
- `create_fingerprint` 为 `NOT NULL`、64 字符 lowercase SHA-256 hex TEXT；`create_fingerprint_version` 是独立正整数并允许未来版本，不限制为 v1，也不保存完整 create payload 或 provider raw response。
- Event optimistic concurrency `version` 与 `create_fingerprint_version` 是两个独立字段；Event version 默认 1 且必须为正整数。
- `trip_id → trips(id) ON DELETE CASCADE`；`primary_place_id/origin_place_id/destination_place_id → places(id) ON DELETE RESTRICT`。删除 Trip 会删除所属 Event，删除 Event 不删除 Place，已引用 Place 不会令 canonical Event 静默消失。
- Production required-schema validator 现在要求 `trip_events`。若 migration history 声明 `(1, 2, 3)` 但 `trip_events` 缺失，startup/migration validation fail closed，不重放 0003、不改 history 或 legacy data；fresh、populated v2→v3 和 intact v3 reopen 均通过。
- Historical 0001-only 与 0002-only artifact tests 仍可分别停在 version 1 和 version 2；默认 production latest path 仍严格要求完整 version 3 schema。
- Migration atomicity、failure rollback、retry/reopen、legacy preservation、FK/delete policy、JSON、fingerprint/version、timestamp、exact schema/index 和 intermediate M2 compatibility tests 全部通过。
- Adversarial review 与 narrow closure review 最终均通过：No P0 findings、No P1 findings、No P2 findings；结论为 `PASS — M2.5-04A may proceed to full verify`。
- Full verify passed on macOS arm64：
  - frontend lint PASS
  - frontend typecheck PASS
  - frontend tests：57 passed
  - frontend production build PASS
  - backend lint PASS
  - backend unit tests：430 passed
  - backend API tests：70 passed
  - backend integration tests：58 passed
  - same-origin production smoke PASS
  - All configured verification steps passed
- Immutable migration hashes：
  - 0001：`845bbc2466ea4746162c914ecb1b8ecd9f56eed1e0732b76f2df4c3496556c6e`
  - 0002：`e25640c82b80a619f20e3192e4ce894072b376821eef27b95bb824df8bba75c2`
  - 0003 final candidate：`9c98617157ce0f0c24f3251249eaedd4c88d3fd24acc85a11d5e249ac4db8c57`
- 0001 与 0002 未修改。M2.5-04A 尚未由用户 commit；用户提交后 0003 即永久 immutable，后续 milestone 不得回改。
- M2.5 整体仍未完成。M2.5-04A commit 前不得开始 M2.5-04B。

## M2 冻结记录

`docs/PLAN_ITERATION_1.md` 的 M2“今日时间线 CRUD 纵向闭环”已完成代码、自动测试、定向 review 修复和 headless Chrome 宽度检查，并冻结于 `e6d2107`：

- 默认 Today 页面读取 current Trip、Trip 日期、Place 列表和当天权威 itinerary。
- 默认选择浏览器本地日历当天；没有对应旅行日时显示明确空态，并提供第一旅行日入口。
- 提供最小日期选择、完成数/总数、第一条 `planned` 下一站、重要固定时间和稳定有序时间线。
- 支持只在当天末尾创建 ItineraryItem，可选择已有 Place，也可创建无地点任务。
- 支持编辑 M2 范围字段；不允许通过 M2 修改 day、position、status、评分或跳过字段。
- 删除前使用浏览器二次确认；删除 ItineraryItem 后 Place 保留。
- 创建和删除成功后前端完全采用服务器返回的权威单日快照，不使用假成功或仅本地顺序。
- DELETE 网络失败、连接中断、无法确认的响应或 404 会自动读取发起操作日的权威 itinerary；只有 snapshot 已无目标 item 才确认删除，仍存在时保留项目和重试，核对失败时提供“重新核对”和“重试删除”。
- 删除与核对响应绑定 day ID、日期选择代际和删除操作代际；核对期间可以切换日期，旧日延迟响应不会覆盖新日或自动切回旧日。
- 创建/编辑/删除显示 pending、success、failure；创建或编辑失败时表单和输入保持，重试复用同一创建 UUID。
- Place API 解码要求坐标成对为空或处于合法闭区间；导航生成层再次独立要求地点名非空、`needs_location_review=false`、有限经度 `[-180, 180]` 和有限纬度 `[-90, 90]`，特殊字符继续由 URL 参数编码。
- 手机布局在 600px 以下收为单列，触摸按钮最小高度约 44px，不使用 hover-only 操作，不存在底部导航遮挡。
- 没有新增 production 或 development dependency，没有运行依赖安装或同步。

## M2 API

新增写路径：

- `POST /api/days/{day_id}/itinerary-items`
- `PATCH /api/days/{day_id}/itinerary-items/{item_id}`
- `DELETE /api/days/{day_id}/itinerary-items/{item_id}`

写入合同：

- POST 只追加到当天末尾；请求必须携带客户端稳定 UUID。
- 首次创建返回 `201`；相同 UUID、相同规范化内容重放返回 `200` 和已有结果；相同 UUID、不同内容返回结构化 `409 conflict`。
- PATCH 是 M2 可编辑字段的部分更新；空 body、非法时间、空标题、负数时长和范围外字段返回结构化 `422 validation_error`。
- DELETE 返回 `200` 和删除后的权威快照；重复删除返回结构化 `404`，不会再次递增版本。
- DELETE 后端 404 合同未改变；前端在不确定结果或 404 后使用既有 Day itinerary GET 核对最终状态。
- mutation 响应统一为 `{ item, itinerary }`；删除时 `item=null`，`itinerary` 为服务器最终 Day、items 和 `order_version`。
- 缺失 Day、Place 或 Item 返回结构化 404；数据库不可用返回冻结的 `500 database_unavailable, retryable=true`；持久化数据无法安全解码返回冻结的 `500 data_integrity`。
- M1 的九个 GET 路径及响应未改变；写路由使用独立嵌套路径。

## 数据库与顺序

- M2 基线行为未改变；M2.5-04A 新增最终 candidate `0003`，当前 production migration chain 为 `0001 → 0002 → 0003`，`current_version=3`。
- 创建和删除使用 `BEGIN IMMEDIATE` 单事务。
- 每次创建或删除在事务内把当天 positions 规范为连续 `0..n-1`，并仅递增一次 `days.order_version`。
- 位置归一先移动到不碰撞的高位临时区，再写最终位置；任一步失败会回滚项目、位置和版本。
- 普通字段编辑不改变顺序，因此不递增 `order_version`。
- 两个不同 UUID 的并发末尾创建由 SQLite 写事务串行化；相同 UUID 的并发相同请求只保存一条。
- M2 不接收 `expected_order_version`，不实现完整顺序提交；M3/M4 才加入旧顺序版本拒绝和更完整的写冲突保护。
- 写入继续只使用 existing-file `mode=rw` 连接；数据库文件删除后 mutation 返回结构化失败，不创建替代数据库。
- 创建碰撞路径对持久化 item/day UUID 使用窄解码边界；非法 UUID 映射为脱敏结构化 `500 data_integrity`，事务回滚且 item、position 和 `order_version` 不变。
- 自动测试继续只使用 pytest 临时文件数据库；生产 `data/` 未写入演示数据。

## M2 历史新增和修改文件

### 新增

- `backend/app/api/itinerary.py`
- `backend/app/db/itinerary.py`
- `backend/app/models/itinerary.py`
- `backend/tests/api/test_itinerary_crud.py`
- `backend/tests/integration/test_persistence.py`
- `backend/tests/unit/test_itinerary_mutations.py`
- `frontend/src/features/today/api.ts`
- `frontend/src/features/today/api.test.ts`
- `frontend/src/features/today/types.ts`
- `frontend/src/features/today/navigation.ts`
- `frontend/src/features/today/navigation.test.ts`
- `frontend/src/features/today/ItineraryForm.tsx`
- `frontend/src/features/today/TodayPage.tsx`
- `frontend/src/features/today/TodayPage.test.tsx`

### 修改

- `backend/app/main.py`
- `frontend/src/App.tsx`
- `frontend/src/App.test.tsx`
- `frontend/src/styles.css`
- `docs/DECISIONS.md`
- `docs/STATUS.md`

### 明确未修改

- `backend/migrations/0001_core_schema.sql`
- `backend/app/db/migrations.py`
- `backend/app/db/connection.py`
- `backend/app/models/core.py`
- `backend/app/api/read.py`
- `backend/app/api/errors.py`
- `backend/uv.lock`
- `frontend/package-lock.json`

## 依赖

新增 production dependencies：无。

新增 development dependencies：无。

锁文件 SHA-256 与 M1 基线一致：

- `backend/uv.lock`：`16588d99d5e7fdace8cbe67b27fefe1bb9da605398b20e665843099363104f58`
- `frontend/package-lock.json`：`1976dc24555fbb79cc091b117de254eda77091214f47d72c24a913ef7e4792fb`

## 自动验证结果

| 命令或场景 | 日期 | 结果 | 实际结果 |
| --- | --- | --- | --- |
| `cd backend && uv run --no-sync pytest tests/api/test_itinerary_crud.py -q` | 2026-08-04 | 通过 | 35 项 M2 CRUD API 测试通过；新增 schema-valid 非 UUID day ID 碰撞测试，断言结构化脱敏错误及 item、position、两日版本不变 |
| `cd frontend && npm run test -- today` | 2026-08-04 | 通过 | 3 个文件、55 项 DELETE 200/204 与不确定结果权威核对、日期竞态、坐标边界/API 解码、导航编码及原 Today 流程测试通过 |
| `cd frontend && npm run lint` | 2026-08-04 | 通过 | 退出码 0，无 warning |
| `cd frontend && npm run typecheck` | 2026-08-04 | 通过 | 退出码 0，strict TypeScript 无错误 |
| `cd frontend && npm run test` | 2026-08-04 | 通过 | 4 个文件、57 项测试通过 |
| `cd frontend && npm run build` | 2026-08-04 | 通过 | Vite 8.1.5 production build 成功，生成根绝对 `/assets/` 资源 |
| `cd backend && uv run --no-sync ruff check app tests ../scripts/smoke_production.py` | 2026-08-04 | 通过 | `All checks passed!` |
| `cd backend && uv run --no-sync pytest` | 2026-08-04 | 通过 | 383 项测试通过；包含冻结的 M0/M1 回归和新增持久化 UUID 安全回归 |
| `./scripts/verify.sh` | 2026-08-04 | 通过 | 前端 lint、typecheck、57 项测试和 build；后端 lint、257 unit、68 API、58 integration 及 production smoke 全部通过；未同步依赖 |
| production build 的 DELETE 核对失败状态，Chrome CDP 设备指标 360/390/430px | 2026-08-04 | 通过 | 三个宽度的 `innerWidth` 分别为 360/390/430，且 `documentElement.scrollWidth == clientWidth`、`body.scrollWidth == clientWidth`；临时 HTML/profile 已删除，未生成截图 |
| `git diff --check` | 2026-08-04 | 通过 | 退出码 0，无空白错误 |

## M2 定向 review P1 处理

| Finding | 处理结果 | 确定性回归 |
| --- | --- | --- |
| DELETE 已提交但响应丢失后，重试 404 永久卡住 | 所有不确定 DELETE 结果自动 GET 权威单日 snapshot；item 缺失才确认成功，仍存在则保留并重试，GET 失败可重新核对或重试删除；后端重复 DELETE 仍为 404 | 覆盖带 snapshot 的正常成功、无响应体 204、响应丢失后缺失、首次仍存在后重试 404、404 但仍存在、GET 失败后重新核对、切换日期忽略旧响应 |
| 持久化非 UUID day ID 在创建碰撞路径产生纯文本 500 | 只在持久化 UUID 解码边界捕获 `ValueError` 并转为现有 `DatabaseDataIntegrityError`；公开响应为 JSON `500 data_integrity, retryable=false`，不泄露原值或内部文本 | 临时迁移库插入 schema-valid 坏 ID；断言 Content-Type、错误体脱敏、item 集合、positions 和两日 `order_version` 完全不变 |
| 越界经纬度仍生成高德导航链接 | API 解码层拒绝越界/非有限/错误类型/缺一坐标；导航层再次独立校验范围和非空名称；边界值允许且坏值不截断 | 参数化覆盖合法边界、常规中国坐标、越界、NaN、±Infinity、字符串、null/undefined、空名称和 `& = ? #`/中文/空格编码 |

## 浏览器宽度检查

使用 production build、只监听 `127.0.0.1` 的临时 Uvicorn 和 `/tmp` 临时 SQLite fixture，在 headless Google Chrome 分别生成并查看 360×1200、390×1200、430×1200 截图：

- 三个宽度均为单列，仅出现纵向滚动；未观察到横向滚动或截断。
- 3 条 P1 修复后又对含“重新核对”和“重试删除”双按钮的失败状态使用 Chrome 设备指标精确复测；360/390/430px 均满足 `scrollWidth == clientWidth`。
- Trip 标题、日期选择、日期主题、进度、下一站、固定交通和时间线在三个宽度都保持可见层级。
- 页面和 API、JS、CSS 请求均返回 200。
- 临时数据库、Chrome profiles 和截图检查后已全部删除；仓库 `data/` 未改变。
- 当前 Linux Chrome 缺少中文字形，截图中文字显示方框；因此本次只确认布局结构和尺寸，不把字体视觉效果计为真实设备通过。

## 实施中发现并修复的问题

1. 首个并发幂等单元测试直接向内部类型化函数传入字符串 day ID，导致 UUID 与字符串比较为冲突；测试改为按公开函数类型传入 `UUID` 后，并发相同创建只保存一条。
2. 首次前端静态检查发现 effect 空分支同步 setState 和可空删除目标跨闭包未收窄；把空态清理移到加载/选择动作并预先提取删除目标后，lint 和 typecheck 通过。
3. 首次 Today 测试使用全局文本查询，而下一站和时间线按产品要求会重复显示同一标题；测试改为限定到时间线区域，没有删除重复展示或降低业务断言。
4. 沙箱内禁止 localhost 绑定和 Chrome socket；经明确授权后仅在 `127.0.0.1` 启动临时服务并运行 headless Chrome，完成后关闭和清理。
5. P1 修复首次静态检查发现两处 Vitest matcher 误用泛型导致 typecheck 失败；仅修正测试断言类型后，lint、typecheck 和定向测试全部重新通过，再继续后续实现。

## M2 历史人工验收记录

已有实际结果：

- API 创建、编辑、删除、重启读取和 Place 保留由临时文件数据库集成测试实际执行。
- 360px、390px、430px production 页面布局由 headless Chrome 实际渲染并检查。
- 保存 500 后保留表单、复用同一 UUID 重试，以及删除二次确认由 jsdom 组件测试实际执行。

以下历史人工项目未由原 M2 自动环境完成；M2 已按用户决策冻结，这些项目分别纳入 M2.5/M12 的真实设备回归，不能被冒充为已有结果：

1. 在真实 Android Chrome 和 iOS Safari 打开 production 页面。
2. 在 390px 等效手机上创建一个已有 Place 的项目和一个无地点退房/寄存任务。
3. 编辑标题与固定开始/结束时间，确认软键盘出现时表单和保存按钮仍可操作。
4. 断开后端或制造一次保存失败，确认字段保持并可重试；刷新确认成功数据保留。
5. 二次确认删除测试项目，通过 Place GET 或后续地点库确认 Place 仍存在。
6. 重启后端，再次读取创建/编辑后的数据。
7. 使用人工核实的真实高德坐标点击导航，记录目标设备是否成功调起高德 App；待核实或无坐标地点必须无可用导航入口。

## 已知问题

- 当前没有生产或开发种子数据；正常空库会显示“还没有可用的旅行”。
- 真实 iOS Safari、Android Chrome、软键盘、户外强光和高德 App 跳转尚未实测。
- 高德 URI 使用 `mode=car`、`coordinate=gaode` 和 `callnative=1`；当前 schema 不保存逐项目导航模式，M2 不扩展该领域。
- M2 普通字段编辑没有 expected-version 乐观锁，按单用户边界采用后提交覆盖；M4 才集中完成写冲突保护。
- M2 是二次确认后的硬删除，没有 tombstone；重复 DELETE 返回 404。回收站属于 Iteration 2。

## 明确尚未实现

- M2.5-04B 及后续的 projection links/constraints、Event details models/API、category wizard、derived time mode 和 legacy/Event 混合时间线尚未实现；AMap/manual Place provider 的业务逻辑、API 和 UI 仍未实现。当前只新增尚无 production write path 的 canonical `trip_events` storage，未创建 projections，也未修改 legacy items。
- M3 任意位置插入、触摸拖动、上移/下移、完整顺序提交和旧 `order_version` 冲突拒绝。
- 跨日期移动及两日版本校验。
- 状态修改、评分、体验备注和跳过原因流程；M2 只读取已有状态用于显示进度和下一站。
- DayNote、AlternativeItem、地图、路线、完整地点库写入/搜索和复制。
- JSON 导入导出、正式云南种子和开发演示数据。
- 图片、PWA、离线、GPS、账号、权限、Docker 或云部署配置。

## 下一次会话唯一建议任务

用户在普通终端提交 M2.5-04A。M2.5-04A commit 完成前不得开始 M2.5-04B；M2.5 整体尚未完成。Commit 完成后关闭当前 Codex session，再新开 Codex session，并把唯一任务限定为 `M2.5-04B — immutable 0004 projection links/constraints`。本文件不预测新的 commit hash。
