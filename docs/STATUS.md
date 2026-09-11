# TripTrack 项目状态

- 当前日期：2026-08-26
- 当前阶段：Iteration 1 — M0、M1、M2已完成并冻结；M2.5 planning/review gate、02、03、04A、04B、05A、pre-05B contract repair、05B、pre-05C contract repair、05C、pre-05D contract repair、05D与pre-06 contract checkpoint均已提交并push。M2.5-06 **COMPLETE**、full verify PASS，当前awaiting manual commit/push；07 **NOT STARTED**。
- 当前迭代：Iteration 1
- 当前分支：`iteration-1`
- M2.5-01 planning 冻结提交：`81abb9f`
- M2.5-02 compatibility cleanup 冻结提交：`eac5fba`
- M2.5-03 Place provider metadata 冻结提交：`5f9dc5d`
- M2.5-04A TripEvent schema 冻结提交：`f2457e9 feat: add immutable TripEvent schema migration`
- M2.5-04B projection links 冻结提交：`58c5d89 feat: add immutable projection link constraints`
- Pre-05A Common Event contract 冻结提交：`f3c20e8 docs: freeze 05A common event contract`
- M2.5-05A Common Event model 冻结提交：`e04873f feat: add common event domain models`
- Pre-05B transport/lodging contract 冻结提交：`c1c232d docs: freeze 05B transport and lodging contract`
- M2.5-05B transport/lodging details 冻结提交：`34c28aa7533071034d132701ee990af35d30ac33 feat: add transport and lodging event details`
- Pre-05C activity/dining/other 与 `EventDetails` contract 冻结提交：`f570b81bc276247a3e5ac9c7c641ef73b391ba2f docs: freeze 05C details and EventDetails contract`
- M2.5-05C implementation 冻结提交：`3e5b57677b04495bfea6eae6561723ef837c7191 feat: add activity dining and other event details`
- Pre-05D TimeMode derivation contract 冻结提交：`750e1c9735da3ccc7299ab0f9e6618fabc35e129 docs: freeze 05D time mode derivation contract`
- M2.5-05D TimeMode derivation 冻结提交、pre-06 authoritative local HEAD与`origin/iteration-1`：`29daccbf76f6297d23cc219e8cbf0ff09a9b6bc2 feat: derive event time mode`
- Pre-06 pure event projection plan contract checkpoint、当前local HEAD与`origin/iteration-1`：`813f2dfa6310be744d53852b582e58222f585cbc docs: freeze pure event projection plan contract`
- M0 基线提交：`f3fa5e7 chore: establish minimal application and verification baseline`
- M1 基线提交：`1a53328 feat: add core itinerary persistence and read APIs`
- M2 基线提交：`e6d2107 feat: complete and harden M2 Today itinerary CRUD`
- Git 状态摘要：06从clean`iteration-1 @ 813f2dfa6310be744d53852b582e58222f585cbc`开始，local HEAD与`origin/iteration-1`一致、divergence`0/0`。full verify PASS后的STATUS-only closeout完成；当前awaiting manual commit/push，未执行Git写操作。
- 数据文件状态：06未读取、连接、迁移或修改production/QA数据及WAL/SHM sidecar；full verify production smoke只使用isolated temporary SQLite database。
- 冻结合同：M0、M1、M2、immutable `0001`—`0004`、canonical 时间与 UTC 格式、M1 九个 GET、M2 CRUD 路径与结构化错误响应均未改变。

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

- Implementation complete：最终 `0003_trip_events.sql` 建立 18 列 `trip_events` canonical business entity storage；已由用户提交为 `f2457e9 feat: add immutable TripEvent schema migration`，并 push 到 `origin/iteration-1`。
- 04A gate 的 migration chain 为 `0001 → 0002 → 0003`、version `3`；04B 已在此基础上把 production current version 推进到 `4`。
- `TripEvent` 是新结构化旅行事项的 canonical business entity；`ItineraryItem` 是未来 daily timeline projection。04A 提交时尚无 projection links 或 production Event writer；projection links 现已由独立 04B immutable `0004` 提供，production Event writer 仍不存在。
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
  - 0003：`9c98617157ce0f0c24f3251249eaedd4c88d3fd24acc85a11d5e249ac4db8c57`
- 0001、0002 与 0003 均已提交并永久 immutable，后续 milestone 不得回改。

### M2.5-04B — immutable 0004 projection links / constraints

- Completed and committed：最终 `0004_projection_links.sql` 已由用户提交为 `58c5d89 feat: add immutable projection link constraints`，只扩展现有 `itinerary_items` 的持久化 projection links 与数据库完整性约束；没有创建任何 production Event、projection 或 writer，也没有推断或转换 legacy item。
- Current production migration chain 为 `0001 → 0002 → 0003 → 0004`，current version 为 `4`，正常 history 为 `(1, 2, 3, 4)`。
- `event_id` 的 physical definition 为 nullable `TEXT DEFAULT NULL`，引用 `trip_events(id)`，使用 `ON DELETE CASCADE`；删除 Event 会删除其全部 linked projections，不会把它们 `SET NULL` 后伪装成 legacy row，也不会删除 Place。
- `event_role` 的 physical definition 为 nullable `TEXT DEFAULT NULL`，仅允许以下 canonical role：
  - `single`
  - `departure`
  - `arrival`
  - `check_in`
  - `check_out`
- Frozen physical role/category compatibility：
  - transport：`single`、`departure`、`arrival`
  - lodging：`check_in`、`check_out`
  - activity：`single`
  - dining：`single`
  - other：`single`
- Frozen representation 仍为：
  - same-day transport → `single`
  - cross-day transport → `departure` + `arrival`
  - lodging → `check_in` + `check_out`
  - activity/dining/other → `single`
- 04B 只建立允许这些状态安全持久化的 physical domain；没有实现 actual projection generation，也没有在数据库中强制某个 Event 当前必须拥有完整 role set。
- 0004 已完成的 invariants：
  - `event_id/event_role` 必须同时为 `NULL` 或同时 non-NULL。
  - `event_role` 同时执行 SQLite physical TEXT type 与 exact domain enforcement，拒绝非 canonical text values。
  - Partial `UNIQUE(event_id, event_role)` 保证同一 Event 的同一 role 至多一条，同时允许任意数量的 legacy `NULL/NULL` rows。
  - Non-NULL `event_id` 必须引用真实 `trip_events(id)`。
  - Event-backed item 的 `TripEvent.trip_id` 必须等于其 `Day.trip_id`；child INSERT、`event_id`/`day_id` UPDATE、二者 simultaneous final-state UPDATE 均受保护。
  - `days.trip_id` 与 `trip_events.trip_id` 的 parent mutation 方向也受保护，不能反向制造 cross-Trip projection。
  - Child INSERT/UPDATE 必须满足 frozen role/category matrix；`trip_events.category` parent mutation 也不能使既有 projection role 失效。
- Event-backed row 可以通过一次合法的 atomic mutation 转回 `event_id=NULL/event_role=NULL`；禁止 one-sided link state。是否允许该业务转换及 Event-backed legacy mutation guard 仍由后续 Event service/API boundary 管理。
- Day 删除沿用既有 `Day → itinerary_items` cascade，只删除该 Day 的 projections，保留 TripEvent 与 Place；complete role-set reconciliation 不属于 04B。Event 删除按新 FK cascade 删除其全部 projections，保留 legacy items、unrelated Events/projections、Days 与 Places。
- Populated v3→v4 upgrade 不 backfill 或改写业务数据：legacy row 的 ID、Day/Place refs、position、时间、状态、notes 与其他值保持不变，并自然得到 `event_id=NULL/event_role=NULL`；既有 TripEvent rows 不变。
- M2 legacy API/DTO exact shape 保持不变。Legacy POST 创建 `NULL/NULL` row，PATCH/DELETE 继续走冻结路径；Day/Today、item detail、mutation response 与 persistence reads 均不新增 `event_id/event_role` 字段。
- Production startup 的 version-4 required-schema validation 现在要求：
  - `itinerary_items.event_id` column
  - `itinerary_items.event_role` column
  - exact `event_id → trip_events(id) ON DELETE CASCADE` FK semantics
  - 0004 required named partial unique index 与 integrity triggers
- 若 history 为 `(1, 2, 3, 4)` 但 columns、exact FK/CASCADE 或任一 required named object 损坏/缺失，startup fail closed；不会 replay 0004、不会自动修复、不会把数据库报告为 healthy version 4，history 与 legacy data 保持不变。
- Historical required-schema validation 继续按 effective latest version 隔离：0001-only → v1、0002-only → v2、0003-only → v3、production default → v4；历史 artifact tests 没有被 version-4 objects 反向阻断。
- 首次 adversarial review 结果为 No P0、No P1，并发现 3 个 P2 checked-in regression gaps：
  1. simultaneous final-state child mutations
  2. exact FK/CASCADE corruption regression
  3. Event multi-role CASCADE isolation
- 同一 session 随后只在 dedicated 0004 test module 中补齐 6 个 regressions。Final narrow re-review 确认：
  - simultaneous `event_id+day_id` legal final state PASS
  - simultaneous `event_id+day_id` invalid final state PASS
  - simultaneous `event_id+event_role` legal final state PASS
  - simultaneous `event_id+event_role` invalid final state PASS
  - exact FK/CASCADE corruption 与 production startup fail-closed PASS
  - history preservation / no replay PASS
  - Event multi-role CASCADE isolation PASS
  - unrelated Event/projection、legacy item 与 Place preservation PASS
- Final narrow re-review：No P0 findings、No P1 findings、No P2 findings；结论为 `PASS — M2.5-04B may proceed to full verify`。
- Final Mac full verify passed：
  - frontend lint PASS
  - frontend typecheck PASS
  - frontend tests：57 passed
  - frontend production build PASS
  - backend lint PASS
  - backend unit tests：500 passed
  - backend API tests：70 passed
  - backend integration tests：58 passed
  - same-origin production smoke PASS，使用 isolated temporary SQLite database
  - All configured verification steps passed
- Immutable migration hashes：
  - 0001 immutable：`845bbc2466ea4746162c914ecb1b8ecd9f56eed1e0732b76f2df4c3496556c6e`
  - 0002 immutable：`e25640c82b80a619f20e3192e4ce894072b376821eef27b95bb824df8bba75c2`
  - 0003 immutable：`9c98617157ce0f0c24f3251249eaedd4c88d3fd24acc85a11d5e249ac4db8c57`
  - 0004 immutable：`c9e06d5c8fc936ebed9483ec825c17229cfcb08625cdf2d420f49b30f8af2a36`
- 0004 已随 `58c5d89` 正式 immutable，后续 milestone 不得回改、重新解释或补写。
- 04B 没有实现 Event Pydantic/details domain、Event API、projection engine、projection reconciliation、complete role-set state machine、`event_managed` legacy API guard、frontend wizard、AMap provider 或 M2.5-05。

### Pre-05A docs-only contract repair

- 上一轮 05A preflight 发现 frozen planning docs 仍同时声称 pre-review/FAIL/不得开始代码，并且 Common Event DTO 的 details、ownership、title、schema version、price/currency、UUID 与 shared primitives 边界不足，因此按工程规则 STOP；该轮没有产生任何代码或文档变化。
- 本 checkpoint 从 clean `iteration-1 @ 58c5d89` 开始；HEAD 与 `origin/iteration-1` 一致，四个 immutable migration hash 全部匹配。
- 已把 M2.5 planning status 修复为真实 history：planning gate 已在 `81abb9f` 冻结，02、03、04A、04B 均已提交；该 contract repair 随后通过 adversarial review、P1 fix 与 narrow re-review，并由用户提交、push 为 `f3c20e8 docs: freeze 05A common event contract`。
- 已在 `PLAN_M2_5.md` 冻结 05A Common Create/Update/Persisted exact ownership、no-details boundary、service-owned positive `details_schema_version`、derived/read-only title、Event-level notes 与 price/currency、Place/UUID、shared date/time/timezone、`extra="forbid"`、full-replacement update、read-only fingerprint 与 no-`time_mode` boundaries。
- 冻结 decomposition 保持 `05A → 05B → 05C → 05D`。本 checkpoint 不实现 05A，也不开始 05B/05C/05D。
- 已全文复核六份修改文档并搜索指定状态/合同术语；未发现 active planning-status、details ownership、title ownership、schema-version ownership、update semantics 或 05A/05B/05C/05D scope 冲突。D-032/D-035 保留的旧措辞只作为历史决策正文存在，已由各自状态与 D-037 的明确 supersession 标记失效。
- Docs-only checks：`git diff --check` PASS；`git diff --name-only` 只列出六份允许文档；HEAD 与 `origin/iteration-1` 仍同为 `58c5d89fc874ab23b70b63bf2a69a61a6679e780`；0001—0004 SHA-256 复核全部匹配冻结值。
- 本 checkpoint 只执行 docs consistency、diff scope、whitespace 与 immutable hash checks；按用户要求不运行 `./scripts/verify.sh`、frontend/backend tests 或 production build。
- 该 docs-only checkpoint 没有实现 05A；其职责已在 `f3c20e8` 完成并冻结。后续 05A implementation 结果单独记录如下。

### M2.5-05A — Common Event model

- Implementation complete：production model `backend/app/models/events.py` 与 focused tests `backend/tests/unit/test_event_common_models.py` 已完成、review、verify，并由用户正式 commit + push 为 `e04873f6f3c5e4d6597e091fd9aa843f94ff7391 feat: add common event domain models`。
- Frozen common domain 已实现：
  - `EventCategory` 精确包含 5 个 category，`EventSubtype` 精确包含 13 个 subtype，并强制 13 个合法 category/subtype pair、拒绝其余 52 个合法 token cross-pair。
  - Common Create 精确包含 4 个 required identity/discriminator fields 与 6 个 optional nullable common fields；Common Update 精确包含且要求显式携带 6 个 nullable full-replacement fields，不是 PATCH。
  - Common Persisted/Read 是 17-field validated common relational component；`details_schema_version`、persisted `version` 与 fingerprint version 是 strict positive integer，fingerprint 只验证 exact lowercase 64-character SHA-256 hex。
  - 三个 common DTO 均不包含 `details`、`details_json` 或 `time_mode`，使用 `extra="forbid"`；05A 没有 concrete details、chronology、title derivation、05B/05C/05D、projection、DB writer 或 Event API 行为。
  - `title` 仅为 Persisted read-only field，并按 immutable 0003 的 SQLite default `trim(title)` nonblank invariant 验证，不 normalization；`notes` 保持 common mutable text，不 silent strip/lower/blank-to-NULL。
  - `price_amount` 使用 finite、non-negative `Decimal`，JSON validation schema/input 为 decimal string；`currency` 只接受三个 ASCII uppercase letters，二者必须同时 NULL 或同时 non-NULL。
  - Event/Trip/Place identifiers 使用 strict pre-validation UUID semantic boundary，接受 standard UUID parser textual variants 与 direct UUID，输出 canonical UUID string。
  - Shared Local Date 是 exact ISO calendar `date`；Shared Local Time 是 naive、零 microseconds、second-precision `datetime.time`，JSON input/output 固定为 `HH:MM:SS`；timezone 使用 stdlib `ZoneInfo` 验证 IANA string。
  - Event Persisted timestamps 使用 Event-local exact `YYYY-MM-DDTHH:MM:SS.sssZ` lexical/serialization boundary，direct datetime 必须 aware、zero-offset 且无 sub-millisecond precision loss；继续保持 `updated_at >= created_at`，未修改 legacy `TimestampedApiModel`。
- Targeted validation passed：
  - `tests/unit/test_event_common_models.py`：489 passed。
  - immutable 0003 + 0004 regressions：214 passed。
  - `ruff check app/models/events.py tests/unit/test_event_common_models.py`：PASS。
- Initial adversarial review：P0 = 0、P1 = 2、P2 = 4。
  - P1：Persisted title 与 immutable 0003 physical contract 不一致；Event Persisted timestamp lexical/coercion/serialization 与 frozen `.sssZ` contract 不一致。
  - P2：`price_amount` validation JSON Schema 错误声明 numeric branch；Persisted category/subtype matrix 缺少独立 regression；Persisted 17 fields 缺少逐字段 omission regression；UUID standard textual variants 缺少 durable regression。
- 上述 6 个 findings 已在同一 05A session 内全部修复并完成 targeted verification。
- Findings narrow re-review：P0 = 0、P1 = 0、P2 = 0；结论为 `PASS — M2.5-05A may proceed to full verify`。
- Full verify passed on macOS arm64：
  - frontend lint PASS
  - frontend typecheck PASS
  - frontend tests：4 files、57 passed
  - frontend production build PASS（Vite 8.1.5，20 modules transformed）
  - backend lint PASS
  - backend unit tests：989 passed
  - backend API tests：70 passed
  - backend static integration tests：58 passed
  - same-origin production smoke PASS：version consistency、frontend-ready/route boundaries、unknown API matrix、disabled Swagger OAuth redirect、built resource validation、asset/404 boundary 与 isolated temporary SQLite database 全部通过
  - `All configured verification steps passed.`
- M2.5-05A implementation、review、findings closure、narrow re-review、full verify、用户 commit 与 push 均 complete；05A 已正式冻结于 `e04873f`。
- 05A 完成后的下一代码单元是 M2.5-05B；其 contract repair 与 implementation 的实际完成状态分别记录如下。

### First M2.5-05B Frozen Contract Audit 与 pre-05B docs-only repair

- 首次 05B Frozen Contract Audit 从 clean `iteration-1 @ e04873f6f3c5e4d6597e091fd9aa843f94ff7391` 开始；local HEAD 与 `origin/iteration-1` 一致，`git diff --check` 通过，0001—0004 immutable SHA-256 全部匹配。
- Audit 确认五个 active blocker：DST ambiguous/nonexistent policy 缺失；05B optional omitted/null/canonical serialization semantics 缺失；business-string strict lexical/length contract 缺失；auxiliary operational time fields 无法仅靠 LocalTime 唯一表达；05B partial-union production publication boundary 不唯一。
- Audit 按工程规则 STOP，未产生代码、tests、migration、API、DB、projection、provider、frontend 或 docs 变化；没有开始 05B implementation。
- Pre-05B docs-only repair 随后冻结四个 exact matrices、omitted/null 等价与 canonical null dump、strict Unicode business strings、256/2000 limits、transport DST/instant chronology、lodging wall-clock chronology、三个 auxiliary fields deferred、05B 无 public partial union、05C 才发布完整 13-branch union、`kind` 与 common/details ownership。
- 该 docs repair 只涉及 `docs/PRODUCT_SPEC.md`、`docs/PLAN_M2_5.md`、`docs/PLAN_ITERATION_1.md`、`docs/DECISIONS.md`、`docs/TEST_PLAN.md`、`docs/STATUS.md`；没有代码、migration、dependency、lock 或 data 变化，也未运行 backend/frontend tests、production build 或 full verify。
- Docs adversarial review 首先发现 P1 × 1、P2 × 4；修复 optional/null internal provenance、authority wording、Unicode test durability 与 cross-subtype extra coverage 后，narrow re-review 以 P0 = 0、P1 = 0、P2 = 0 通过。
- Pre-05B contract repair 已由用户 commit + push 为 `c1c232ddbcee72175febcbfe5edf94e1570c0cbf docs: freeze 05B transport and lodging contract`。

### M2.5-05B — Transport + lodging concrete details

- **COMPLETE，已正式提交并 push**：05B 从 clean `iteration-1 @ c1c232ddbcee72175febcbfe5edf94e1570c0cbf` 开始；implementation、review、findings closure、full verify 完成后由用户提交并 push 为 `34c28aa7533071034d132701ee990af35d30ac33 feat: add transport and lodging event details`。Production 修改 `backend/app/models/events.py`，新增 `backend/tests/unit/test_event_transport_lodging_details.py`，并更新当时的 `docs/STATUS.md`。
- Production 只发布 `FlightDetails`、`TrainDetails`、`FerryDetails`、`LodgingDetails` 四个 concrete models，精确实现 frozen field matrices、required exact `kind`、`extra="forbid"`、strict Unicode business-string validation、optional omitted/null business equivalence，以及保留完整 field surface/null keys 的 canonical `model_dump(mode="json")`。05B 复用 05A `LocalDate`、`LocalTime`、`IanaTimezone`，没有发布 four-branch partial union。
- Transport chronology：`arrival_date < departure_date` 始终拒绝；任一 timezone 缺失时只做 date ordering；两端 timezone 均存在时 unique-resolve 两端并严格要求 arrival absolute instant 更晚。Ambiguous/nonexistent local time 均拒绝，incoming `time.fold` 不作为 disambiguation。Absolute instant 使用 boundary-safe exact integer scalar，不依赖可能溢出的 UTC datetime/float timestamp；year 1 与 year 9999 均支持。
- Lodging 使用冻结的 local wall-clock chronology；跨日不额外比较 clock，同日 checkout 必须严格晚于 check-in。Lodging 没有 timezone、DST resolution 或 duration。
- Initial adversarial review：P0 = 0、P1 = 0、P2 = 6。Findings 为 extreme datetime boundary、single-timezone DST coverage、unique `fold=1` coverage、per-subtype `kind` strictness coverage、Unicode original/code-point length durability、public partial-union structural-test durability。
- Findings closure 后首次 narrow re-review 只剩 P2-6 generic-wrapper scanner recursion/negative-control durability；修复后 final narrow re-review 为 P0 = 0、P1 = 0、P2 = 0，结论 `PASS — M2.5-05B may proceed to full verify`。
- Final targeted verification：
  - 05B focused：987 passed。
  - 05A regression：489 passed。
  - immutable 0003 + 0004 regressions：214 passed。
  - Ruff：PASS。
- Full verify passed on macOS arm64：
  - frontend lint PASS
  - frontend typecheck PASS
  - frontend tests：4 files、57 passed
  - frontend production build PASS（Vite 8.1.5，20 modules transformed）
  - backend lint PASS
  - backend unit tests：1976 passed
  - backend API tests：70 passed
  - backend static integration tests：58 passed
  - same-origin production smoke PASS：version consistency、frontend-ready/route boundaries、unknown API matrix、disabled Swagger OAuth redirect、built resource validation、asset/404 boundary 与 isolated temporary SQLite database 全部通过
  - `All configured verification steps passed.`
- 05B 没有 migration、Event persistence/API、projection、title derivation、fingerprint、provider/lookup、frontend、dependency、lock 或 data changes；0001—0004 保持 immutable，未创建 0005。
- 05B frozen semantics 保持不变。后续 M2.5-05C 的 audit、contract repair 与 implementation 实际状态单独记录如下。

### First M2.5-05C Frozen Contract Audit

- Audit 从 clean `iteration-1 @ 34c28aa7533071034d132701ee990af35d30ac33` 开始；local HEAD 与 `origin/iteration-1` 一致、divergence `0/0`、working tree clean，0001—0004 immutable hashes 全部匹配。
- Audit 确认七个 implementation blockers：05C business-string lexical contract未冻结；short/long semantic types与length未冻结；omitted/null/canonical serialization未冻结；`duration_minutes`/`reservation_status` scalar strictness未冻结；reservation status/details dependency未冻结；完整 union exact public name/publication mechanics未冻结；TEST_PLAN不足以形成durable 05C gate。
- 另确认 05B→05C publication-test evolution blocker：05B focused test中的exact global public Pydantic surface与no-public-four-branch-union scanner会合法阻止九个新models和完整union，必须在05C implementation按冻结规则做最小演化，不能削弱05B semantic tests。
- Audit 还识别到旧产品/05D文档仍使用 `not_reserved/confirmed` token，与待冻结的四token domain冲突；本 docs repair按最小范围统一为 `not_required/recommended/required/reserved`，并由D-039精确narrow-supersede旧wording。
- Audit 结论：`Ready to implement — NO`、`Ready for docs repair — YES`；按工程规则立即STOP，零文件变化，未开始05C implementation、05D、projection、persistence/API或title derivation。

### Pre-05C docs-only contract repair

- **COMPLETE，已正式提交并 push**：该 docs-only repair 通过 Frozen Contract Audit、adversarial docs review、finding closure 与 narrow re-review，最终由用户提交为 `f570b81bc276247a3e5ac9c7c641ef73b391ba2f docs: freeze 05C details and EventDetails contract`。
- Contract repair冻结exact nine matrices、strict exact `kind`、D-038 details-v1 string/null semantics扩展、name 256、long text 2000、strict positive duration、四个reservation tokens、唯一details→status dependency、LocalDate/LocalTime reuse、no timezone/chronology、private shared bases、common/Place/title/version boundaries，以及唯一public complete `EventDetails` exact 13-branch `kind` discriminator/no-fallback contract。
- TEST_PLAN升级为durable 05C gate，并冻结05B publication scanner的最小演化与05B semantic non-regression；D-039记录supersession边界。`PLAN_ITERATION_1.md`只修复active pre-05B stale state，保持05C→05D roadmap不变。
- 该 checkpoint 只修改六份允许的 docs；未修改code/tests/migrations/frontend/dependencies/locks/data，也未运行backend/frontend tests、build或`./scripts/verify.sh`。05C implementation 随后从该 clean baseline 独立开始。

### M2.5-05C — Activity + dining + other details + complete EventDetails union

- **COMPLETE，review PASS，full verify PASS，已正式 commit/push**：05C 从 clean `iteration-1 @ f570b81bc276247a3e5ac9c7c641ef73b391ba2f` 开始；implementation、formal adversarial review、P1 strict-token finding closure、narrow re-review 与 full verify 完成后，由用户提交并 push 为 `3e5b57677b04495bfea6eae6561723ef837c7191 feat: add activity dining and other event details`。当前 HEAD 与 `origin/iteration-1` 均为该 commit。
- Production 新增九个 concrete details models：`AttractionDetails`、`CheckInSpotDetails`、`ExperienceDetails`、`BreakfastDetails`、`LunchDetails`、`DinnerDetails`、`CafeDetails`、`OtherDiningDetails`、`OtherDetails`。Activity、Dining 与 Other 各自保持冻结的 exact field matrices、required/nullable boundary 与 `extra="forbid"`。
- 唯一 public complete details alias 为 `EventDetails`；它使用 exact `kind` discriminator，并恰好包含 05B 四个与 05C 九个 concrete branches，共 13 branches。没有发布 secondary details alias、public adapter、validator singleton 或 kind→model registry。
- 05C details 复用 05A `LocalDate`/`LocalTime`；business strings 为 strict Unicode nonblank、raw-preserving，`name` 最长 256 code points，`reservation_details`/`recommended_dishes` 最长 2000 code points。Activity/Other 的 `duration_minutes` 是 optional nullable strict positive integer且无任意上限。
- Activity/Dining 的 `reservation_status` 仅允许 `not_required`、`recommended`、`required`、`reserved`；唯一 cross-field invariant 是 non-null `reservation_details` 要求 non-null `reservation_status`。05C 不包含 timezone、DST、chronology、derived end time、`time_mode` 或 projection behavior。
- 05B publication-sensitive tests 做了冻结允许的最小演化，以允许 canonical `EventDetails` 与九个新 models，同时继续拒绝 partial/secondary/wrapped public details unions；05B business、chronology、DST、serialization 与 exact matrix semantics 未删除、放宽或改变。
- Formal adversarial review 首先得到 P0 = 0、P1 = 1、P2 = 0。P1 finding：bare `Literal` 会接受 equality-compatible non-string Python objects，例如 `collections.UserString("flight")`、`UserString("attraction")` 与 `UserString("reserved")`，影响 05B direct kind、`EventDetails` union、05C kind 与 `reservation_status`；这是 05B frozen strictness regression 与 05C strict-token bypass，不是 P2-only finding。
- Strict-token finding 使用 private `_StrictKindDetailsBase` discriminator-compatible raw-kind guard 与 strict `_ReservationStatus` raw string gate 修复，并新增 test-owned `UserString` durable regressions。修复保留正常 Python/JSON token、真实 `str` subclass、direct/union error safety、`kind` discriminator 与 exact 13 schema mappings。
- P1 narrow re-review：P0 = 0、P1 = 0、P2 = 0；结论 `PASS — M2.5-05C may proceed to full verify`。关键验证为 05B direct UserString 4/4 rejected、05C direct 9/9 rejected、`EventDetails` all 13 rejected、Activity/Dining reservation UserString rejected，同时真实 `str` subclasses 与正常 Python/JSON strings 保持 accepted。
- Final targeted verification：
  - 05B focused：999 passed（05B-before-05C baseline 为 987；增加来自合法 publication controls 与四个 UserString strict regressions，没有删除或放宽 05B semantics）。
  - 05C focused：1013 passed。
  - 05A regression：489 passed。
  - immutable 0003 + 0004 regressions：214 passed。
  - Ruff：`All checks passed!`
- Full `./scripts/verify.sh` passed on macOS arm64：
  - frontend lint PASS
  - frontend typecheck PASS
  - frontend tests：4 files、57 passed
  - frontend production build PASS（Vite 8.1.5，20 modules transformed）
  - backend lint PASS
  - backend unit tests：3001 passed
  - backend API tests：70 passed
  - backend static integration tests：58 passed
  - same-origin production smoke PASS：application/OpenAPI/health version consistency、startup frontend-ready snapshot与route boundaries、unknown `/api` route matrix、disabled Swagger OAuth redirect、real Vite resource boundary、built JS/CSS与missing-asset 404、isolated temporary SQLite database 全部通过
  - verify warnings：无
  - `All configured verification steps passed.`
- 最终 05C scope 仅为 `backend/app/models/events.py`、`backend/tests/unit/test_event_transport_lodging_details.py`、`backend/tests/unit/test_event_activity_dining_other_details.py` 与本 `docs/STATUS.md`。没有 migration、API、DB writer、projection、provider、frontend、dependency、lock 或 production/QA data changes；0001—0004 保持 immutable，未创建 0005。
- 05C 未实现 time derivation、`time_mode`、projection generation、schedule mutation、Event persistence/API、title derivation、fingerprint、provider/lookup 或 frontend workflow；这些 exclusions 在提交后保持不变。

### First M2.5-05D Frozen Contract Audit

- Audit 从 clean `iteration-1 @ 3e5b57677b04495bfea6eae6561723ef837c7191` 开始；local HEAD 与 `origin/iteration-1` 完全一致、divergence `0/0`、working tree clean，0001—0004 immutable hashes全部匹配。
- Audit 确认 05D business truth table、existing `TimeMode` 三值、no duration-derived end、no timezone/DST work、no projection descriptor generation、no persistence/mutation以及06对role/day/planned-time/place mapping的ownership基本冻结。
- Audit 确认 implementation blockers仍为：callable module/publication surface、exact signature、validated input domain、return shape、subtype/details composition mismatch ownership、invalid runtime input/error model，以及不足以 durable锁定这些边界的 TEST_PLAN。多个合理实现会产生不兼容 public API或composition behavior。
- Audit 结论：`Ready to implement — NO`、`Ready for docs repair — YES`。按 hard gate立即STOP且零文件变化；未开始05D implementation、06、projection、persistence/API或任何 code/test/migration修改，也未运行full verify或执行Git写操作。

### Pre-05D docs-only contract repair

- **COMPLETE，已正式提交并 push**：首次 formal adversarial docs review 从 actual working-tree patch 得到 P0 = 0、P1 = 0、P2 = 7；七项定向修复后的首次 narrow docs re-review确认 original 7 P2均 CLOSED，但发现 new P0 = 0、new P1 = 0、new P2 = 3。第二轮定向修复与 second narrow re-review 最终确认全部 findings CLOSED、P0 = 0、P1 = 0、P2 = 0；用户随后提交并 push 为 `750e1c9735da3ccc7299ab0f9e6618fabc35e129 docs: freeze 05D time mode derivation contract`。
- Original seven findings类别为：closed exact-class/subclass input boundary、signature reflection durability、milestone-scoped public-surface review gate、foreign typed model与valid-looking raw mapping rejection fixtures、Activity/Dining midnight两条status路径，以及把不可观察的source-syntax overfreeze改为可观察presence semantics。First narrow re-review新增三项P2：mandatory STATUS closeout与two-file implementation scope冲突、Activity/Dining no-time五status矩阵不完整、subclass rejection只覆盖Flight而非13/13。
- D-040 现冻结唯一 public callable `app.models.events.derive_time_mode`、normal positional-or-keyword且无default的exact signature、正常validated closed exact-13 details input、subclass/foreign/raw `TypeError`、existing `TimeMode` return、pure total-function contract与no common Event/no subtype mismatch boundary。
- D-040完整重申13 subtype truth table、`None` iff semantic absence/任一valid `LocalTime` present（包括midnight）、no-time + reserved precedence、reservation text/dishes/duration irrelevance、no cross-midnight/end/timezone/DST work，并把role/Day/planned times/Place/projection identity/order/reconciliation明确留给06及后续 service；不再把具体`is not None` source syntax设为normative。
- `PLAN_M2_5.md` 现区分05D lifecycle scope：从implementation到full verify PASS恰为`backend/app/models/events.py`与`backend/tests/unit/test_event_time_derivation.py`两份且STATUS不动；final review零finding且full verify PASS后必须做`docs/STATUS.md`-only closeout，最终commit expected scope恰为这三份，其他docs仍禁止。
- `TEST_PLAN.md` 已从两行 high-level summary升级为durable callable/exact-signature、exact-13/full-matrix gate，包括13/13 subclass、foreign/valid-looking raw rejection、Activity `3×10`与Dining `5×10`完整time-presence×五status矩阵、Other matrix、transport timezone irrelevance、duration/cross-midnight、pure/input unchanged、no mismatch与no06 behavior。Expected values与allowed exact classes必须test-owned，不得从production mapping/union reflection生成；新增public surface exclusions由05D production-diff review而非永久module snapshot拥有。
- 本 checkpoint 默认保持 `PRODUCT_SPEC.md` 不变，因为 active product-level truth table没有矛盾；只修改 `DECISIONS.md`、`PLAN_M2_5.md`、`PLAN_ITERATION_1.md`、`TEST_PLAN.md` 与本 `STATUS.md`。不修改code/tests/migrations/frontend/dependencies/locks，不创建0005，不运行tests/Ruff/build/full verify，也不接触production/QA data。

### M2.5-05D — derive TimeMode from EventDetails

- **COMPLETE，已正式commit/push**：05D从clean baseline`750e1c9735da3ccc7299ab0f9e6618fabc35e129 docs: freeze 05D time mode derivation contract`开始；implementation、targeted verification、formal adversarial review、test-only finding closure、narrow re-review、full verify与STATUS closeout均已完成。用户已提交并push为`29daccbf76f6297d23cc219e8cbf0ff09a9b6bc2 feat: derive event time mode`；该commit是pre-06 authoritative baseline，06仍**NOT STARTED**。
- Production 在 `app.models.events` 新增唯一 public callable `derive_time_mode(details: EventDetails) -> TimeMode`，复用现有 `app.models.core.TimeMode`。输入域是正常 validation path 产生的 exact 13 concrete runtime classes；subclass、foreign model 与 raw input 均以 `TypeError` 拒绝，不做 coercion 或重新 validation。
- Derivation 是 deterministic、side-effect-free pure domain function：transport 与 lodging 固定为 `fixed`；activity/dining 在无时间时为 `flexible`，有时间且 `reserved` 为 `fixed`，有时间且其他合法 status 为 `suggested`；other 无时间为 `flexible`、有时间为 `suggested`。midnight 是 present time；reservation details、recommended dishes、duration、date span、timezone 与 DST 不改变 mode。
- 05D 没有新增 client-writable `time_mode`，没有生成 projection、planned time、Day/Place mapping或identity/order/reconciliation，也没有实现 persistence、API、provider、title/fingerprint或frontend；这些边界继续属于06或后续 milestone。
- Final targeted verification：05D focused 136 passed；05A regression 489 passed；05B regression 999 passed；05C regression 1013 passed；immutable 0003 + 0004 focused regressions 214 passed；Ruff `All checks passed!`。
- Formal adversarial review 初始结果为 P0 = 0、P1 = 0、P2 = 3；findings 为 `reservation_details` irrelevance durability、Activity no-time + positive duration durability，以及 populated optional-field purity durability。修复只增强 `backend/tests/unit/test_event_time_derivation.py`，未修改 production；narrow adversarial re-review 最终确认三项 CLOSED、P0 = 0、P1 = 0、P2 = 0，结论为 `PASS — M2.5-05D may proceed to full verify`。
- Full `./scripts/verify.sh` 单次运行在 macOS arm64 上 exit code 0：
  - frontend lint PASS
  - frontend typecheck PASS
  - frontend tests：4 files、57 passed
  - frontend production build PASS（Vite 8.1.5，20 modules transformed）
  - backend lint PASS
  - backend unit tests：3137 passed
  - backend API tests：70 passed
  - backend static integration tests：58 passed
  - same-origin production smoke 7/7 PASS：application/OpenAPI/health version consistency、startup frontend-ready snapshot与route boundaries、unknown `/api` route matrix、disabled Swagger OAuth redirect、real Vite resource boundary、built JS/CSS与missing-asset 404、isolated temporary SQLite database
  - warnings：无
  - `All configured verification steps passed.`
- 05D final commit scope仅为`backend/app/models/events.py`、新增`backend/tests/unit/test_event_time_derivation.py`与当时的`docs/STATUS.md`；没有migration、API、DB、projection、provider、frontend、dependency、lock或production/QA data changes。0001—0004保持immutable，未创建0005。

### First M2.5-06 Frozen Contract Audit

- Audit从clean`iteration-1 @ 29daccbf76f6297d23cc219e8cbf0ff09a9b6bc2`开始；local HEAD与`origin/iteration-1`一致、divergence`0/0`、working tree clean，0001—0004 immutable hashes全部匹配。
- Audit确认06的high-level responsibility——把validated canonical Event纯函数式转换为deterministic desired projection plan——已经基本存在；但production module/public callable/signature、exact input/output、descriptor fields、Day/Place mapping、planned start/end、duration/cross-midnight、composition/ID/order/reconciliation ownership、warning/error、output ordering、durable TEST_PLAN、exact files与closeout lifecycle仍未冻结到唯一实现。
- Audit结论：`Ready to implement — NO`、`Ready for docs repair — YES`。该audit按hard gate正确STOP且零文件变化；未修改code/tests/migrations/docs，未创建0005，未运行tests/Ruff/build/full verify，未执行Git写操作，也未开始06或07。

### Pre-06 docs-only projection contract repair

- **CURRENT，same-session finding fixes prepared；awaiting narrow adversarial docs re-review**：本checkpoint仍以`29daccb`为authoritative Git baseline，只修改`docs/PRODUCT_SPEC.md`、`docs/DECISIONS.md`、`docs/PLAN_M2_5.md`、`docs/PLAN_ITERATION_1.md`、`docs/TEST_PLAN.md`与本`docs/STATUS.md`。06 implementation与07均未开始。
- D-041新增为06 engineering/domain authority，冻结唯一module`app.event_projections`、immutable slotted dataclass`ProjectionDescriptor`、exact six fields、exact `derive_projection_plan` signature、closed exact-13 input、tuple output/order、Day/Place mapping、all-`planned_end=None`、no-duration-end、local wall-clock、TimeMode single source、pure/error boundary与07B/07C/08A ownership。
- PRODUCT_SPEC只补齐13 subtype的role/date/start/end/place产品mapping、missing Place absent、missing required Day reject、pair order、local wall-clock、all planned_end NULL与duration/cross-midnight semantics；Python module/signature/dataclass只存在于engineering/test layers。
- Warning hard gate未触发：active product contract只要求保存前preview在任一endpoint timezone缺失时显示“时间顺序未验证”，没有要求06返回warning。该requirement完整保留并明确由07B preview/service response拥有；06只返回descriptor tuple，不新增warning/result wrapper。M5 reconciliation warning/conflict保持原owner。
- `PLAN_M2_5.md`删除“或等价小型模块”，冻结06 implementation/review期exact files为`backend/app/event_projections.py`与`backend/tests/unit/test_event_projection_plan.py`；07B拥有composition、Day/Place resolution与warning，07C拥有initial projection UUID/event link/position，08A拥有ID reuse/new role allocation与reconciliation。
- `TEST_PLAN.md`把原high-level Projection engine摘要升级为durable06 focused gate：public signature、dataclass fields/types/frozen+slots、test-owned13 matrix、three transport same/cross、lodging、nine activity/dining/other branches、Day/Place/duration/TimeMode/closed-domain/purity/error/static exclusions，以及two-file→STATUS-only closeout lifecycle。07B warning matrix独立保留。
- `PLAN_ITERATION_1.md`与本STATUS同步真实状态：05D COMPLETE/committed/pushed于`29daccb`，首次06 audit为zero-change STOP，当前pre-06 contract repair，06/07 NOT STARTED；roadmap顺序未重排。
- Formal adversarial docs review已从actual working-tree docs得到`P0=0, P1=1, P2=5`，decision为`FAIL — docs findings must be fixed before commit`。P1是create-path canonical title derivation在07B/07C间owner不唯一；五项P2依次为`Annotated` hints未保留extras、slots gate可被non-slotted frozen dataclass绕过、descriptor constructor runtime-validation boundary未裁决、Activity/Other缺no-time+duration组合、warning matrix缺same-day/cross-day维度。
- 本same-session fix只冻结07B derive/07C persist-only title layering、`include_extras=True` hints、无`__dict__`与exact`__slots__`机械门、trusted dataclass no-runtime-schema boundary、两组no-time duration cases和warning date-span dimension；findings尚未声明CLOSED，等待narrow adversarial docs re-review确认。本checkpoint不修改production code、tests、migrations、frontend、dependencies/locks或data，不创建0005，不运行pytest/Ruff/build/`./scripts/verify.sh`，不执行`git add/commit/push`；在narrow review/用户提交与新clean baseline之前不得开始06 implementation。
- 本checkpoint允许的docs validation实际结果：`git diff --check` PASS；`git status --short --branch`、`git diff --stat`与`git diff --name-only`均确认working diff恰好是上述六份docs；`git ls-files --others --exclude-standard`为空；HEAD与`origin/iteration-1`仍为`29daccb`且divergence`0/0`；0001—0004 final SHA-256再次逐项匹配冻结值。

### M2.5-06 — Pure Event Projection Plan

- **COMPLETE，awaiting manual commit/push**：06从clean`iteration-1 @ 813f2dfa6310be744d53852b582e58222f585cbc docs: freeze pure event projection plan contract`开始；implementation、targeted verification、formal adversarial review、test-only finding closure、narrow re-review与full verify均已完成。当前HEAD与`origin/iteration-1`仍是该pre-06 contract checkpoint；06 implementation尚未commit或push，07 **NOT STARTED**。
- Production新增`app.event_projections`，只定义frozen/slotted `ProjectionDescriptor`与`derive_projection_plan`。它对exact13 `EventDetails`纯推导ordered immutable descriptor tuple：Day mapping由caller提供，缺失required anchor Day为`ValueError`；Place `None`原样保留且无fallback；`TimeMode`唯一来自`derive_time_mode`；所有`planned_end=None`，duration不推导schedule；不含DB/API/`ItineraryItem`、title/warning、ID/`event_id`、position/`order_version`或reconciliation。
- Final targeted verification：06 focused `138 passed`；05D regression `136 passed`；immutable 0003 + 0004 focused migration regression `214 passed`；Ruff `All checks passed!`。
- Formal adversarial review初始为P0=0、P1=0、P2=2：九个Activity/Dining/Other branches的absent-time durability不完整，以及Activity/Other present-time duration的None/positive/large完整descriptor-tuple equivalence不完整。修复仅增强`backend/tests/unit/test_event_projection_plan.py`；narrow adversarial re-review确认P2-1、P2-2均CLOSED，new P0=0、P1=0、P2=0，结论为`PASS — M2.5-06 may proceed to full verify`。
- Full `./scripts/verify.sh` 单次运行在macOS arm64上exit code 0：frontend lint PASS、typecheck PASS、tests 4 files/57 passed、production build PASS（Vite 8.1.5，20 modules）；backend lint PASS、unit `3275 passed`、API `70 passed`、static integration `58 passed`；same-origin production smoke 7/7 PASS（application/OpenAPI/health version consistency、startup frontend-ready snapshot与route boundaries、unknown `/api` route matrix、disabled Swagger OAuth redirect、verified Vite `/assets/` resources、built JS/CSS与missing-asset 404 boundary、isolated temporary SQLite database）。warnings：无；`All configured verification steps passed.`
- 06 implementation scope仅为新增`backend/app/event_projections.py`与`backend/tests/unit/test_event_projection_plan.py`，再加本STATUS-only closeout；没有migration、API、DB、provider、frontend、dependency、lock或production/QA data changes。`0001`—`0004`保持immutable，未创建`0005`。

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

- M2 基线行为未改变；M2.5-04A 的 immutable `0003` 与 M2.5-04B 的 immutable `0004` 已把当前 production migration chain 推进为 `0001 → 0002 → 0003 → 0004`，`current_version=4`。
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

- M2.5-05A Common Event Python models已提交并冻结于`e04873f`；05B transport/lodging details冻结于`34c28aa`；05C activity/dining/other details与完整`EventDetails`冻结于`3e5b576`；05D pure TimeMode derivation已提交并冻结于`29daccb`。06 pure projection plan已complete并awaiting manual commit/push；后续Event API、complete role-set state machine、projection reconciliation、`event_managed` legacy API guard、category wizard和legacy/Event mixed timeline均未实现。AMap/manual Place provider业务逻辑、API和UI仍未实现。当前没有production Event writer，也没有实际创建projections。
- M3 任意位置插入、触摸拖动、上移/下移、完整顺序提交和旧 `order_version` 冲突拒绝。
- 跨日期移动及两日版本校验。
- 状态修改、评分、体验备注和跳过原因流程；M2 只读取已有状态用于显示进度和下一站。
- DayNote、AlternativeItem、地图、路线、完整地点库写入/搜索和复制。
- JSON 导入导出、正式云南种子和开发演示数据。
- 图片、PWA、离线、GPS、账号、权限、Docker 或云部署配置。

## 下一次会话唯一建议任务

当前唯一下一动作是用户在普通终端手动commit并push已完成的M2.5-06；预期commit scope恰为`backend/app/event_projections.py`、`backend/tests/unit/test_event_projection_plan.py`与`docs/STATUS.md`。建议commit message：`feat: add pure event projection plan`。commit/push后，后续session才从新的clean baseline开始M2.5-07 audit；当前不得开始07。Codex不执行Git写操作。
