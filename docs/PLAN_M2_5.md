# TripTrack M2.5 详细实施计划

## 文档信息

- 状态：已通过 planning/review gate 并冻结执行；M2.5-01、02、03、04A、04B、05A、pre-05B contract repair、05B、pre-05C contract repair、05C、pre-05D contract repair 与 05D 均已完成并提交。05D 已正式 commit/push 为 `29daccbf76f6297d23cc219e8cbf0ff09a9b6bc2 feat: derive event time mode`。首次 06 Frozen Contract Audit 得到 `Ready to implement — NO`、`Ready for docs repair — YES` 且零文件变化；当前只进行 pre-06 docs-only contract repair，06 implementation 尚未开始，07 尚未开始。
- 日期：2026-08-25。
- 基线分支：`iteration-1`。
- 当前 authoritative Git 基线：`29daccbf76f6297d23cc219e8cbf0ff09a9b6bc2 feat: derive event time mode`；local HEAD 与 `origin/iteration-1` 一致，divergence `0/0`。
- 已完成执行单元：M2.5-02、M2.5-03、M2.5-04A、M2.5-04B、M2.5-05A、M2.5-05B、M2.5-05C、M2.5-05D。
- 下一 implementation unit：本次 pre-06 docs repair 必须先通过 formal adversarial docs review、由用户提交，且新的 implementation session 从 clean baseline 开始；之后唯一代码单元是 M2.5-06 — Pure projection generation engine。不得在本 docs checkpoint 开始06，也不得提前开始07。
- 需求源：`docs/PRODUCT_SPEC.md` 1.1。
- 上层路线：`docs/PLAN_ITERATION_1.md` 与 `docs/ROADMAP.md`。
- 适用范围：只适用于 M2.5；不得据此开始 M3 或 Iteration 1.5。

本文件是 M2.5 唯一详细可执行计划。上层文档定义稳定产品合同和里程碑归属，本文件定义一次 session 可实现、测试、review 和提交的最小执行单元。

## 1. 目标与范围

M2.5 在冻结的 M2 与尚未开始的 M3 之间，引入：

- Manual-first `TripEvent` canonical business entity。
- 一个或多个按日 `ItineraryItem` projections。
- Category/subtype-specific 手工创建、编辑和删除。
- 保存前 projection review 与原子 mutation。
- UI 隐藏、后端推导的兼容 `time_mode`。
- AMap 地点搜索、选择、详情确认、Place 创建或复用。
- Manual Place fallback 与 future Google Place provider 边界。
- Legacy M2 item 与 Event-backed projection 共存。

所有类别必须在没有交通班次 provider、没有 AMap Key 或 AMap 暂时失败时，仍可通过手工填写完成核心 Event CRUD。

## 2. 明确不做

- Flight、Train、Ferry 自动识别。
- Transport lookup API、adapter、前端入口或 fake provider infrastructure。
- 12306、票务网站或其他未授权网页抓取。
- 管理员 Dashboard、admin auth、CSRF、secret file、网页 Key CRUD 或 key rotation。
- Google 实际请求。
- 任意位置插入、完整排序、拖动和 projection 手工跨日期移动。
- 地图、每日 notes、alternatives、图片、PWA 或 Iteration 1.5 产品化。
- 修改冻结的 `0001_core_schema.sql`、M1/M2 既有响应 shape 或 legacy item 语义。

## 3. Session、review 与提交规则

1. 每次 Codex session 只能选择下文一个最小单元。带字母的子里程碑也是独立单元。
2. 不得把 04A/04B、05A—05D、07A—07D、08A/08B、10A—10F、11A/11B/11C1/11C2/11D—11F 或 12A—12F 合并到一个 session。
3. 一个单元内固定执行：实现 → 定向测试 → `/review` → 同 session 修复 → 重跑定向测试 → 完整 `./scripts/verify.sh`。
4. Review 发现的问题必须在当前 session 修复；不得带着失败进入下一单元。
5. Codex 不执行 Git 写操作。验证和 review gate 通过后，由用户在普通终端提交。
6. 用户提交当前单元后，下一单元必须在新的 Codex session 开始。
7. 每次开始都按 `AGENTS.md` 读取需求源、当前计划、STATUS、DECISIONS 并汇报 `git status`。
8. 自动测试只使用临时数据库；不得读取或修改 `data/phone-qa.db`，不得创建或写入 `data/travel.db`。

## 4. 全局冻结合同

### Manual-first 与分类

- `transport`：`flight`、`train`、`ferry`。
- `lodging`：`lodging`。
- `activity`：`attraction`、`check_in_spot`、`experience`。
- `dining`：`breakfast`、`lunch`、`dinner`、`cafe`、`other_dining`。
- `other`：`other`。

所有 subtype 先完成手工模式。产品级 Event facts 与 requiredness 的唯一需求源是 `PRODUCT_SPEC.md` 的“Category/subtype 与字段合同”；本计划不增加另一套产品事实。为消除 storage/domain ambiguity，本计划分别冻结 05A common ownership、05B transport/lodging 与 05C activity/dining/other concrete details exact surface，测试计划据此验证各层映射。AMap 只增强 Place 选择，不得成为 Event 保存的硬依赖。

Event 创建成功后 category/subtype 不可变。Create wizard 可以在提交前切换类型并确认丢弃不兼容 draft 字段；Edit wizard 固定 persisted category/subtype，只编辑该 subtype 的业务字段，不提供类型转换。需要改变类型时由用户新建正确 Event，再明确确认删除旧 Event；update API 对类型变化零写入并返回 08A 冻结的结构化 immutable error。

### Legacy compatibility

- 既有 M2 item 保持 `event_id=NULL`，不自动转换或推断。
- Legacy item 继续通过冻结 API 创建、读取、编辑和删除。
- Event-backed projection 不允许通过 legacy item mutation 单独编辑或删除，返回结构化 `event_managed` 冲突。
- 该 guard 必须位于数据库 mutation 边界，并在任何 Event create API 能写入 projection 之前完成。
- 新数据库列不得改变 M1/M2 exact response shape；扩展表读取必须使用明确列清单。

### Time mode

- Transport projection：`fixed`。
- Lodging check-in/check-out：`fixed`。
- Activity/dining 的 `reservation_status=reserved` 且有具体时间：`fixed`。
- Activity/dining/other 有时间但不是硬预约：`suggested`。
- 无时间：`flexible`。

新 Event API 不接收用户选择的 `time_mode`；新 UI 不显示 `time_mode` 或枚举名称。

### Projection

- 同日 transport：`single`。
- 跨日 transport：`departure` + `arrival`。
- Lodging：始终 `check_in` + `check_out`。
- Activity/dining/other：`single`。
- M2.5 Event-backed projection 的 `planned_end` 全部固定为 `NULL`；`duration_minutes` 不派生 end、Day、warning 或额外 projection。
- 缺少对应 Place relation 时 projection `place_id=NULL`，不 fallback、不猜测，也不因 Place 缺失而拒绝纯计划。
- 新 projection 只追加到 Day 尾部。
- 一次 Event mutation 对每个受影响 Day 的 `order_version` 至多递增一次。
- 任一 Event 日期超出 Trip 或缺少对应 Day：整体原子拒绝，不自动扩展 Trip。

同日 transport 的冻结兼容编码是：`event_role=single`，`planned_start` 使用出发端当地时间，`planned_end=NULL`，展示标题包含完整 origin → destination，legacy `place_id` 精确使用 `origin_place_id`，该 relation 为 `NULL` 时保持 `NULL`；到达日期/时间、destination 和两端 timezone 通过 canonical Event metadata 暴露给 enhanced timeline。新 UI 必须用该 metadata 展示完整起止信息，旧 legacy Day DTO 仍须安全解码此 projection。

跨日 transport 的 `departure` projection 只用出发端当地时间作为 `planned_start` 并精确使用 `origin_place_id`，`arrival` projection 只用到达端当地时间作为 `planned_start` 并精确使用 `destination_place_id`；二者 `planned_end=NULL`，tuple/preview semantic order固定为`departure → arrival`。`departure_date`/`arrival_date` 均为各端当地日期：到达日期早于出发日期或 timezone 非法时由 D-038 validation拒绝；两端 IANA timezone 都存在时，实际 arrival instant 必须严格晚于 departure instant，否则同样由D-038拒绝。任一 endpoint timezone缺失时不得按当地钟面大小推断实际先后，07B preview/service无论钟面正序或倒序都必须给出“时间顺序未验证”warning；06纯plan只返回descriptor tuple，不返回warning，且任何路径不得伪造duration。

Projection reconciliation 必须保持稳定 identity：role 不变时保留 ID；`single → departure + arrival` 时原 single ID 改作 departure，并新建 arrival；`departure + arrival → single` 时保留 departure ID 改作 single，并删除 arrival；lodging 普通日期编辑保留各自 check-in/check-out ID。禁止随机删除全部再创建全部。M5 引入 projection-level 用户状态后，若 reconciliation 将删除带非默认状态的数据，默认返回结构化 warning/conflict；只有显式用户确认后才可重置，且具体确认 UX 必须在 M5 前冻结。

M2.5 update/reconciliation 的 position 算法冻结为以下确定序列；“position preservation”统一表示 deterministic compaction 后的 stable relative ordering，不表示保留原 numeric position：

1. **Snapshot**：对每个受影响 Day 取得 mutation 前的 authoritative ordered sequence。
2. **Remove leaving projections**：移除 reconciliation 后不再属于该 Day 的当前 Event projections。Unrelated legacy items、unrelated Event projections 和仍留在该 Day 的 retained projections 保持原相对顺序；`single↔departure` 的固定 ID remap 仍属于 retained identity，角色名变化本身不改变相对次序。
3. **Compact survivors**：按上述相对顺序稳定压缩 survivors 为 `0..n-1`。例如 `check_in@0, check_out@1` 中 check-in 离开后，check-out 保留 ID 和相对位置，但 numeric position 确定性变为 0；这不违反 retention。
4. **Insert incoming/new projections**：retained ID 跨 Day 进入或 new ID/role 一律追加到目标 Day 当前 survivors 尾部，不复用旧 Day numeric position。`single → departure + arrival` 中 retained departure 按其目标 Day 处理，新 arrival 追加 arrival Day；反向 transition 的 retained single 同理。多个 projections 同时进入同一 Day 时形成连续 tail block，并按 semantic role order 排列；当前 lodging 为 `check_in → check_out`，同日 transport 始终是 single。
5. **Lodging semantic repair**：reconciliation 后同 Day 的 lodging roles 必须满足 `index(check_in) < index(check_out)`。若一个 role 原本留在该 Day、另一个进入，且简单尾部插入会反转顺序，则保留两个 IDs，从 survivors 取出 retained lodging role，并将两条一起作为 `check_in → check_out` 连续 tail block 插入；其余 survivors 相对顺序不变。若两个 roles 原本都在该 Day且此次 membership 都未变化，则保持其相对于 survivors 的原有合法顺序，不要求相邻，numeric positions 可因其他 item 离开而压缩。
6. **Final normalization**：每个 item 恰有一个 position，最终 positions 严格连续，所有 unaffected/surviving items 的相对顺序保持。只有实际发生 membership/order 变化的 Day 才递增 `order_version`，一次 mutation 对每 Day 至多一次；内容-only update 不增版。
7. **Conflict**：schedule-changing 08A 请求必须携带 old/new Day union 的 exact expected Day versions；任何 Event/Day version conflict 使 Event、projections、positions 和所有 Day versions 零写入。

### Place provider

- 当前实现：`amap`、`manual`。
- 未来边界：`google`，M2.5 不发送请求。
- Provider/ref 用于复用；不得按名称自动合并。
- Manual Place 使用 Event mutation 中的嵌套 `ManualPlaceDraft`，以客户端稳定 Place UUID 作为幂等身份，固定 `source_provider=manual`、`source_ref=NULL`、`needs_location_review=true`；不提供独立 public manual Place POST。
- AMap 的稳定客户端输入只有 tagged `ProviderPlaceSelection {provider=amap, source_ref}`。Frontend search/detail 字段只是 display hints，不是 authoritative persistence input；名称、地址、坐标、provider metadata 和 review 状态必须由后端按 ref 重新解析。
- 精确且有效、经服务器验证的 AMap POI 可以设置 `needs_location_review=false`。
- 保留并兼容 `amap_poi_id`；不得放入未来 Google reference。
- 保存并校验 coordinate system；不得静默转换未知体系。
- AMap 导航只接受 `coordinate_system=gcj02`；`unknown`、未经批准转换的 `wgs84`、缺失/越界坐标或待复核地点均不得生成导航 URL。
- AMap Web Service Key 仅通过环境变量使用，不进入 API 响应、日志、旅行 JSON 或前端 bundle。

保存 AMap selection 时，后端必须先在任何 SQLite write transaction 之外使用服务器 Key 调用 AMap 官方详情能力，验证 returned ref、必需字段和合法坐标，再生成 `amap/ref/gcj02` normalized candidate；只有完整精确 POI 可为 review=false。网络结束后才开启 SQLite 事务并原子 create/reuse Place、Event、projections、positions 和 Day versions。Timeout、auth/quota、missing/malformed POI、ref mismatch 或非法坐标返回结构化 provider error且全部 DB 零写入；不得在 write lock 内联网或信任客户端伪造字段。

0002 的 legacy backfill 使用冻结的非破坏性策略，并把 provider identity 与 coordinate trust 分开。非重复且非空的 `amap_poi_id` 回填为 authoritative AMap identity；重复非空值按 `created_at`、再按 `id` 选择唯一 authoritative AMap row；其余 duplicate 及所有没有非空 POI ID 的 row 保留全部字段、ID、旧 POI ID 和引用，但使用 manual identity、`source_ref=NULL`。只有 authoritative AMap provider/ref 参与本版本唯一约束。

若 0001 row 在 migration 前具有合法成对坐标且 `needs_location_review=false`，无论它最终是 AMap identity、无 POI 的 manual identity，还是重复组中被降级的 manual identity，均回填 `coordinate_system=gcj02` 并保持 review=false，以保留冻结 M2 已用于 Gaode 导航的行为。Migration 前 review=true、坐标缺失/不成对/非有限/越界的 row 则使用 `coordinate_system=unknown`、review=true，不得因存在 POI ID 被升级为可信坐标。该 legacy compatibility 不适用于新建 `ManualPlaceDraft`；后者仍固定 manual/null ref/review=true。

## 5. Schema 设计边界

M2.5 的冻结设计是：

- `trip_events` 保存跨 subtype 共用的关系型 canonical 字段。
- subtype-specific 字段使用带版本的 `details_json`。
- `trip_events` 必须为不可变的 `create_fingerprint` 与正整数 `create_fingerprint_version` 提供存储位置；普通 Event edit、schedule mutation 和 projection status mutation 均不可修改。
- 05A common/base DTO 不包含 details。05B 只发布 flight/train/ferry/lodging 四个 concrete details models，不发布任何 four-branch partial production union；05C 完成另外九个 concrete models 后，只发布唯一公共完整 13-branch strict discriminated union `EventDetails`。所有 DTO 拒绝额外字段。
- 数据库验证 `json_valid`，并保持 details kind 与 Event subtype 一致。
- 不保存外部 provider 原始 payload。
- `price_amount` 使用非负十进制且不使用 float；与 currency 必须成对出现。
- `duration_minutes` 使用正整数。
- Legacy rows 保持 `event_id=NULL`。

本文件不重新生成或解释具体 SQL。M2.5-03、04A、04B 的对抗式 schema review 已完成，最终 `0002`、`0003`、`0004` 均已提交并 immutable；它们的实际字段、FK、index、CHECK 与 trigger 是 physical persistence contract，后续单元不得回改。

Create fingerprint 是 versioned request canonicalization contract，不是 migration version。执行映射固定为：07C/07D 首先交付 `v1`（无 Place或 existing Place only）；11C1 实现但不启用 `v2` ProviderPlaceSelection canonicalizer，11C2 完成服务端信任链与持久化后才允许 v2 production create；11D 交付并启用 `v3` ManualPlaceDraft；M3 为新 UUID 启用含 `day_versions/projection_targets` 的 `v4`。每个新 Event 保存创建当时的版本，永不升级或重算；v2/v3/v4 都不得改变任何历史合法版本的 canonical bytes。

所有 create route 必须先 minimal parse Event UUID；该阶段不执行最新版完整 DTO validation、不调用 provider、不开启 SQLite write transaction。Existing UUID 先查 stored version并使用对应历史 decoder/canonicalizer；不得先用当前最新版 DTO 拒绝旧 body。相同 digest 返回当前 Event，即使已编辑；不同 digest 返回 `idempotency_mismatch`。两者都必须零 provider HTTP、零 DB write。New UUID 才使用当前 create contract完整验证，并仅在该合同需要 ProviderPlaceSelection 时执行事务外 server resolution；Event update 更换 provider Place 是独立 mutation，不与 create replay 混淆。各版本输入与排除字段以 `PRODUCT_SPEC.md` 为唯一稳定来源；任何 canonicalizer 都不能从可编辑的当前 Event state 重建原始 POST。

Migration 采用完整、连续且不可变的前向序列；下列单元已经完成：

- M2.5-03 已提交最终 `0002`，仅包含 Place provider metadata、回填、索引和兼容规则。
- M2.5-04A 已提交最终 `0003`，仅包含 canonical `trip_events` 表及其自身约束。
- M2.5-04B 已提交最终 `0004`，仅包含 `itinerary_items.event_id/event_role` links 与经 review 批准的一致性约束。

三个文件都已通过各自独立 review/test gate 并由用户提交；后续单元不得改写、重新解释或补写。禁止 provisional migration 和多个 commit 修改同一 migration 文件；后续 schema 变化只能使用新的 migration number。

03、04A、04B 已分别验证 fresh database 顺序执行、从前一个真实已应用版本升级、failure rollback、migration version/name、历史 migration immutability 与 `0001_core_schema.sql` checksum；这些结果不授权 05A 修改 migration 或创建 `0005`。

### M2.5-05A Common Event DTO authoritative contract

本节是 05A 的 normative implementation contract。05A 建立 reusable common/base domain DTO 和 primitive types，不是最终完整 Event API wire DTO，不注册 FastAPI route，也不定义任何 concrete subtype details model。具体 Python class name 可以在 05A 按仓库既有命名约定确定，但语义角色固定为：Common Event Create、Common Event Update、Common Event Persisted/Read、Event category/subtype types，以及 shared local date/time/timezone primitives。

#### Details composition boundary

- 05A Common Create、Common Update、Common Persisted/Read 均不包含 `details` 或 `details_json`。
- 05A 不使用 `dict[str, Any]`、arbitrary JSON placeholder、permissive envelope、fake discriminated union 或 generic raw payload 代替尚不存在的 concrete details。
- 05B 定义 flight/train/ferry/lodging 四个 concrete details models；05C 定义 activity/dining/other 九个 concrete details models，并在十三个分支全部存在后发布唯一完整 union。05B 不发布 partial union。后续 domain composition 才把 validated details model 经 canonical `model_dump(mode="json")` 转为 `details_json` persistence boundary。
- `details_json` 始终是 immutable 0003 冻结的 physical persistence representation，不是 05A client-writable arbitrary JSON，也不进入 05A internal common relational projection。
- `notes`、`price_amount`/`currency` 与 `primary_place_id`/`origin_place_id`/`destination_place_id` 是 common relational truth，concrete details 不得复制等价字段。日期、时间、reservation 和 subtype identifying facts 由 05B/05C concrete models 定义，05A 不提前创建这些业务字段。

#### `details_schema_version`

- Canonical physical field 是 `trip_events.details_schema_version`，且 relational column 是唯一 version truth；`details_json` 内不得重复保存 schema version。
- Common Create 与 Common Update client input 均不包含 `details_schema_version`。
- 未来 05B/05C schema-v1 concrete details 由 Event service 创建时，service/internal path 写入 `details_schema_version = 1`。
- 05A Common Persisted/Read 接受任意 positive integer `>= 1`，不得写成 `Literal[1]`，因为 immutable 0003 明确允许 future positive versions。
- 未知 future details version 的 decode/version dispatch 属于 concrete details decoding boundary，不属于 05A。

#### Category/subtype domain

05A 冻结并验证 exact pair，不做 trim、case folding、alias 或其他 silent normalization：

- `transport`：`flight`、`train`、`ferry`。
- `lodging`：`lodging`。
- `activity`：`attraction`、`check_in_spot`、`experience`。
- `dining`：`breakfast`、`lunch`、`dinner`、`cafe`、`other_dining`。
- `other`：`other`。

Create 可写 category/subtype；Event 成功 persisted 后二者 immutable。Common Update 不包含二者。

#### Common Create ownership

Common Create 的 client-writable relational fields 精确为：

- `id`
- `trip_id`
- `category`
- `subtype`
- `notes`
- `price_amount`
- `currency`
- `primary_place_id`
- `origin_place_id`
- `destination_place_id`

`id` 是客户端生成并在重试中复用的稳定 Event UUID；05A 只验证 UUID type，不生成或比较 fingerprint。`trip_id` 属于 Create body/domain input，因为未来 `POST /api/trip-events` 不是 trip-scoped path，Create 必须明确目标 Trip。

`id`、`trip_id`、`category`、`subtype` 是 Common Create required fields；`notes`、price/currency pair 与三个 Place IDs 是 optional nullable fields，Create 中 omitted 与 explicit `null` 均表示初始 NULL。Price/currency 仍必须成对。

Common Create 明确不接受：`title`、`details`、`details_json`、`details_schema_version`、`version`、`create_fingerprint`、`create_fingerprint_version`、`created_at`、`updated_at`、`time_mode`，以及任何 subtype-specific field、provider raw field、projection field 或 typo field。

#### Common Update ownership and replacement semantics

未来 Event update 对 editable Event state 使用 full replacement semantics，不是 PATCH-style partial mutation。05A Common Update 只表达 common mutable state，精确包含：

- `notes`
- `price_amount`
- `currency`
- `primary_place_id`
- `origin_place_id`
- `destination_place_id`

上述六个 nullable fields 在 full-replacement common state object 中都必须显式出现；值为 `null` 表示 clear-to-NULL，不以 omitted 与 explicit null 表达两种含糊语义。未来 final update composition 还会要求对应 subtype 的 validated concrete details，但 05A 不定义它。

Common Update 明确不接受：`id`、`trip_id`、`category`、`subtype`、`title`、`details`、`details_json`、`details_schema_version`、`version`、`create_fingerprint`、`create_fingerprint_version`、`created_at`、`updated_at`、`time_mode`，以及任何 subtype-specific field、provider raw field、projection field 或 typo field。

Client 不把 persisted `version` 当作可写业务字段。未来 generic Event mutation 使用与 replacement state 分离的 concurrency precondition，名称冻结为 `expected_version`；它属于未来 mutation envelope/precondition，不是 05A Common Update state field。M4 专用 schedule mutation 已冻结的 `expected_event_version` 名称保持不变。05A 只冻结这些 type/boundary，不实现 persistence concurrency 或 API transport。

#### Common Persisted/Read ownership

05A Common Persisted/Read 是 internal validated common relational projection，不是 raw SQLite `SELECT *` row model。它精确包含：

- `id`
- `trip_id`
- `category`
- `subtype`
- `title`
- `notes`
- `price_amount`
- `currency`
- `primary_place_id`
- `origin_place_id`
- `destination_place_id`
- `details_schema_version`
- `version`
- `create_fingerprint`
- `create_fingerprint_version`
- `created_at`
- `updated_at`

它不包含 `details_json`。后续 final persisted Event model 由这些 common persisted fields 与按 `details_schema_version` 成功 decode 的 validated concrete details 组合。

`version` 是 positive integer/read-only。`create_fingerprint` 必须是 exact lowercase 64-character SHA-256 hex；`create_fingerprint_version` 必须是 positive integer，二者均 read-only。05A 只验证 persisted representation，不生成、不比较 fingerprint。`created_at`/`updated_at` 为 read-only，复用当前 `TimestampedApiModel` 与 immutable 0003 的 canonical UTC contract：timezone-aware UTC、`updated_at >= created_at`，数据库文本保持 `YYYY-MM-DDTHH:MM:SS.sssZ`，不创造平行 timestamp 格式。

#### Title and notes ownership

- `title` 是 canonical persisted/read field，但不是 Common Create 或 Common Update client-writable field。
- 未来 Event service 从 validated subtype-specific identifying facts 派生 title：transport 使用 origin/destination/service facts；lodging/activity/dining 使用 details 中的 `name`/business identity；other 的 05C details 必须提供足够的 user-defined identifying fact。05A 不实现 title derivation。
- `notes` 是 Event-level common mutable business field，Create/Update 可写、Persisted 可读。05A 不做 UI normalization，不 silent strip/lower，也不把 blank 转为 NULL；没有既有全局规则时不自创 max length。

#### Price/currency contract

`price_amount`/`currency` 是 Event-level common truth，concrete details 不得复制等价总价字段。Create 与 Update 均允许编辑，并执行以下 pair invariant：两者同时 NULL 合法；两者同时 non-NULL 合法；只有一个 non-NULL 非法。

- `price_amount` 的 Python/domain semantic type 是 `Decimal`，不是 binary float。JSON client input 必须是 decimal string；必须 finite、non-negative，zero 合法，NaN/Infinity 和 negative 非法。05A 不自创货币最大小数位限制。
- `currency` 必须精确匹配三个 ASCII uppercase letters，例如 `CNY`、`USD`、`JPY`；lowercase、前后 whitespace、非 ASCII 或长度错误均非法。05A 不维护 ISO 4217 在线或静态完整 registry。
- Immutable 0003 的 physical representation 保持不变；05A 不实现 persistence formatting。

#### Place relationship boundary

`primary_place_id`、`origin_place_id`、`destination_place_id` 是 nullable common relational Place fields，Create/Update 可写、Persisted 可读。05A 只验证 identifier type，不查询数据库、不要求 Place 已存在、不创建 Place、不调用 provider，也不执行 category-specific Place requiredness。05B/05C concrete details models 不包含或查询这些 fields；category 应使用哪些 slot 只由后续 Event composition/service 在 common 与 concrete models 都已验证后决定。

#### UUID contract

`id`、`trip_id`、`primary_place_id`、`origin_place_id`、`destination_place_id` 继续使用项目既有 Pydantic `UUID` convention。HTTP/JSON 接受标准 UUID parser 能接受的合法 textual UUID representation，序列化为 canonical UUID string；不额外要求 caller 输入预先就是 lowercase canonical spelling。Malformed UUID 拒绝；05A 不查询 FK existence。

#### Shared local date/time/timezone primitives

- Local Date：semantic Python type 为 `date`；JSON 为 ISO calendar date string；`datetime` 不得替代 `date`。
- Local Time：semantic Python type 为 `datetime.time`，表达 second-precision local wall-clock time；合法 Python 值必须满足 `tzinfo is None` 且 `microsecond == 0`，aware `time`、非零 microseconds、`datetime` 或 `timedelta` 均非法。JSON input/output 的唯一 canonical lexical form 是精确 8 个字符的 `HH:MM:SS`：hour/minute/second 都为两位十进制数，范围分别为 `00..23`/`00..59`/`00..59`，seconds 不得省略。`HH:MM`、未按两位补零、fractional seconds、`Z`/数字 offset、空字符串、whitespace-padded 或超范围字符串均 validation FAIL。该边界不依赖 Pydantic 默认 `time` coercion；不 trim、不 silent add/remove seconds、不 round/truncate fractional seconds、不做 timezone conversion 或 offset normalization。Accepted Local Time 经 `model_dump(mode="json")` 必须始终输出 `HH:MM:SS`。这只冻结 Local Time field 自身的 domain JSON shape，不冻结 fingerprint 的 object key order、whitespace、separators 或整个 payload byte encoding。
- Timezone：string IANA timezone name，使用 Python stdlib `zoneinfo.ZoneInfo` 验证；不得用 regex 伪验证，不接受 fixed-offset string 作为 IANA substitute，不猜测 timezone，也不 silent fallback UTC。`Asia/Shanghai`、`America/Los_Angeles`、`UTC` 是有效示例。

这些 primitives 供 05B/05C concrete fields 复用。05A 只定义 primitive，不决定具体 Local Time field 的 requiredness、nullability 或 business meaning，也不创建 `departure_date`、`arrival_date`、`check_in_date`、reservation time 或其他 subtype schedule field。Transport/lodging chronology 与 timezone pairing 由 05B 冻结；activity/dining/other constraints 由 05C 冻结；`time_mode` 推导仍只属于 05D；projection warning 与 projection generation 属于后续 integration，均不属于 05A。

Local Time 继续使用秒精度，是为了与已冻结的 M2 `ItineraryItem` 及 immutable 0001 projection persistence 的 `HH:MM:SS` 表示保持一致；M2.5 Event details 未来会产生 projections，因此不引入 rounding、truncation、precision loss 或第二套 canonical time representation。该选择不修改 legacy M2 contract，只使新 Event domain 与已有 frozen projection precision 对齐。

#### Strict/extra policy and unit boundary

- 所有 05A DTO 使用 `extra="forbid"`。客户端不能塞入 `time_mode`、`details`/`details_json`、fingerprint、DB timestamps、subtype-specific fields、raw provider fields 或 typo fields。
- 不对整个 Pydantic model 机械使用 `strict=True`，以免破坏正常 JSON UUID/date/decimal-string parsing；按本合同执行 field-level strictness。Local Time JSON input 必须在 field boundary 显式锁定为 exact `HH:MM:SS`，不能把 Pydantic 默认 `time` coercion 当作接受格式的事实源；这不改变其他字段已冻结的 coercion policy。
- 05A 只实现 common models、category/subtype pair validation 和 shared primitives，不实现 concrete details、chronology、reservation、title derivation、projection `time_mode` derivation、projection engine、DB writer、fingerprint generation/comparison 或 API。
- 冻结 decomposition 保持 `05A → 05B → 05C → 05D`，不得合并。05A 已提交为 `e04873f`，05B 已提交为 `34c28aa feat: add transport and lodging event details`，05C 已提交为 `3e5b576 feat: add activity dining and other event details`，05D 已提交并push为`29daccb feat: derive event time mode`。05D closed；首次06 audit已按ambiguity gate STOP，当前pre-06 docs repair通过formal adversarial review并由用户提交前不得开始06 code。

### M2.5-05B Transport/lodging details authoritative contract

本节是 05B 的 normative implementation contract，精确冻结 schema-v1 的 transport/lodging concrete details surface 与 domain semantics。`PRODUCT_SPEC.md` 继续定义产品级 Event facts；本节只把其中属于 `details_json` 的四个 subtype 表示映射为唯一可实现的 concrete contract，不增加产品字段。

#### Production publication boundary 与 `kind`

- 05B production code 只发布 flight、train、ferry、lodging 四个 concrete details models。实际 class names 按仓库现有命名约定确定，语义角色分别为 `FlightDetails`、`TrainDetails`、`FerryDetails`、`LodgingDetails`。
- 每个 concrete model 都使用 `extra="forbid"`，并包含 required、non-null、无 default 的 `kind`。`kind` 必须是该模型的 exact `Literal` token：`flight`、`train`、`ferry` 或 `lodging`；不得 strip、case-fold、alias、接受相邻 subtype 或在缺失时补默认值。
- 05B 不得发布名为 `EventDetails`、`TripEventDetails`、`ManualDetails` 或其他暗示完整 Event details domain 的 four-branch partial union，也不得发布任何公共 four-branch discriminated union。
- 05B tests 直接验证四个 concrete models。若 discriminator behavior 测试需要 `TypeAdapter`，它只能存在于 test-local scope，不得成为 production export 或 production contract。
- 05C 完成另外九个 activity/dining/other concrete models 后，才发布完整 13-branch strict discriminated union。05B 不为 05C 预留 permissive/raw branch。
- Concrete details JSON 不包含 `schema_version` 或 `details_schema_version`；关系型 `trip_events.details_schema_version` 仍是唯一 version truth。

#### Exact field matrices

下表是 05B concrete details 的完整且排他的 field surface；“required non-null”字段 omitted 或为 JSON `null` 都失败，“optional nullable”字段遵守下一节统一的 omitted/null 语义。表外任何字段都因 `extra="forbid"` 失败。

| Concrete model | Required non-null | Optional nullable |
| --- | --- | --- |
| Flight | `kind`, `flight_number`, `origin_name`, `destination_name`, `departure_date`, `departure_time`, `arrival_date`, `arrival_time` | `origin_timezone`, `destination_timezone`, `origin_terminal`, `destination_terminal`, `gate`, `seat`, `cabin`, `booking_reference` |
| Train | `kind`, `train_number`, `origin_name`, `destination_name`, `departure_date`, `departure_time`, `arrival_date`, `arrival_time` | `origin_timezone`, `destination_timezone`, `carriage`, `seat`, `ticket_gate`, `booking_reference` |
| Ferry | `kind`, `service_or_route`, `origin_name`, `destination_name`, `departure_date`, `departure_time`, `arrival_date`, `arrival_time` | `origin_timezone`, `destination_timezone`, `seat_or_cabin`, `booking_reference` |
| Lodging | `kind`, `name`, `check_in_date`, `check_in_time`, `check_out_date`, `check_out_time` | `room_type`, `booking_reference`, `phone`, `check_in_instructions` |

Flight 不含 `check_in_deadline` 或 `suggested_airport_arrival`；Ferry 不含 `suggested_terminal_arrival`。Lodging 不含 timezone 字段。

#### Optional、null 与 canonical serialization

- 所有 05B optional fields 都可以 omitted，也可以显式提交 JSON `null`；两种输入的业务语义完全等价，validated domain value 都是 `None`。
- 调用方是否显式提供 optional key 不是 05B 的 business、validation、persistence、details semantic 或 chronology state。Pydantic 可以自然保留 `model_fields_set` 或等价 framework-internal provenance；本合同不要求删除、归一化、伪造或覆盖该 metadata，也不要求 omitted model 与 explicit-null model 的 internal field set 相等。此类 metadata 是 non-normative，不是 canonical business truth。
- Canonical details dump 固定为 `model_dump(mode="json")`，必须包含 concrete model 的完整 field surface。Optional field 为 `None` 时输出 `"field_name": null`，不得在 canonical details dump 使用 `exclude_none=True`、`exclude_unset=True` 或其他省略 null/unset key 的策略。Omitted 与 explicit-null input 的 canonical dump 必须相同。
- Round-trip 必须满足：omitted input → validated model → canonical dump with null keys → validate，并保持相同 domain semantics。
- 05B 不实现 persistence 或 fingerprint。未来这些层不得只因 framework-internal field-set provenance 不同，就把 omitted 与 explicit null 解释为两个不同的 05B business states；任何 fingerprint canonicalization 仍须遵守当时冻结的 fingerprint-version contract。本合同不修改任何历史 fingerprint version、canonical bytes、stored digest 或 decoder。

#### Strict business-string contract

- 05B 的 business strings 使用 strict string semantics。不得把 `int`、`float`、`bool`、`bytes`、collection 或 object coercion 为 string。
- Required identifying strings 是 required、non-null；optional string omitted/null 合法，但 non-null 时执行与 required string 相同的 value validation。
- 每个 non-null business string 必须至少包含一个不是 Unicode whitespace 的 code point。Unicode whitespace semantics 只用于判定 blank，不用于修改值；`""`、`" "`、`"\t"`、`"\n"`、`" \t\n "` 均失败。
- Validation 必须原样保留合法字符串：不 trim、不 case-normalize、不 collapse whitespace。因此 `"ABC"`、`" ABC "`、`"A B"` 均通过并按输入原值保存。
- 普通短 business string 的上限是 256 Unicode code points，按未修改原值计数并包含其中保留的 whitespace；256 通过、257 失败。该上限适用于 `flight_number`、`train_number`、`service_or_route`、`origin_name`、`destination_name`、`origin_terminal`、`destination_terminal`、`gate`、`seat`、`cabin`、`carriage`、`ticket_gate`、`seat_or_cabin`、`booking_reference`、lodging `name`、`room_type` 与 `phone`，以及本矩阵中任何其他 retained short business string。
- `check_in_instructions` 的上限是 2000 Unicode code points，2000 通过、2001 失败，并遵守相同 strict/nonblank/preserve-original 规则。
- `phone` 只是 strict、nonblank、最多 256 code points 的 short business string。05B 不定义电话格式解析、regex phone parser、country code normalization 或号码可拨打性判断。
- 05B 不执行 carrier normalization、flight/train-number normalization 或 booking-reference normalization。

#### 05A primitives 与 optional timezone semantics

- 05B 必须原样复用已在 `e04873f` 提交的 `LocalDate`、`LocalTime` 与 `IanaTimezone`，不得修改 05A contract 或建立第二套 date/time/timezone primitive。
- `LocalTime` 继续只接受 exact `HH:MM:SS`、second precision、无 offset、无 fractional seconds；05B 不 trim、补秒、截断、舍入或转换 timezone。
- Transport 的 `origin_timezone` 与 `destination_timezone` independently optional：两者都存在、都缺失、只存在 origin 或只存在 destination 均合法进入 chronology validation。Omitted/null 都得到 `None`；non-null 必须通过 05A `IanaTimezone`。
- Lodging 没有 timezone 字段，不进行 IANA、instant 或 DST resolution。

#### Transport DST resolution 与 chronology

Flight、train、ferry 使用同一三层 chronology contract：

1. `arrival_date < departure_date` 始终 validation FAIL，不论 timezone 是否存在。
2. 任一 endpoint timezone 为 `None` 时，不执行 absolute-instant comparison，也不按 `(date, time)` tuple 或 wall-clock time 比较先后。第一层通过后，同日 `arrival_time <= departure_time` 可以保存；05B 不因 timezone 不完整而猜测 chronology。
3. 两个 timezone 都存在时，departure 与 arrival endpoint 都必须 unique-resolve。一个 endpoint 的 `(local date, local time, IANA timezone)` 能 round-trip 回相同 local fields 的 distinct real-instant 集合：恰有一个 instant 才是 unique；零个是 nonexistent；多于一个是 ambiguous。任一 endpoint nonexistent 或 ambiguous 都 validation FAIL。两端 unique-resolved 后，必须满足 `arrival_instant > departure_instant`；equal 或 earlier 均失败。

Nonexistent local time（例如 spring-forward gap）不得 normalize、shift forward、shift backward、采用某个 offset 或 silent correction。Ambiguous local time（例如 fall-back overlap）同样拒绝；details schema v1 不引入 `fold`、explicit UTC offset，不默认选择 `fold=0` 或 `fold=1`。即使 direct Python `time` value 带有 runtime `fold` hint，05B 也不得用它绕过 ambiguous rejection。未来若需表示这些少数场景，必须通过新的 frozen schema evolution。

上述规则允许 same-date、overnight、cross-date 与 multi-day transport，只要 date layer 与在适用时的 strict instant ordering 都通过。05B 不用 local tuple 或单独 wall-clock 替代 absolute instant，也不生成 duration、warning、projection 或 `time_mode`；缺 timezone 的“时间顺序未验证”warning 由07B preview/service独占，06纯plan不返回structured warning。

#### Lodging chronology

Lodging 只比较当地 wall-clock fields，规则固定为：

- `check_out_date < check_in_date` → FAIL。
- `check_out_date > check_in_date` → PASS，不额外比较两个 time；因此次日相同 clock time PASS。
- 日期相同时，只有 `check_out_time > check_in_time` PASS；equal 或 earlier 都 FAIL。

05B 不为 lodging 引入 IANA timezone、`ZoneInfo` instant resolution、DST resolution 或 duration。

#### Common/details ownership 与字段边界

- Concrete details 不得包含 `category`、`subtype`、`title`、`notes`、`price_amount`、`currency`、`primary_place_id`、`origin_place_id`、`destination_place_id`、`details_schema_version`、`version`、`create_fingerprint`、`create_fingerprint_version`、`created_at`、`updated_at` 或 `time_mode`。
- `origin_name`、`destination_name` 与 lodging `name` 是 subtype identifying business facts，不是 Place UUID duplication。05B 不查询或创建 Place，也不调用 provider。
- Common relevant booking fact 在四个 matrices 中只有 optional nullable `booking_reference`。Flight 另有 `seat`、`cabin`、`origin_terminal`、`destination_terminal`、`gate`；Train 另有 `carriage`、`seat`、`ticket_gate`；Ferry 另有 `seat_or_cabin`；Lodging 另有 `room_type`、`phone`、`check_in_instructions`。
- 不得新增 `reservation_status`、`confirmation_number`、carrier/operator、address、URL、`room_number`、duration、provider fields、provider/raw payload 或任何 lookup-derived field。
- `check_in_deadline`、`suggested_airport_arrival` 与 `suggested_terminal_arrival` 延后到未来独立的 operational/reminder metadata contract。LocalTime 单独不足以表达跨午夜或前一日提醒；05B 不为它们发明 LocalDateTime、duration、offset 或 relative-minutes schema。当前非结构化提醒写入 Event-level `notes`。

### M2.5-05C Activity/dining/other details authoritative contract

本节是 05C 的 normative implementation/storage-facing contract，精确冻结 details schema v1 的九个 activity/dining/other concrete models 与完整 details union。`PRODUCT_SPEC.md` 继续定义产品/business facts；本节只把这些事实映射为唯一 concrete storage/domain surface，不依赖旅行常识、Pydantic 默认习惯或实现者猜测。D-039 记录相同冻结决策。

#### Exact subtype、publication 与 `kind`

- 05C 恰好新增九个 public concrete Pydantic models：`AttractionDetails`、`CheckInSpotDetails`、`ExperienceDetails`、`BreakfastDetails`、`LunchDetails`、`DinnerDetails`、`CafeDetails`、`OtherDiningDetails`、`OtherDetails`。不得遗漏、增加第十个 05C subtype 或重新定义 05B 的四个 models。
- 每个 concrete model 使用 `extra="forbid"`。`kind` required、non-null、无 default，且依次为 exact strict `Literal` token：`attraction`、`check_in_spot`、`experience`、`breakfast`、`lunch`、`dinner`、`cafe`、`other_dining`、`other`。
- `kind` 不 trim、不 case-fold、不 alias、不 derive、不 coerce。Missing、explicit null、unknown token、大小写或 whitespace 变体、任一其他 subtype token以及 non-string primitive 全部 validation FAIL。
- `other` 只是 exact `kind="other"` branch，不是 unknown-kind fallback 或 catch-all parser。

#### Exact field matrices

下表是九个 concrete models 的完整且排他的正式字段面。Required non-null 字段 omitted 或 explicit null 都失败；optional nullable 字段遵守本节统一的 omitted/null 合同；表外任何字段都以 `extra_forbidden` 失败。

| Concrete model | Required non-null | Optional nullable |
| --- | --- | --- |
| `AttractionDetails` | `kind`, `name`, `date` | `arrival_time`, `duration_minutes`, `reservation_status`, `reservation_details` |
| `CheckInSpotDetails` | `kind`, `name`, `date` | `arrival_time`, `duration_minutes`, `reservation_status`, `reservation_details` |
| `ExperienceDetails` | `kind`, `name`, `date` | `arrival_time`, `duration_minutes`, `reservation_status`, `reservation_details` |
| `BreakfastDetails` | `kind`, `name`, `date` | `arrival_time`, `reservation_status`, `reservation_details`, `recommended_dishes` |
| `LunchDetails` | `kind`, `name`, `date` | `arrival_time`, `reservation_status`, `reservation_details`, `recommended_dishes` |
| `DinnerDetails` | `kind`, `name`, `date` | `arrival_time`, `reservation_status`, `reservation_details`, `recommended_dishes` |
| `CafeDetails` | `kind`, `name`, `date` | `arrival_time`, `reservation_status`, `reservation_details`, `recommended_dishes` |
| `OtherDiningDetails` | `kind`, `name`, `date` | `arrival_time`, `reservation_status`, `reservation_details`, `recommended_dishes` |
| `OtherDetails` | `kind`, `name`, `date` | `time`, `duration_minutes` |

Field types 冻结为：

- `name`：required、non-null `ShortBusinessString`，最多 256 Unicode code points。
- `date`：required、non-null，原样复用 05A committed `LocalDate`。
- Activity/dining `arrival_time`：optional nullable，原样复用 05A committed `LocalTime`。
- Other `time`：optional nullable，原样复用 05A committed `LocalTime`。
- `duration_minutes`：optional nullable strict positive integer，且只存在于 activity 与 other matrices。
- `reservation_status`：optional nullable exact token domain，且只存在于 activity 与 dining matrices。
- `reservation_details`：optional nullable long free-form business string，最多 2000 Unicode code points，且只存在于 activity 与 dining matrices。
- `recommended_dishes`：optional nullable long free-form business string，最多 2000 Unicode code points，且只存在于 dining matrices。

Dining 不包含 `duration_minutes` 或 `time`，activity 不包含 `recommended_dishes` 或 `time`，other 不包含 reservation 或 dining fields。Dining 不增加 `meal_type`，因为 breakfast/lunch/dinner/cafe/other_dining 已由 `kind`/subtype 完整表达。

#### Details-v1 business strings

- D-038 冻结的 details-v1 lexical semantics 明确扩展到 05C；这不修改或 supersede 05B。所有 non-null 05C business strings 都必须是真正 string，拒绝 `int`、`float`、`bool`、`bytes`、`bytearray`、list、dict、collection 和 object coercion。
- Empty string 与 Unicode-whitespace-only string 均失败；合法值必须至少含一个 non-Unicode-whitespace code point。`"ABC"`、`" ABC "`、`"A B"`、`"\u3000A\u3000"` 通过；`""`、space/tab/newline、单个或多个 `\u3000`、mixed whitespace-only 均失败。
- 合法原值完整保留；不 trim、不 case-normalize、不 collapse whitespace、不 Unicode-normalize、不 split 或 parse。Length 按未修改原值的 Unicode code points 计算，不按 UTF-8 bytes、grapheme clusters、display width 或 trimmed value 计算。
- 所有九个 `name` 使用 short business-string limit：256 code points PASS，257 FAIL。
- `reservation_details` 与 `recommended_dishes` 都是 long free-form text string：2000 code points PASS，2001 FAIL。二者不是 `list[str]`、object、structured booking/menu payload，也不得自动 split、parse 或 normalize。未来结构化数据只能通过明确 details schema evolution 增加。
- 因 lexical、preservation 与 limits 完全相同，05C implementation 必须复用 05B 已有 private short/2000-code-point primitives，不复制第二套语义，也不改变 05B validation。

#### Optional/null 与 canonical serialization

- D-038 的 details-v1 optional/null semantics 明确扩展到 05C。所有 optional fields 都允许 omitted 或 explicit JSON `null`/Python `None`；二者 validated domain value 都是 `None`，并在 validation、details domain、canonical business 与 future persistence business semantics 上完全等价。
- Pydantic `model_fields_set` 或等价 internal provenance 可以自然不同；它是 non-normative。05C 不删除、清空、覆盖、归一化或伪造该 metadata，validator 也不得依据 caller 是否显式提供 key 改变业务行为。
- Canonical concrete representation 固定为不带 `exclude_none=True` 或 `exclude_unset=True` 的 `model_dump(mode="json")`。Dump 必须包含该 concrete model 的完整正式 field surface；optional `None` key 保留并输出 JSON `null`。
- Omitted 与 explicit-null input 的 canonical dump 必须相同；dump → validate round-trip 保持 domain semantics。05C 不冻结 key order、JSON whitespace、UTF-8 bytes 或 fingerprint bytes，也不实现 fingerprint，不修改任何历史 fingerprint contract。

#### `duration_minutes`

- `duration_minutes` omitted/null 均得到 `None`；non-null 必须是 strict integer semantic 且 `> 0`。Python/JSON integer `1`、`30` 合法。
- `0`、negative、`True`、`False`、float（包括 integral-looking `1.0`/`30.0`）、numeric string、`Decimal`、bytes 与其他 coercible scalar 全部失败。JSON parser 自然产生的 JSON integer 合法。
- 不设置 arbitrary maximum，不计算 end time、不推断跨午夜、不生成 warning、不修改 date/time，也不生成 projection 或 `time_mode`。

#### Reservation domain 与 dependency

- `reservation_status` 的完整 exact token domain 只有：`not_required`、`recommended`、`required`、`reserved`。Omitted/null 得到 `None`；non-null 必须是 exact strict token，不 trim、case-fold、alias、coerce 或接受 arbitrary string。`Reserved`、whitespace-padded token、`booked`、`int`、`float`、`bool`、`bytes`、`bytearray`、list、dict、object 均失败。
- 唯一 cross-field invariant：`reservation_details is not None` 时，`reservation_status` 必须 non-null；`status=None + details="..."` 失败。反向不要求：四种 non-null status 均允许 `reservation_details=None`。
- `reservation_status="not_required"` 与 non-null details（例如 `"walk-in only"`）合法；details 只是当前 reservation state 的附加 free-form 说明，不是 confirmation object。不得按 status 推导 booking confirmation、completeness 或 provider state，也不得增加其他 dependency。
- 05C reservation facts 仅为 activity/dining matrices 中的 `reservation_status` 与 `reservation_details`。不得新增 `booking_reference`、`confirmation_number`、`reservation_id`、`party_size`、ticket/ticket URL、provider、phone、address、opening hours、reservation date/time、booking/confirmation object 或 provider payload。

#### Date、local time 与 no-chronology boundary

- 所有九个 `date` 复用 05A `LocalDate`。Activity/dining 的 `arrival_time` 与 other 的 `time` 复用 05A exact-second naive `LocalTime`；不得重写 parser 或建立另一套 lexical representation。
- 05C 没有 timezone field，不使用 `IanaTimezone`、`ZoneInfo`、DST resolution、absolute instant、end date/time 或 chronology comparison。
- `date + arrival_time/time + duration_minutes` 只是 canonical business facts。任何合法 local combination 都可以保存，包括 late-night time 与跨午夜 duration；不生成 next-day end、不校验 reservation ordering、不推导 `time_mode`、projection 或 schedule endpoint。

#### Shared-base discipline

- Attraction/CheckInSpot/Experience exact matrices 完全相同，允许一个 private activity base；Breakfast/Lunch/Dinner/Cafe/OtherDining exact matrices 完全相同，允许一个 private dining base。
- Shared base 必须以 `_` private，不能发布 generic `ActivityDetails`/`DiningDetails` catch-all；base 不能给 generic/default `kind`。每个 public concrete model 自己声明 required exact `Literal kind`。
- 不得用 permissive generic optional superset 让某 subtype 接受另一个 group 的字段；`extra="forbid"` 必须在 runtime 实际生效。

#### Common/details、Place、title 与 version ownership

- 九个 concrete details 不得包含：`id`、`trip_id`、`category`、`subtype`、`title`、`notes`、`price_amount`、`currency`、`primary_place_id`、`origin_place_id`、`destination_place_id`、`details_schema_version`、`schema_version`、`version`、`create_fingerprint`、`create_fingerprint_version`、`created_at`、`updated_at`、`time_mode`、projection state、`order_version` 或 `position`。
- Place relation 继续只属于 common Event；05C 不把 Place UUID 放进 details，不查询/创建/resolve Place、不验证 FK、不调用 AMap、不保存 provider payload。
- 九个 subtype 统一以 validated `details.name` 作为未来 title derivation 所需 identifying fact。05C 只验证和保存该原始 name，不发布 `derive_title`/builder、不创建 Event envelope，也不修改 common persisted `title`。
- Details JSON 不含 `schema_version`/`details_schema_version`；immutable relational `trip_events.details_schema_version` 继续是唯一 schema-version truth。05C 不写数据库。

#### Complete public `EventDetails` union

- 05C 只发布一个 public Event-details-related typing alias，exact name 为 `EventDetails`。不得同时发布 `TripEventDetails`、`ManualDetails`、`CompleteEventDetails`、`AllEventDetails`、`DetailsUnion` 或任何等价/partial/wrapped public details alias。
- `EventDetails` 恰好组合 13 个 existing/新 concrete models：`FlightDetails`、`TrainDetails`、`FerryDetails`、`LodgingDetails`、`AttractionDetails`、`CheckInSpotDetails`、`ExperienceDetails`、`BreakfastDetails`、`LunchDetails`、`DinnerDetails`、`CafeDetails`、`OtherDiningDetails`、`OtherDetails`。05B 四个 classes 直接复用，不重新定义、不改变语义。
- Union 必须是 strict discriminated union，语义等价于 `Annotated[<13-model union>, Field(discriminator="kind")]`。Discriminator exact field 是 `kind`，不得改用 category、subtype、class name 或 manual discriminator function。
- Valid kind 必须选择 exact concrete class。Missing/null/unknown/wrong kind 全部失败；branch-only extra 通过 concrete `extra="forbid"` 失败。Unknown kind 没有 fallback，`other` 不是 fallback。不得加入 `dict[str, Any]`、`Any`、raw payload、permissive base 或 unknown branch。
- Production 不发布 public `TypeAdapter` instance、validator singleton、registry 或 kind→model map；若内部确需 helper，保持 private。Tests 使用 test-local `TypeAdapter(EventDetails)`。
- `EventDetails` 只是 validated concrete details domain，不是 Event common + details envelope。05C 不发布 EventCreate/EventUpdate/EventRead final DTO，也不验证 `details.kind == Event.subtype`；后续 composition/service 承担该 invariant。

#### 05B publication-test evolution 与 05C ownership

- 05C implementation 允许且必须最小修改 `backend/tests/unit/test_event_transport_lodging_details.py` 中两个 milestone-sensitive publication assertions：旧 exact public module-defined Pydantic model surface，以及旧“任何 public alias 含四个 05B models即失败”的 structural scan。
- 该最小演化只为合法接纳九个新 public concrete models和 exact complete `EventDetails`。旧 scanner 必须只豁免 exact complete 13-branch `EventDetails`，仍拒绝 05B-only four-branch、05C-only nine-branch、第二个 complete alias、其他 public details alias与 generic wrapper；不得删除、disable、skip 或 xfail scanner。
- 05B focused suite 继续拥有四个 concrete models 的全部 matrices、required/null、kind、business strings、Unicode/length、chronology/DST/fold/boundary/cross-timezone、serialization 和 scope-field semantic regressions；05C 不得修改或削弱这些 tests，真实 regression 应修 production。
- 新 05C focused suite 接管最终 complete public module-defined Pydantic model surface、`EventDetails` 唯一 public details alias、exact 13 branches/discriminator 与 no-extra-alias contract。Expected model/branch/field sets 全部 test-side independent hard-code，不从 production metadata、union、base 或 registry生成后自证。

#### 05D 与 integration exclusion

- 05C 绝不实现 `time_mode` 或 fixed/suggested/flexible derivation，不生成 single/departure/arrival/check-in/check-out projection，不做 schedule mutation、persistence、API、provider lookup 或 title derivation。
- 05C 已完成 review/full verify 并提交为 `3e5b576`；05D也已完成并提交为`29daccb`。当前pre-06 docs checkpoint只按D-041冻结下一纯projection plan边界，不修改05C/05D实现，也不实现06。

## 6. 微里程碑总览

| 里程碑 | 目标 | 最小执行单元 |
| --- | --- | --- |
| M2.5-01 | 合同和计划冻结 | 01 |
| M2.5-02 | `SELECT *` 兼容清理 | 02 |
| M2.5-03 | `0002` Place provider schema | 03 |
| M2.5-04 | `0003` TripEvent table 与 `0004` projection links | 04A、04B |
| M2.5-05 | Event common/details/time models | 05A、05B、05C、05D |
| M2.5-06 | 纯 projection generation engine | 06 |
| M2.5-07 | Legacy guard、preview、create service 与安全 route exposure | 07A、07B、07C、07D |
| M2.5-08 | Event update/delete API | 08A、08B |
| M2.5-09 | Category wizard skeleton | 09 |
| M2.5-10 | Manual category forms | 10A—10F |
| M2.5-11 | AMap/manual Place backend 与 frontend integration | 11A、11B、11C1、11C2、11D—11F |
| M2.5-12 | Today、manual-first QA 与 configured AMap acceptance | 12A—12F |

最小单元的唯一执行顺序是：`01 → 02 → 03 → 04A → 04B → 05A → 05B → 05C → 05D → 06 → 07A → 07B → 07C → 07D → 08A → 08B → 09 → 10A → 10B → 10C → 10D → 10E → 10F → 11A → 11B → 11C1 → 11C2 → 11D → 11E → 11F → 12A → 12B → 12C → 12D → 12E → 12F`。其中 12F 的外部条件不得反向阻塞 12A—12E；若外部条件最终不可获得，12F 与 M2.5 保持未完成。只有另开 requirements change session、正式修订需求源及受影响计划/决策/测试并通过 review、commit 后，才可按新范围重新判断完成；不得自动跳过或只改 STATUS/ROADMAP。

## 7. M2.5-01—06 详细执行单元

### M2.5-01：合同和计划冻结

- **Unique goal**：只更新本次批准的规划文档，使产品、路线、执行计划、ADR、测试和状态一致。
- **Prerequisites**：`iteration-1 @ e6d2107`，工作区干净，M0/M1/M2 冻结。
- **Scope**：`PRODUCT_SPEC`、`ROADMAP`、`PLAN_ITERATION_1`、本计划、`DECISIONS`、`TEST_PLAN`、`STATUS`。
- **Explicit non-scope**：代码、migration、依赖、数据、M3、Iteration 1.5 实施计划。
- **Expected files**：仅上述七份 `docs/` 文档。
- **Database/API compatibility**：无运行时变化；`0001` 和现有 API 不变。
- **Tests**：文档交叉检查、`git diff --check`、Git 变更范围检查。
- **Review focus**：manual-first、同日 transport single、admin/transport lookup 延后、M3/M4/M7 边界。
- **Commit gate**：定向文档 review 无阻断，且 diff 只有允许文档；由用户提交。
- **Next session only task**：M2.5-02。

### M2.5-02：`SELECT *` 兼容清理

- **Unique goal**：把未来会扩展的 `places` 与 `itinerary_items` 读取改为明确列清单，API exact shape 不变。
- **Prerequisites**：01 已 review 并提交；冻结 API/模型测试可运行。
- **Scope**：所有把扩展表行直接传给 `extra=forbid` DTO 的读取路径及精确回归测试。
- **Explicit non-scope**：不创建 `0002`、不增加字段、不实现 Event、不改响应 DTO。
- **Expected files**：`backend/app/db/queries.py`、`backend/app/db/itinerary.py` 及相关 backend tests。
- **Database/API compatibility**：schema 与九个 GET、M2 mutation response 完全不变。
- **Tests**：定向 query/API exact-shape、M1/M2 回归、完整 verify。
- **Review focus**：是否遗漏 `SELECT *`；列顺序和别名是否准确；是否发生无关重构。
- **Commit gate**：所有现有响应逐字段相同，review 无 finding，由用户提交。
- **Next session only task**：M2.5-03。

### M2.5-03：`0002` Place provider schema

- **Unique goal**：创建完整、最终且提交后不可改写的 `0002`，只为 Place 增加通用 provider metadata、回填规则和 `amap_poi_id` 兼容。
- **Prerequisites**：02 已提交；Place schema 与 migration failure boundary 已完成对抗式 review。
- **Scope**：source provider/ref/fetched time、coordinate system、既有数据回填、authoritative AMap provider/ref uniqueness 与一致性约束。非重复且非空的 `amap_poi_id` 正常成为 authoritative AMap identity；重复非空值按 `created_at` 升序、相同时间再按 `id` 字典序选择 canonical row；其余 duplicate 及没有非空 POI ID 的 row 完整保留并使用 manual identity、空 source_ref，不合并、不删除、不重写引用。Provider identity 与 coordinate trust 独立：migration 前 review=false 且坐标成对合法的 legacy row 保持 review=false 并标 `gcj02`，包括无 POI 或被降级 duplicate；migration 前 review=true 或坐标缺失/非法的 row 标 `unknown`、review=true。
- **Explicit non-scope**：不建立 TripEvent，不增加 Event API，不请求 AMap，不修改 Place 旧响应 shape。
- **Expected files**：最终 `backend/migrations/0002_place_provider_metadata.sql`、migration/database tests；必要的显式内部 row mapping。
- **Database/API compatibility**：`0001` 内容/checksum 不变；旧 Place API 字段不变；`0002` 不包含任何 Event schema。
- **Tests**：fresh database 依次执行 0001→0002、从真实 0001 shape 升级、failure rollback、version/name 记录、历史 0001 不被重新解释或改写；重复 POI fixtures 覆盖 created_at 不同、created_at 相同/id 不同、两行均被 itinerary item 引用、引用不变、只产生一个 authoritative ref、降级行字段完整、unique index 成功和再次打开稳定。坐标 fixtures 至少覆盖：无 POI+合法坐标+review=false 与降级 duplicate+合法坐标+review=false 均成为 manual/null ref/gcj02/review=false 且导航保留；无 POI+合法坐标+review=true 成为 unknown/review=true；有 POI 但非法坐标、以及缺失 coordinate pair 均不可导航。
- **Review focus**：collision tie-break 是否确定且非破坏；provider identity 与 coordinate trust 是否错误耦合；是否错误按名称去重；`amap_poi_id` 是否仅作为降级行兼容信息；当前 legacy 已复核导航是否保留、未复核导航是否仍安全禁用。
- **Commit gate**：完整 `0002` 通过 fresh/upgrade/rollback 与 compatibility review；由用户提交后即 immutable，后续不得修改。
- **Next session only task**：M2.5-04A。

### M2.5-04A：`0003` TripEvent canonical table

- **Unique goal**：创建完整、最终且提交后不可改写的 `0003`，只建立 canonical `trip_events` 表及其自身约束。
- **Prerequisites**：03 已提交；schema design boundary 已再次 review。
- **Scope**：共用关系型字段、versioned details JSON、Place/Trip FK、Event version/时间戳约束，以及不可变 `create_fingerprint`/正整数 `create_fingerprint_version` 的最终通用存储位置。Stored version 表示 create canonicalization contract，Event edit/M4 schedule/M5 status 不得更新，Event delete 时随 Event 删除；0003 不为 v1—v4 分别增加 schema 列。
- **Explicit non-scope**：不链接 itinerary items，不实现 API、projection engine 或 subtype Pydantic models。
- **Expected files**：最终 `backend/migrations/0003_trip_events.sql`、migration/schema tests。
- **Database/API compatibility**：现有表和 API 不变；Event 表暂时没有可写产品入口。
- **Tests**：fresh database 依次执行 0001→0002→0003、从真实已应用 0002 升级、failure rollback、version/name 记录、0001/0002 不被重新解释或改写，以及 JSON validity、FK、Event version、正整数 fingerprint version/digest 存储约束和旧数据读取。
- **Review focus**：canonical 与 subtype details 边界；nullable 字段是否过度；无 raw provider payload；0003 提交时尚无 Event create API 的中间状态是否可启动；fingerprint 选择 NOT NULL，或暂时 nullable 但由 07C 强制所有新 Event 非空及记录未来约束强化策略，哪种更安全。
- **Commit gate**：完整 `0003` 通过 fresh/upgrade/rollback 与 schema review，且已为 immutable create fingerprint 提供最终存储位置；由用户提交后即 immutable，07C 不得回头修改本 migration。
- **Next session only task**：M2.5-04B。

### M2.5-04B：`0004` projection links and constraints

- **Unique goal**：创建完整、最终且提交后不可改写的 `0004`，为 `itinerary_items` 增加 `event_id/event_role` 与必要一致性约束。
- **Prerequisites**：04A 已提交；Event/Day/role 不变量已确认。
- **Scope**：nullable legacy links、role uniqueness、Event/Day same-Trip、必要 FK/index，以及经本单元 schema review 批准的 CHECK/trigger 或等价约束。
- **Explicit non-scope**：不实现业务 API，不回填 legacy item，不创建 projections。
- **Expected files**：最终 `backend/migrations/0004_projection_links.sql`、migration/database/legacy compatibility tests。
- **Database/API compatibility**：legacy rows 保持两字段为空；M1/M2 exact shape 与 CRUD 全部不变。
- **Tests**：fresh database 依次执行 0001→0002→0003→0004、从真实已应用 0003 升级、failure rollback、version/name 记录、0001—0003 不被重新解释或改写，以及约束、legacy CRUD、Pydantic `extra="forbid"` 回归。
- **Review focus**：单独 event_id/role 是否可能；跨 Trip 链接；cascade/restrict 是否会误删 Place 或 legacy item。
- **Commit gate**：完整 `0004` 通过 fresh/upgrade/rollback、legacy 与 consistency review；由用户提交后即 immutable，后续不得修改。
- **Next session only task**：M2.5-05A。

### M2.5-05A：Common Event model

- **Unique goal**：严格按本计划“05A Common Event DTO authoritative contract”建立 reusable common/base domain DTO、category/subtype pair types 与 shared local date/time/timezone primitives。
- **Prerequisites**：04B 已提交，`0002`—`0004` 均已冻结且不可改写。
- **Scope**：Common Create/Update/Persisted ownership、exact category/subtype matrix、derived/read-only title boundary、Event notes、price/currency pair、nullable Place IDs、positive details schema version/read-only version/fingerprint/timestamps、UUID policy、shared primitives 与 field-level strict/`extra="forbid"` policy。Update common state 是 full replacement，独立 concurrency precondition 名称为 `expected_version`。
- **Explicit non-scope**：不加入 `details`/`details_json`、concrete subtype details、title derivation、chronology、reservation、projection `time_mode` derivation、projection engine、fingerprint generation/comparison、数据库写入或 API；不修改 0001—0004，不创建 0005。
- **Expected files**：`backend/app/models/events.py`、focused model tests。
- **Database/API compatibility**：不注册新 route；旧模型不变。
- **Tests**：exact category/subtype pairs、all DTO extra forbid、Create/Update exact ownership、full-replacement explicit nullable fields、Persisted exact fields、positive versions、fingerprint representation、UUID、price/currency、local date/time/IANA timezone，以及所有 05A DTO 都拒绝 `time_mode`、`details`/`details_json` 和 subtype-specific fields。
- **Review focus**：common DTO 是否泄漏 raw SQL row 或 arbitrary JSON；title/details/version/fingerprint ownership是否唯一；common relational fields 是否被 concrete details 重复；是否提前实现 05B/05C/05D。
- **Commit gate**：模型测试与完整 verify 通过，由用户提交。
- **Next session only task**：M2.5-05B。

### M2.5-05B：Transport 与 lodging details

- **Unique goal**：只完成并直接发布 flight/train/ferry/lodging 四个 concrete details models 与本计划 authoritative contract 的全部校验；不发布 partial production union。
- **Prerequisites**：05A 已提交为 `e04873f`；pre-05B docs repair 已提交为 `c1c232d`，05B implementation 已从该 clean baseline 完成并提交为 `34c28aa feat: add transport and lodging event details`。
- **Scope**：逐字段实现本计划“05B Transport/lodging details authoritative contract”的 exact matrices、required/non-null 与 optional nullable 语义、canonical null serialization、strict business strings、05A primitive reuse、transport DST/chronology、lodging wall-clock chronology、`kind` literal、`extra="forbid"` 与 common/details ownership。
- **Explicit non-scope**：不发布 `EventDetails`/`TripEventDetails`/`ManualDetails` 或其他 four-branch partial union；不实现 lookup 字段来源、provider adapter、activity/dining/other、title derivation、projection warning/generation、`time_mode`、数据库/API、Place lookup/create；不修改 0001—0004，不创建 0005。
- **Expected files**：Event models 与对应 unit tests。
- **Database/API compatibility**：无 route/schema 变化；validated concrete model 可由后续 composition 经 `model_dump(mode="json")` 进入冻结 `details_json` persistence boundary。
- **Tests**：逐项执行 `TEST_PLAN.md` 的 05B A—U frozen matrix，包括四个 exact fields、omitted/null/canonical null round-trip、strict string 与 256/2000 boundaries、exact `kind`、DST unique/nonexistent/ambiguous、transport absolute chronology、missing-timezone behavior、lodging chronology、无 deferred auxiliary fields、无 common duplication、无 public partial union、无 provider/raw/`time_mode`。DST fixtures 使用固定 date/IANA zone，不依赖机器当前 timezone/date。
- **Review focus**：四个 production exports 是否越界形成 partial union；optional/null/canonical dump 是否一致；strict strings 是否发生 coercion 或 normalization；DST gap/overlap 是否被静默接受；missing timezone 是否误做 wall-clock comparison；common/deferred/provider fields 是否泄漏。
- **Commit gate**：全 subtype fixtures 可纯手工构造且 review 通过，由用户提交。
- **Next session only task**：M2.5-05C。

### M2.5-05C：Activity、dining 与 other details

- **Status**：COMPLETE；implementation、formal adversarial review、strict-token P1 closure、narrow re-review 与 full verify 均通过，已由用户 commit/push 为 `3e5b57677b04495bfea6eae6561723ef837c7191 feat: add activity dining and other event details`。
- **Unique goal**：严格按本计划“05C Activity/dining/other details authoritative contract”发布九个 concrete models，并发布唯一完整 13-branch `EventDetails` strict discriminated union。
- **Prerequisites**：05B 已提交为 `34c28aa`；首次 05C Frozen Contract Audit 已 STOP；pre-05C docs repair 已提交为 `f570b81`；implementation 从该 clean baseline 完成并提交为 `3e5b576`。
- **Scope**：exact nine subtype/matrices、required/non-null 与 optional nullable、details-v1 strict strings与 256/2000 code-point limits、canonical full null dump、strict positive `duration_minutes`、exact four-token reservation status、唯一 details→status dependency、05A LocalDate/LocalTime reuse、private shared-base discipline、`kind` literal、common/details/title/version/Place boundary、九个新 models、05B四个 class原样复用，以及 exact `EventDetails` publication/discriminator/no-fallback contract。
- **Explicit non-scope**：不实现 05D `time_mode`、timezone/DST/chronology/end inference、projection、schedule mutation、title derivation、Event envelope、persistence/API、Place/provider、UI、每日 notes 或 fingerprint；不修改 0001—0004，不创建 0005。
- **Expected files**：`backend/app/models/events.py`、一个 focused `backend/tests/unit/test_event_activity_dining_other_details.py`，以及只对已冻结 milestone-sensitive publication assertions 做最小演化的 `backend/tests/unit/test_event_transport_lodging_details.py`；不得修改其 05B semantic tests。
- **Database/API compatibility**：无 route/schema 变化；Event common notes/price/currency/Place relations 与 DayNote 均不进入 details；validated concrete model 只通过后续 composition 进入 immutable `details_json` boundary。
- **Tests**：逐项执行 `TEST_PLAN.md` 的 durable 05C gate：九个 test-owned exact matrices、required omission/null、optional omitted/null/full canonical dump、strict strings与 code-point边界、duration/reservation/dependency、cross-group/common/timezone extra rejection、nine-model与 full-union round-trip、JSON Schema sanity、13 branch test-owned mapping、missing/null/unknown/wrong kind、branch mismatch、no fallback、最终 public Pydantic model surface、唯一 public details alias、05B four-branch regression与最小 scanner evolution。Expected values不得从production反射生成后自证。
- **Review focus**：字段/requiredness是否偏离 exact matrices；business string/coercion/null semantics是否漂移；reservation dependency是否被扩张；private base是否形成 permissive superset；`EventDetails`是否遗漏/重复分支、出现fallback/第二alias/公共adapter；05B publication tests是否仅做允许的最小演化且semantic regression仍完整。
- **Commit gate**：05C focused、完整05B focused、05A common与 immutable 0003/0004 regressions及 Ruff 定向验证通过；adversarial review findings在同一session关闭、full verify通过后由用户提交。
- **Next session boundary**：05C 已关闭，05D也已关闭并提交为`29daccb`；首次06 audit随后正确STOP。当前只进行pre-06 docs repair，review/用户提交完成后才可在新session开始M2.5-06。

### M2.5-05D：Time derivation

- **Status**：COMPLETE；implementation、targeted verification、formal adversarial review、finding closure、narrow re-review、full verify与STATUS closeout均已完成，已由用户commit/push为`29daccbf76f6297d23cc219e8cbf0ff09a9b6bc2 feat: derive event time mode`。
- **Contract authority**：D-040 是 05D engineering contract authority；继承 D-019 的三值产品含义，消费 D-038/D-039 已验证 details semantics，不 supersede 或修改 05A/05B/05C。
- **Unique goal**：只实现 pure-domain `EventDetails → TimeMode` 推导；05D 不生成 projection descriptor，也不创建或修改 `ItineraryItem`。
- **Prerequisites**：历史前置均已满足：05C提交为`3e5b57677b04495bfea6eae6561723ef837c7191`，pre-05D docs repair提交为`750e1c9735da3ccc7299ab0f9e6618fabc35e129`，05D随后从clean baseline独立完成并提交为`29daccb`。
- **Exact production surface**：唯一新增 public callable 是 `app.models.events.derive_time_mode`，production file 恰为 `backend/app/models/events.py`。05D implementation diff允许新增的 module-defined public top-level API definition恰好只有该函数；不新增独立 production module，也不发布第二个等价 callable、deriver class、public dispatch registry/result model或public helper。该约束由05D milestone-scoped production-diff review执行，不以永久unit test锁死`events.py`未来public surface；05D前已有symbols以及为annotation/return导入existing `app.models.core.TimeMode`的binding不等于05D新定义第二个type，但不得重新定义`TimeMode`。
- **Exact semantic signature**：`derive_time_mode(details: EventDetails) -> TimeMode`；整个signature恰好一个名为`details`的normal positional-or-keyword参数、无default、无positional-only/keyword-only变体、无`*args`/`**kwargs`或第二参数，positional与`details=` keyword调用都合法。Resolved input annotation恰为`EventDetails`，return annotation恰为existing `app.models.core.TimeMode`。不冻结annotation quoting/whitespace/AST spelling。
- **Exact validated input domain**：只接受由正常05A primitive与05B/05C validation path产生、且`type(details)`精确等于`FlightDetails`、`TrainDetails`、`FerryDetails`、`LodgingDetails`、`AttractionDetails`、`CheckInSpotDetails`、`ExperienceDetails`、`BreakfastDetails`、`LunchDetails`、`DinnerDetails`、`CafeDetails`、`OtherDiningDetails`或`OtherDetails`之一的object。任一Python subclass（例如`DerivedFlight(FlightDetails)`）都不属于closed EventDetails domain并必须`TypeError`；`model_construct`、事后mutation或monkeypatch制造的非法状态不属于valid-domain totality guarantee，05D不重新validate。Foreign `BaseModel(kind="flight")`、完整valid-looking raw flight mapping、raw dict/JSON/kind token/string及其他非exact-class object都必须`TypeError`，不得parse/coerce、调用`TypeAdapter`或按kind duck-dispatch。
- **No common Event/composition input**：callable 不接收 `EventSubtype`、`EventCategory`、Common Create/Update/Persisted、TripEvent row、projection、Day、Place 或 common+details envelope。因为只有 details input，05D 没有 subtype/details mismatch；`details.kind == Event.subtype` 继续由 D-039 指定的 future composition/service 验证，不属于 05D，也没有 mismatch error/test。
- **Output**：返回 existing `backend/app/models/core.py` public `TimeMode` enum member，exact domain values保持 `fixed`、`suggested`、`flexible`。不返回裸 string、dict、tuple、dataclass/Pydantic result、projection descriptor 或 mutated Event；不创建第二个 enum/Literal duplicate。
- **Transport truth table**：validated Flight、Train、Ferry 都始终返回 `TimeMode("fixed")`。Same-day/cross-day、departure/arrival clocks，以及 timezone absent/one-sided/both-present 均不改变 mode；05D 不做 timezone conversion 或 DST resolution。
- **Lodging truth table**：validated Lodging 始终返回 `TimeMode("fixed")`，same-day/cross-day 和 check-in/out clocks 均不改变 mode。
- **Activity truth table**：Attraction、CheckInSpot、Experience 的 validated `arrival_time` value为`None`当且仅当语义上无时间，此时无论status（包括`reserved`）都为`flexible`；任一valid `LocalTime`均语义上有时间，有时间且`reserved`为`fixed`，有时间且status为`None`、`not_required`、`recommended`或`required`为`suggested`。
- **Dining truth table**：Breakfast、Lunch、Dinner、Cafe、OtherDining 使用与 activity 完全相同的 time-presence-first 规则：无时间始终 `flexible`；有时间 + `reserved` 为 `fixed`；有时间 + `None/not_required/recommended/required` 为 `suggested`。
- **Other truth table**：validated `time` value为`None`当且仅当语义上无时间，此时为`flexible`；任一valid `LocalTime`均语义上有时间并为`suggested`。Other在05D永不返回`fixed`。
- **Time presence**：冻结domain predicate而非Python source syntax：validated value仅在为`None`时absent，任一valid `LocalTime`（包括`00:00:00`）均present；任何行为等价的实现都可用，不要求源码出现`is not None`，也不以AST/source scan强制布尔写法。No-time + `reserved` 的 activity/dining 仍为 `flexible`。
- **Irrelevant facts**：`reservation_details`、`recommended_dishes` 与 `duration_minutes` 不影响 mode。05D 不从 duration 推导 end、next day、overflow、warning 或 projection；late-night/cross-midnight 只按 time presence/status 推导。
- **Timezone/DST/primitives**：05D 不调用 `ZoneInfo`、不转换 UTC、不猜 timezone、不重复 chronology/DST validation。D-038/05B 仍唯一拥有 transport chronology、nonexistent/ambiguous local-time validation。05D 不 parse/normalize/serialize LocalDate/LocalTime，只检查 activity/dining `arrival_time` 或 other `time` 的 `None` 状态。
- **Pure-function and error contract**：对任一正常validated且runtime class精确属于closed 13-class set的object，函数deterministic、side-effect free、input dump unchanged，并总是返回`TimeMode`；不得抛出`ValidationError`、`ValueError`、`AssertionError`、`NotImplementedError`或`TypeError`。其他runtime object（包括subclass、foreign typed model与raw mapping）必须`TypeError`且不coerce/parse；message non-normative。
- **Explicit non-scope / 06 handoff**：不输出或计算 `planned_start`、`planned_end`、role、Day、Place、projection identity/UUID、position、`order_version`、reconciliation 或 persistence/API behavior。M2.5-06 只按D-041独占pure desired roles、Day/planned-time/place mapping与descriptor shape；06 defensive gate只含missing-Day与lodging chronology，不拥有transport chronology resolver或preview warning。`time_mode` 继续 backend-derived，不加入 writable common/details/Event JSON 或 UI。
- **Implementation-phase and closeout files**：从 implementation 开始，经过 targeted verification、formal review、finding closure、narrow re-review直到 full `./scripts/verify.sh` PASS，恰好只修改 production `backend/app/models/events.py`并新增`backend/tests/unit/test_event_time_derivation.py`；此阶段不得修改`docs/STATUS.md`、`core.py`、05A/05B/05C focused tests、migrations、其他docs、API/DB、provider/frontend或dependencies。只有final review P0/P1/P2 = 0且full verify PASS后，才必须按`AGENTS.md`执行`docs/STATUS.md`-only closeout；最终commit expected scope恰好为两个implementation/test files加`docs/STATUS.md`。Closeout不得修改`PRODUCT_SPEC.md`、本计划、`PLAN_ITERATION_1.md`、`DECISIONS.md`或`TEST_PLAN.md`；若合同需改变，STOP并另开docs checkpoint。
- **Tests**：逐项执行 `TEST_PLAN.md` 的 durable 05D gate：`inspect.signature`/resolved hints锁parameter count/name/kind/default与annotations，positional/keyword调用，existing enum return，test-owned exact-13 mapping，13/13 concrete bases各自的subclass拒绝、foreign model/valid-looking raw mapping拒绝，transport/lodging date/timezone irrelevance，activity `3×10`/dining `5×10` complete time-presence×all-five-status matrices、other full matrix，midnight、duration/cross-midnight、reservation text/dishes irrelevance、pure/input unchanged与mismatch/projection exclusions。Activity/dining无时间时`None/not_required/recommended/required/reserved`全部`flexible`；present时`reserved`为`fixed`、其余四种为`suggested`。不得从production mapping、private constants或`EventDetails` reflection生成expected values/allowed classes；不得skip/xfail。
- **Review focus**：production diff只新增`derive_time_mode`一个module-defined public top-level API且无public result/registry/second callable；同时攻击exact-type/subclass boundary、signature default/kind、common/subtype input、foreign/raw coercion、midnight suggested/fixed、no-time + reserved priority、duration/timezone/DST leakage、input mutation与projection/06 scope creep。Review不强制`is not None`等source syntax，也不建立永久module-surface snapshot。
- **Commit gate**：已满足；真值表完整、review P0/P1/P2=0、full verify PASS并由用户提交/push。
- **Next session boundary**：05D closed。首次06 Frozen Contract Audit得到`Ready to implement — NO`并零文件变化；当前必须先完成pre-06 docs repair及其formal adversarial review/用户提交，之后新的clean session才可开始M2.5-06。

### M2.5-06：Projection generation engine

- **Status**：CONTRACT REPAIR CURRENT；implementation **NOT STARTED**。首次Frozen Contract Audit从clean`iteration-1 @ 29daccb`确认高层pure responsibility基本存在，但module/callable/input/output/mapping/ownership/error/test/lifecycle不唯一，结论为`Ready to implement — NO`、`Ready for docs repair — YES`且零文件变化。
- **Contract authority**：D-041 是06 engineering/domain authority；本节是其milestone execution contract。D-038、D-039继续拥有validated details，D-040继续拥有唯一TimeMode truth source。
- **Unique goal**：把validated exact canonical `EventDetails`、already-resolved optional Place UUIDs和validated local-date→Day-UUID mapping，纯函数式转换为ordered immutable desired projection descriptor tuple。
- **Prerequisites**：05D已commit/push为`29daccbf76f6297d23cc219e8cbf0ff09a9b6bc2`；本pre-06 docs repair必须先完成formal adversarial review、finding closure与用户提交。新的06 implementation session必须从该clean baseline开始。
- **Exact production/public surface**：唯一production file是`backend/app/event_projections.py`，public import location为`app.event_projections`。只新定义`@dataclass(frozen=True, slots=True) ProjectionDescriptor`与`derive_projection_plan`两个public API；annotations/implementation所需的canonical imports不算06新定义的API且其owner不变。不得创建`events/projections.py`、models/services module、package hierarchy、public role alias、wrapper/registry/second callable或“equivalent module”。Descriptor fields按顺序恰好为`role`、`day_id`、`planned_start`、`planned_end`、`place_id`、`time_mode`，全部required且无default；types与禁止字段完全遵守D-041。Descriptor是trusted internal typed value object而不是第二个runtime schema：constructor不得增加`__post_init__`、Pydantic或字段类型/Literal runtime validation，06 engine仍必须只产生semantic-valid descriptors。
- **Exact callable**：

  ```python
  derive_projection_plan(
      details: EventDetails,
      day_ids_by_date: Mapping[date, UUID],
      *,
      primary_place_id: UUID | None,
      origin_place_id: UUID | None,
      destination_place_id: UUID | None,
  ) -> tuple[ProjectionDescriptor, ...]
  ```

  前两个参数是required positional-or-keyword且无default；三个Place参数是required keyword-only且无default。06不接收category、subtype、Common Event、TripEvent/Event envelope、Trip/Day/Place objects、existing projections、event/item ID、TimeMode argument、position/version或DB/API context。
- **Input/composition boundary**：details runtime type必须精确属于D-040 closed 13 classes；subclass、foreign BaseModel与raw mapping在branch-field access前`TypeError`。07B composition/service在调用06前验证category/subtype/details composition与Trip/Day/Place references并唯一派生canonical title，再handoff title已finalized的fully composed create result；07C只持久化其中already-derived title。06不接收、派生、验证或持久化title。
- **Day/Place boundary**：`day_ids_by_date`只表示validated Trip local date→Day UUID；可以包含其他Trip Days且06忽略非anchor keys，不做exact-key-set validation。任一实际生成role所需anchor缺失都`ValueError`且无partial result。Place `None`合法并原样生成`place_id=None`；每个branch只读取指定relation slot，其他slots不改变该descriptor，且不得fallback/swap/guess。07B验证non-null Place存在及relation适用性；current Place是全局可复用资源且无`trip_id` owner，所以现行合同没有额外Place-belongs-to-Trip predicate，06/07B不得发明。未来若active policy增加Trip scope仍由07B验证。
- **Exact descriptor mapping**：

  | Exact details | 条件 | Ordered roles | Day | `planned_start` | `place_id` |
  | --- | --- | --- | --- | --- | --- |
  | Flight/Train/Ferry | local `departure_date == arrival_date` | `single` | departure date mapping | `departure_time` | `origin_place_id` |
  | Flight/Train/Ferry | validated `arrival_date > departure_date` | `departure`, `arrival` | respective endpoint date mappings | respective endpoint times | origin, destination |
  | Lodging | same-day或cross-day | `check_in`, `check_out` | respective check-in/out date mappings | respective check-in/out times | primary, primary |
  | Attraction/CheckInSpot/Experience | always | `single` | `details.date` mapping | `arrival_time` | primary |
  | Breakfast/Lunch/Dinner/Cafe/OtherDining | always | `single` | `details.date` mapping | `arrival_time` | primary |
  | Other | always | `single` | `details.date` mapping | `time` | primary |

  全部descriptors的`planned_end=None`。Transport same-day criterion只比较endpoint local dates；所有start保持local wall-clock。`arrival_time`不进入same-day planned fields。Tuple order严格按表，不能按set比较。
- **TimeMode**：06内部只调用`app.models.events.derive_time_mode(details)`并把同一derived `TimeMode`携带到该Event的全部descriptors；不复制05D mapping、不接收caller mode、不冻结call count。
- **Chronology/duration**：transport只消费D-038正常validated input，不实现第二套`ZoneInfo`/DST/absolute chronology resolver。Lodging按D-041再次防御性检查local checkout严格晚于check-in，失败`ValueError`。`duration_minutes`不进入descriptor、不派生end/day/projection/warning/error；late-night加large duration不rollover/reject/truncate/wrap。
- **Warning/result ownership**：成功只返回`tuple[ProjectionDescriptor, ...]`，失败抛exception；不返回warning/error object、partial plan、Either/result或`ProjectionPlan` wrapper。Missing-timezone“时间顺序未验证”产品warning由07B preview/service生成并返回，不属于06；M5 reconciliation warning也不属于06。
- **Normative errors**：unsupported/noncanonical details=`TypeError`；missing required Day=`ValueError`；mandated defensive lodging chronology failure=`ValueError`；messages non-normative。Subtype mismatch、dangling Place、Trip/provider/DB/position/version conflict均不属于06。
- **Identity/order/reconciliation exclusions**：descriptor不含`id/event_id`。07C拥有initial item/projection UUID、event link、persistence、position和order assignment；08A拥有role-ID reuse/new allocation、single↔pair mapping、reconciliation、compaction与versions。06完全看不到legacy items，不tail append、不分配position、不修改`order_version`。
- **Pure/mutation boundary**：deterministic、side-effect-free；不修改details dump、day mapping、Place UUIDs或global state，不访问DB/filesystem/network/provider/repository。重复调用equal，tuple/descriptors immutable并为fresh output。
- **Exact implementation/review files**：从implementation、targeted tests、formal review、finding fixes、narrow re-review直到full verify PASS，working-tree milestone scope恰好且只能是新增`backend/app/event_projections.py`与`backend/tests/unit/test_event_projection_plan.py`。不得修改其他production/tests/docs、migrations、frontend、dependencies/locks或创建0005。
- **Durable tests**：严格执行`TEST_PLAN.md`的06 focused gate：public imports、`include_extras=True`的exact reflected signature/field hints、dataclass exact fields/frozen+mechanically proven slots、trusted-constructor no-runtime-schema boundary、tuple；test-owned13-class matrix；three transport same/cross；lodging same/cross与defensive error；全部activity/dining/other branches；all-`planned_end=None`；present-time及no-time duration/cross-midnight；Day/Place mapping和missing gates；05D integration；closed-domain TypeError；input unchanged/repeat equality/fresh immutable output。Expected values不得由production mapping/registry/private helper生成。
- **Formal review focus**：production没有duplicatedTimeMode或transport timezone resolver，也不含SQLite/repository、ItineraryItem creation、UUID allocation、event_id、position/order_version、reconciliation、provider、HTTP/API、composition/title、warning wrapper或canonical details复制。
- **Closeout/commit gate**：只有formal review P0/P1/P2=0且full`./scripts/verify.sh`PASS后，才允许且必须只更新`docs/STATUS.md`。Final successful06 commit expected scope恰好为两个implementation/test files加STATUS；其他docs不得在closeout修改。Codex不执行Git写操作。
- **Next session only task**：06成功提交后才是M2.5-07A；不得在06 session提前开始07A/07B。

## 8. M2.5-07—09 详细执行单元

### M2.5-07A：Legacy mutation `event_managed` guard

- **Unique goal**：在任何 Event create API 写入 projection 之前，阻止 legacy itinerary PATCH/DELETE 单独修改 Event-backed projection。
- **Prerequisites**：06 已提交；`0004` 已提供 nullable Event links；结构化 conflict 合同已 review。
- **Scope**：在数据库 mutation 边界检查 `event_id`；PATCH/DELETE 命中 Event projection 时返回稳定 `event_managed` conflict 与正确入口所需的非敏感 context。测试可用隔离 fixture 直接建立 schema-valid Event/projection，不依赖尚未存在的 create API。
- **Explicit non-scope**：legacy create 不操作既有 projection，因此不加无意义 guard；不改变 legacy item 成功路径，不自动转发为 Event mutation，不实现 Event preview/create/read。
- **Expected files**：legacy DB/API narrow guard、errors、API tests。
- **Database/API compatibility**：`event_id=NULL` 的 legacy PATCH/DELETE exact behavior 与 response shape 不变；Event projection conflict 零写入。
- **Tests**：legacy item PATCH/DELETE 保持原行为；Event projection PATCH/DELETE 返回 `event_managed` 且零写入；失败不修改 position 或 `order_version`；guard 不依赖前端；非 Event 路径 exact response shape 不变。
- **Review focus**：guard 是否在第一条 mutation 前执行；是否存在绕过 DB 边界的写路径；错误是否泄漏 Event details。
- **Commit gate**：M2 PATCH/DELETE 回归及 guard fault tests 全部通过；在此 gate 前明确禁止实现或启用 Event create 写入。
- **Next session only task**：M2.5-07B。

### M2.5-07B：Event preview API

- **Unique goal**：提供只读 Event draft 验证和 projection preview API。
- **Prerequisites**：07A 已提交；错误代码和 preview response 完成 review。
- **Scope**：07B composition/service是create path canonical title derivation的唯一owner。顺序固定为：组合并验证Event common+exact details，强制`details.kind == Event.subtype`与category/subtype compatibility；查询并验证Trip及全部required Days并构造local date→Day UUID mapping；验证每个non-null Place UUID真实存在及适用relation；使用既有server-side title rule派生并finalize canonical title；只把D-041 pure arguments传给`derive_projection_plan`；返回或handoff title已finalized的fully composed canonical create result。07B独占missing-timezone“时间顺序未验证”chronology warning并在preview response中结构化返回；06 descriptor tuple不携带title或warning。
- **Explicit non-scope**：不创建 Event、Place 或 projection，不实现 idempotent create。
- **Expected files**：Event API/model registration、read-only query helper、API tests。
- **Database/API compatibility**：新增独立 `/api` 路径；旧路由和 response shape 不变；显式只读事务。
- **Tests**：合法composition与各投影形态；subtype/details和category/subtype mismatch拒绝；每个subtype的validated identifying facts由07B产生test-owned expected canonical title，fully composed result携带该final值；missing-timezone side×local-clock order完整矩阵在same-day与D-038-valid cross-day两个date-span维度分别执行，两timezone完整的no-warning cases也同样覆盖两个span；lodging同日有效/零时长/倒序/date-earlier；缺Trip/required Day/non-null Place、越界日期；nullable Place正常preview为absent；重复请求相同title/descriptors/warnings；逐表零DB写入。Title/warning expected均由07B test独立定义，不调用06生产mapping、title/warning helper或rule registry生成。
- **Review focus**：preview 是否误写数据；错误/warning 是否结构化；canonical title是否只在composition layer派生；是否暴露内部 SQL 字段或未批准 details。
- **Commit gate**：数据库前后逐表一致，API review 通过，由用户提交。
- **Next session only task**：M2.5-07C。

### M2.5-07C：Event create transaction service with fingerprint v1 replay

- **Unique goal**：实现具备完整 stable-UUID replay 的 Event create transaction domain/service，但不注册或公开可写 route。
- **Prerequisites**：07B 已提交；07A guard 已在 production mutation boundary 生效；事务写集合和 order-version 规则已 review。
- **Scope**：消费07B handoff的fully composed canonical create result，并把其中already-finalized title逐值持久化；07C及其repository/persistence helpers不得derive、rederive、normalize、guess或modify title。其余scope为稳定客户端 Event UUID；fingerprint v1 deterministic canonicalizer/decoder registry 与 digest；v1 只接受无 Place 或 existing Place references，不接受 provider-backed/manual draft或 placement fields。首次创建写入 immutable v1 fingerprint/version；相同 UUID 时按 stored v1 规范化 incoming request并比较，相同 fingerprint 返回当前 canonical Event、不同 fingerprint 返回 `idempotency_mismatch`；`BEGIN IMMEDIATE`、Event/Place 引用、为每个新`ItineraryItem` projection分配UUID并关联`event_id`、projection insert、initial position/order assignment、每 Day 至多一次版本递增和故障回滚。Canonicalizer 必须固定 key order、decimal/date/time/timezone 和 absent/null 规则，排除服务器生成及派生字段。07C不得把这些persistence IDs/positions反向塞入06 descriptor。
- **Explicit non-scope**：不在应用注册 POST route；不实现 public Event GET、update/delete、AMap/manual Place persistence、任意 position、完整 reorder 或 enhanced Day timeline。07C 不接受 provider/manual Place draft，也不依赖 11C1/11C2/11D helper；后续版本只能新增此前非法的 tagged branch，不能改变 v1 bytes 或修改 0003。
- **Expected files**：Event DB/domain transaction service、内部 result models、unit/integration tests；应用 route registration 不变。
- **Database/API compatibility**：当前生产 API 行为完全不变；legacy create 不变；未公开半套 Event create。
- **Tests**：single/pair v1 create service；把07B test-owned already-derived canonical title交给07C后逐值断言数据库原样持久化，覆盖不会trim/case-fold/normalize/rederive/modify；无Place/existing Place；provider/manual/placement branches拒绝；lodging合法chronology create和direct invalid payload零写入；create后立即replay；用fixture模拟可编辑canonical字段改变后，延迟原始POST仍replay当前Event、延迟不同原始POST conflict；edit-like state change不改变stored fingerprint；规范化等价payload得到相同digest；v1 bytes/version持久且不可变；同日受影响Day一次版本、跨日两Day、第二projection故障回滚、busy、越界零写入，以及guard已启用的集成证明。
- **Review focus**：route 是否确实未暴露；07C/repository/persistence diff是否没有independent title derivation logic且只保存07B title；是否错误从当前 Event state 重建原始请求或仅按 UUID 接受；canonical serialization 是否跨运行确定；事务边界、position 连续性、外部调用是否误入事务、Event/projection 部分写入和 guard 部署顺序。
- **Commit gate**：service replay、编辑后延迟重放、不同 payload conflict、fingerprint immutability 与故障注入证明原子性，应用路由表没有 Event POST，guard-before-create 集成测试、M0—M2 回归和完整 verify 通过，由用户提交。
- **Next session only task**：M2.5-07D。

### M2.5-07D：Canonical Event read 与安全 POST/GET route exposure

- **Unique goal**：在 07C replay protection 已完成后，同时公开 canonical Event GET 和安全 Event POST，形成响应丢失可收敛的完整 route 闭环。
- **Prerequisites**：07C 已提交。
- **Scope**：canonical TripEvent resource DTO/version 与 GET query；注册 GET route；注册调用 07C service 的 POST route；POST handler 先 minimal parse Event UUID，再按 existing stored version dispatch，new UUID 才走当前 v1完整校验；相同 POST 重试安全返回、不同 payload conflict；POST response 丢失后按 Event UUID GET reconciliation。
- **Explicit non-scope**：不实现 update/delete，不实现 enhanced Day timeline、mixed legacy/Event DTO 或 Today 集成。
- **Expected files**：Event resource queries/API、GET/POST registration、focused API tests。
- **Database/API compatibility**：旧九个 GET 与 M2 mutation 不增加字段；只有在本单元 gate 内才新增完整 Event GET/POST paths。
- **Tests**：路由暴露前 service suites 已通过；POST 首次 v1 创建、minimal UUID dispatch、相同 POST 重放、不同 payload conflict、POST response 丢失后 GET 确认、Event read/version、重启持久化；不包含 mixed Day timeline 测试。
- **Review focus**：公开 route 是否必经 replay-protected service；旧 API shape；是否产生第二个 Event；GET 是否足以收敛未知响应；是否越权实现 12A scope。
- **Commit gate**：POST response lost 后 GET 能确认 Event，相同 POST 重试安全返回、不同 payload conflict，GET/POST 同时通过 review 和完整 verify 后才由用户提交。
- **Next session only task**：M2.5-08A。

### M2.5-08A：Event update 与 projection reconciliation

- **Unique goal**：按独立 `expected_version` concurrency precondition 原子 full-replacement 更新 Event，并按稳定 identity policy 协调旧/新 projections。
- **Prerequisites**：07D 已提交；projection identity、未来状态保护与 reconciliation 算法已 review。
- **Scope**：Event update 使用 full replacement semantics，不是 PATCH-style partial mutation；replacement state 与独立 `expected_version` concurrency precondition 分离。只允许 persisted category/subtype 内部编辑，client 不直接写 title。08A独占existing role-ID reuse与new role projection UUID allocation：Transport在同一subtype内因日期变化产生`single ↔ departure + arrival`，按既有稳定ID映射处理；lodging始终保持check-in/check-out IDs；activity/dining/other始终保持single ID。Schedule-changing update还接受old/new Day union的exact expected Day versions，并严格执行全局冻结position算法：snapshot；移除 leaving projections；same identity/same Day 按 survivors 保持相对顺序并确定性压缩；retained ID跨Day或new ID/role尾部追加；多role同Day deterministic tail block；lodging inversion例外把两个IDs一起形成`check_in → check_out` tail block。Category/subtype变化或任何其他 immutable/service-owned field输入返回本单元冻结的结构化错误且零写入。06只输出desired roles，不参与任何ID reuse/allocation。
- **Explicit non-scope**：不实现任何 category/subtype 转换、Event 删除、任意 position、M4 手工跨日 UI，也不以删光重建或隐式 delete+create 作为 reconciliation。
- **Expected files**：Event update DB/API、reconciliation helpers、fault/concurrency tests。
- **Database/API compatibility**：legacy update 不变；旧 Event version 返回结构化 conflict；multi-role projections 仍不可单独编辑。
- **Tests**：full replacement 拒绝 omitted mutable state 并区分 explicit null clear；category/subtype/title及其他 immutable/service-owned fields均被拒绝且逐表零写入；同subtype普通编辑；lodging direct API invalid chronology及invalid update零写入；同一transport subtype role-set ID mapping；`check_in@0, check_out@1` 中 check-in 离开后 check-out ID保留且压缩为position 0；`unrelated@0, retained@1, leaving@2` 的survivors顺序与连续位置；leaving item位于retained前方时retained numeric position可减少但相对顺序不变；retained ID跨Day尾部追加；new ID/role尾部追加；多个进入roles deterministic block；retained lodging role+entering role发生semantic inversion时两者尾部block repair；多个unrelated survivors相对顺序不变；最终positions连续；每个实际变化Day一次增版、未变化Day不增版；Event/任一Day version conflict逐字段零写入；事务故障；future projection state默认拒绝/显式确认；Event edit不改变fingerprint/version。
- **Review focus**：immutable error；edit DTO 类型旁路；stable identity/state safety；是否错误保留旧 numeric position；stable relative ordering与deterministic compaction；lodging semantic order；unaffected relative order；exact Day version set与每 Day至多一次增版；canonical details/projection漂移。
- **Commit gate**：全部 identity/position/role-order/version矩阵、future-state conflict和故障注入通过，由用户提交。
- **Next session only task**：M2.5-08B。

### M2.5-08B：Event delete 与 position normalization

- **Unique goal**：用户二次确认后原子直接删除 Event 和全部 projections，并连续化受影响 Day。
- **Prerequisites**：08A 已提交。
- **Scope**：expected Event version、全部 roles 删除、每 Day 至多一次 order-version、权威结果和不确定响应核对。
- **Explicit non-scope**：不做软删除、回收站、单 projection 删除或 Place 级联删除。
- **Expected files**：Event delete DB/API、frontend-neutral response models、integration tests。
- **Database/API compatibility**：M2 legacy delete 与 404 合同不变；删除 Event 不删除 Place。
- **Tests**：single/pair 删除、同日 lodging pair、跨日 pair、重复删除、响应丢失、第二 role 故障、Place 保留、每 Day 版本至多一次。
- **Review focus**：cascade 是否过宽；不确定结果收敛；position/order version 是否正确；是否误引入 soft delete。
- **Commit gate**：无孤儿/半删且 legacy delete 回归通过，由用户提交。
- **Next session only task**：M2.5-09。

### M2.5-09：Category wizard skeleton

- **Unique goal**：只建立 category/subtype step navigation 和类型安全 draft state。
- **Prerequisites**：08B 已提交；Event API 合同稳定。
- **Scope**：create flow 的 category、subtype、前进/后退、取消、draft 保持、提交前 incompatible subtype change 确认，以及基础移动端容器。类型切换只属于尚未保存的 create draft。
- **Explicit non-scope**：不实现完整业务字段、不保存 Event、不接 AMap、不替换 Today 现有表单。
- **Expected files**：`frontend/src/features/event-wizard/` skeleton、types/reducer/components/tests；必要最小入口保持不可提交。
- **Database/API compatibility**：无 API 或数据库变化；不发送未完成请求。
- **Tests**：全部 category/subtype、back/cancel、create draft 字段状态、确认/拒绝提交前 subtype change、键盘导航和 touch target 基础；不得把该能力误用于 persisted Event edit。
- **Review focus**：状态是否用 discriminated union；是否引入通用表单框架；是否误接生产保存路径。
- **Commit gate**：skeleton 不能产生无效写入，lint/typecheck/test/verify 通过，由用户提交。
- **Next session only task**：M2.5-10A。

## 9. M2.5-10 Manual category forms

### M2.5-10A：Transport forms

- **Unique goal**：实现 flight/train/ferry 的完整手工字段和客户端校验。
- **Prerequisites**：09 已提交；05B Event DTO 已冻结。
- **Scope**：逐字段呈现并校验 PRODUCT_SPEC 产品级矩阵与本计划 05B authoritative contract 中的三种 transport 合同；不增加字段，不呈现已 deferred 的 auxiliary operational times。
- **Explicit non-scope**：无自动识别、lookup button、provider adapter、AMap selector 或 save integration。
- **Expected files**：transport form components、draft mapping、frontend tests。
- **Database/API compatibility**：只产生合法 Event draft，不调用旧 item API。
- **Tests**：从 PRODUCT_SPEC 矩阵生成三 subtype 最小/完整填写覆盖，并验证错误提示、字段保留、无 provider 文案或网络请求。
- **Review focus**：manual-first 是否完整；是否暗藏自动入口；跨午夜日期是否明确。
- **Commit gate**：三类均可纯手工生成合法 draft，前端 verify 通过，由用户提交。
- **Next session only task**：M2.5-10B。

### M2.5-10B：Lodging form

- **Unique goal**：实现住宿 check-in/check-out 与业务详情手工表单。
- **Prerequisites**：10A 已提交。
- **Scope**：逐字段呈现并校验 PRODUCT_SPEC 产品级矩阵与本计划 05B authoritative contract 中的 lodging 合同；不增加字段。
- **Explicit non-scope**：不接 AMap、不保存、不生成 projections。
- **Expected files**：lodging form、draft mapping、tests。
- **Database/API compatibility**：输出 05B 定义的 lodging draft。
- **Tests**：按 PRODUCT_SPEC 矩阵覆盖最小/完整表单、同日/跨日、无效 chronology、金额配对和字段保持。
- **Review focus**：check-in/out 是否被误拆成两个 canonical 表单；Event notes 与 DayNote 区分。
- **Commit gate**：所有边界测试和 verify 通过，由用户提交。
- **Next session only task**：M2.5-10C。

### M2.5-10C：Activity forms

- **Unique goal**：实现 attraction/check_in_spot/experience 手工表单。
- **Prerequisites**：10B 已提交。
- **Scope**：逐字段呈现并校验 PRODUCT_SPEC 唯一字段矩阵中的三种 activity 合同；`date` 始终是必填 Day anchor。
- **Explicit non-scope**：不接 AMap、不保存、不加入其他 category。
- **Expected files**：activity forms、mapping、tests。
- **Database/API compatibility**：输出 05C Event draft；不改变 API。
- **Tests**：按 PRODUCT_SPEC 矩阵覆盖三 subtype、缺 date、无 arrival time、有 arrival time、四个 exact reservation status、duration/price 边界。
- **Review focus**：time derivation 所需语义是否明确；可选字段是否错误变必填。
- **Commit gate**：模型/表单矩阵一致且 verify 通过，由用户提交。
- **Next session only task**：M2.5-10D。

### M2.5-10D：Dining forms

- **Unique goal**：实现 breakfast/lunch/dinner/cafe/other_dining 手工表单。
- **Prerequisites**：10C 已提交。
- **Scope**：逐字段呈现并校验 PRODUCT_SPEC 唯一字段矩阵中的五种 dining 合同；`date` 始终是必填 Day anchor，`price_amount` 使用该合同定义的预算/预计消费语义。
- **Explicit non-scope**：不做餐厅推荐、抓取、AMap 或 save integration。
- **Expected files**：dining forms、mapping、tests。
- **Database/API compatibility**：输出 05C Event draft。
- **Tests**：按 PRODUCT_SPEC 矩阵覆盖五 subtype、缺 date、四个 exact reservation status、推荐菜长文本、金额配对和无 arrival time。
- **Review focus**：budget/price 语义是否稳定；是否扩大成推荐系统。
- **Commit gate**：五类手工 draft 全通过，由用户提交。
- **Next session only task**：M2.5-10E。

### M2.5-10E：Other form

- **Unique goal**：实现最小但完整的 other 手工表单。
- **Prerequisites**：10D 已提交。
- **Scope**：逐字段呈现并校验 PRODUCT_SPEC 唯一字段矩阵中的 `other/other` 合同；不接受矩阵外任意字段。
- **Explicit non-scope**：不作为绕过其他 subtype 校验的任意 JSON 输入。
- **Expected files**：other form、mapping、tests。
- **Database/API compatibility**：输出 strict other Event draft。
- **Tests**：按 PRODUCT_SPEC 矩阵覆盖最小合法、缺 date、全部选填、金额/duration 和额外字段拒绝。
- **Review focus**：other 是否过宽；是否存在 `any` 或未验证 payload。
- **Commit gate**：strict TypeScript 和测试通过，由用户提交。
- **Next session only task**：M2.5-10F。

### M2.5-10F：Projection review 与 save integration

- **Unique goal**：把所有 manual forms 接入 preview/create，并在保存前展示确定 projections。
- **Prerequisites**：10E 已提交；07D 已安全公开 replay-protected Event POST 与 canonical GET。
- **Scope**：projection review、受影响日期/角色/地点/尾部追加提示、stable UUID、pending/success/failure、重试与不确定结果核对。
- **Explicit non-scope**：不接 AMap、不替换 Event update/delete、不实现 M3 position 选择。
- **Expected files**：wizard review/save components、API client/types、component/integration tests。
- **Database/API compatibility**：使用 Event API；legacy item API 不变；前端不发送 time_mode。
- **Tests**：每类 preview/save、pair review、错误保留、重试 UUID、响应丢失、越界阻断、tail-only 文案。
- **Review focus**：是否未经 review 就写入；错误是否清空表单；是否出现插入位置能力。
- **Commit gate**：全部 manual category 可端到端创建且 review/verify 通过，由用户提交。
- **Next session only task**：M2.5-11A。

## 10. M2.5-11 AMap 与 manual Place integration

### M2.5-11A：Config 与 sanitized AMap client

- **Unique goal**：建立环境变量配置和只暴露规范化结果的 AMap Web Service client。
- **Prerequisites**：10F 已提交；Key/timeout/error/redaction 边界已 review。
- **Scope**：环境变量读取、固定官方 endpoint、有限 timeout、结构化 provider errors、响应大小和日志脱敏。
- **Explicit non-scope**：不注册业务搜索 route、不持久化 Place、不实现 Google、admin 或通用 provider registry。
- **Expected files**：backend config、AMap Place client、focused tests；实施时按规则更新 `.env.example` 的占位变量但不写真实 Key。
- **Database/API compatibility**：缺 Key 只产生 `provider_unconfigured`，应用启动、legacy CRUD 和 manual Event 不受影响。
- **Tests**：无 Key、timeout、auth、quota/rate limit、invalid JSON、malformed payload、secret redaction、固定 endpoint。
- **Review focus**：SSRF、Key 泄漏、无限重试、启动期外部调用和不必要依赖。
- **Commit gate**：秘密扫描和故障测试通过；如需新增生产依赖必须另获用户明确批准；由用户提交。
- **Next session only task**：M2.5-11B。

### M2.5-11B：Search/details backend API

- **Unique goal**：提供 AMap 关键词候选搜索与按 reference 解析详情的规范化 API。
- **Prerequisites**：11A 已提交。
- **Scope**：输入校验、候选 DTO、详情 DTO、候选上限、结构化错误和 fetched time。
- **Explicit non-scope**：不创建 Place、不保存原始 payload、不实现 Google 或 transport lookup。
- **Expected files**：Place provider models/API、AMap adapter mapping、API tests。
- **Database/API compatibility**：新增独立 `/api` 路径；旧 Place list/detail shape 不变；搜索操作无 DB 写入。
- **Tests**：正常候选、空结果、重复名称不同 ref、malformed candidate、timeout/429/auth、无 Key、零数据库写入。
- **Review focus**：provider-specific 字段是否越过规范化边界；错误中是否含 Key；是否把首候选自动选中。
- **Commit gate**：所有自动测试使用 stubbed HTTP，不依赖真实网络；review/verify 通过，由用户提交。
- **Next session only task**：M2.5-11C1。

### M2.5-11C1：ProviderPlaceSelection 与 fingerprint v2 contract

- **Unique goal**：只定义 tagged `ProviderPlaceSelection` 领域输入并交付 fingerprint v2 decoder/canonicalizer，不执行网络请求或生产写入。
- **Prerequisites**：11B 已提交；07C/07D 的 v1 registry 与历史重放合同已冻结。
- **Scope**：Event 地点槽位新增此前非法的 tagged branch `{provider=amap, source_ref}`；v2 canonicalizer 只把稳定 provider/ref 纳入 fingerprint，拒绝或忽略客户端 name/address/coordinates/review 等 hint 作为权威输入；minimal UUID lookup 与 stored-version dispatch 保持兼容。全部历史合法 v1 canonical bytes 必须逐字节不变。
- **Explicit non-scope**：不调用 AMap、不解析 authoritative detail、不创建或复用 Place、不接入 SQLite transaction、不公开或启用该 branch 的 production create/update 写路径、不实现 ManualPlaceDraft v3、Google 或独立 Place POST。
- **Expected files**：ProviderPlaceSelection DTO/domain、fingerprint version registry/v2 canonicalizer、focused compatibility tests。
- **Database/API compatibility**：旧 v1 POST/GET 行为不变；11C1 提交后，production route 对 ProviderPlaceSelection branch 必须保持 disabled/unreachable，不能只因 DTO 可解码就产生业务写入。
- **Tests**：历史 v1 fixture canonical bytes 完全不变并可继续 replay；v2 同 provider/ref deterministic；同 Event UUID 不同 ref 得到 mismatch；客户端伪造坐标、地址或 transient hint 不进入 digest；测试证明该 branch 尚不能触发 production write。
- **Review focus**：是否误改 v1 serialization；provider/ref 是否是 v2 唯一稳定 Place identity；branch 是否被路由或 dependency injection 意外启用。
- **Commit gate**：v1 byte fixtures、v2 deterministic/mismatch 和 production-unreachable tests 全部通过，完整 verify 通过，由用户提交。
- **Next session only task**：M2.5-11C2。

### M2.5-11C2：AMap authoritative re-resolution and atomic persistence

- **Unique goal**：只完成 ProviderPlaceSelection 的服务器端权威详情重建、provider/ref Place 复用及 Event mutation 原子持久化，并在全部信任测试通过后启用 v2 branch。
- **Prerequisites**：11C1 已提交；11A official AMap client、03 provider schema 和 Event transaction contracts 已稳定。
- **Scope**：客户端持久化输入只消费provider/ref。Create handler先 minimal parse Event UUID。Existing UUID 必须先按 stored version 使用历史 decoder/canonicalizer 比较 fingerprint：相同直接返回当前 Event，不重新联网或改写 Place；不同立即返回 `idempotency_mismatch`，同样零 HTTP、零 DB write。只有 new Event UUID、任何消费该selection的preview，以及新增或改变该selection的独立update，才在打开SQLite write transaction之前使用服务器Key按ref调用AMap官方详情能力，验证returned ref、必需字段和合法坐标，生成仅由server-side resolution得出的normalized `amap/ref/gcj02` candidate；网络调用完全结束后，再在一个SQLite transaction中create/reuse Place、维护`amap_poi_id` compatibility、写Event/projections/positions/Day versions。成功trust tests后才允许production create/update/preview路径消费v2；同provider/ref必须复用，Event失败不得留下Place orphan。
- **Explicit non-scope**：不信任客户端 name/address/coordinates/provider metadata/review；不在 write lock 内联网；不实现 manual draft、独立 public Place create、按名称合并、Place merge/delete、Google 或 frontend。
- **Expected files**：authoritative resolution service、provider-backed Place transaction helper、Event mutation integration、API/integration/fault tests。
- **Database/API compatibility**：既有 Place/legacy API shape 不变；v1 replay bytes 和 stored fingerprints 不变；provider failure 返回脱敏结构化错误，整个 Event mutation 零写入。
- **Tests**：伪造坐标被忽略/拒绝且不持久化；伪造地址不持久化；changed provider拒绝；existing v2 UUID+same ref直接replay且零HTTP；existing v2 UUID+different ref立即`idempotency_mismatch`且零HTTP/零DB write；existing v2 UUID在AMap offline时重放原请求仍成功；new v2 UUID在AMap offline时返回provider error且零写入；Event update更换ref会执行事务外server-side resolution；Event后续编辑后原create replay仍零HTTP；returned ref mismatch、timeout、auth/quota、missing/malformed/invalid-coordinate response均零DB写入；instrumentation证明网络调用期间没有SQLite write lock；成功POI为amap/ref/gcj02/review=false；同ref复用；Event/projection故障回滚Place；所有v1 fixtures unchanged。
- **Review focus**：existing UUID fingerprint compare是否严格先于任何provider HTTP；客户端信任旁路、TOCTOU、HTTP/write-lock 顺序、provider/ref race、`amap_poi_id` 一致性、失败 orphan、v2 branch 是否过早启用。
- **Commit gate**：只有 server re-resolution 可产生 authoritative AMap Place；全部 tampering/failure/lock/replay/rollback tests、legacy 回归和完整 verify 通过后启用 production v2 branch，由用户提交。
- **Next session only task**：M2.5-11D。

### M2.5-11D：ManualPlaceDraft persistence and replay

- **Unique goal**：实现 PRODUCT_SPEC 冻结的 `ManualPlaceDraft` 模型、stable UUID replay 和 Event preview/create/update 的嵌套原子集成，不实现 frontend。
- **Prerequisites**：11C2 已提交；v1/v2 historical dispatch 与 Event/Place transaction helper 已稳定。
- **Scope**：`id/name/place_type/address/latitude/longitude/coordinate_system` validation；existing_place_id、ProviderPlaceSelection 与 ManualPlaceDraft 三个 tagged branch 互斥；固定 manual provider/null ref/review=true；同 UUID/同规范化 payload 复用；不同 payload `idempotency_mismatch`；provider-backed UUID `place_identity_conflict`；Event create/update transaction helper；preview 只验证不写入；新增并启用 fingerprint v3，纳入 manual stable UUID 和规范化用户业务内容，同时保持 v1/v2 decoder、bytes 和 stored fingerprint 不变。
- **Explicit non-scope**：不注册独立 public `POST /api/places/manual`，不实现 Place library 页面/编辑 API，不实现 frontend、人工已复核状态或按名称合并。
- **Expected files**：ManualPlaceDraft models、Event/Place transaction helper、Event API integration、unit/API/integration tests。
- **Database/API compatibility**：Event API 扩展为每个地点槽位接受 existing Place ID、ProviderPlaceSelection 或 ManualPlaceDraft 三选一；legacy Place/itinerary API 不变。
- **Tests**：新 UUID 创建；同 UUID/同 payload 重放；同 UUID/不同 payload conflict；与 provider-backed UUID conflict；Event 第二 projection 或其他写入失败时 Place 回滚；同名不同 UUID 不合并；unknown coordinate system 保持 review；preview 零写入；无 Key 下 Event + Manual Place 完整 create/update；v3 包含 ManualPlaceDraft stable ID 与规范化业务内容，相同 Event UUID/不同 draft 内容 conflict、规范化等价 draft replay；历史 v1/v2 fixtures 的 bytes、stored version 和 replay 结果不变。
- **Review focus**：幂等身份是否只用 UUID；v3 是否只新增此前非法 branch而不修改 v1/v2；Event/Place/projection/Day version 是否同事务；是否允许客户端伪造 provider/review；是否意外暴露独立 Place POST。
- **Commit gate**：全部 replay/conflict/rollback tests 和 no-key backend Event+Place flow 通过，review/verify 后由用户提交。
- **Next session only task**：M2.5-11E。

### M2.5-11E：Frontend debounced candidate selector

- **Unique goal**：实现可触摸、可取消且避免 stale response 的 AMap 候选选择器。
- **Prerequisites**：11D 已提交；AMap/manual backend transaction contracts 均稳定。
- **Scope**：关键词输入、debounce、AbortController 或等价取消、代际校验、loading/error/empty/candidate selection。
- **Explicit non-scope**：不接所有业务表单、不创建地图、不自动选择第一项、不持久化 Place。
- **Expected files**：Place search field/API client/types/component tests。
- **Database/API compatibility**：只调用 search/details；选择前不持久化 Place。
- **Tests**：debounce、快速改词、旧响应忽略、候选选择、键盘/touch、无 Key/timeout 错误。
- **Review focus**：竞态、候选可访问性、核心操作是否 hover-only、错误是否丢输入。
- **Commit gate**：stale response 无法覆盖新选择，前端 verify 通过，由用户提交。
- **Next session only task**：M2.5-11F。

### M2.5-11F：Place selector/manual fallback form integration

- **Unique goal**：把 AMap selector 与 `ManualPlaceDraft` fallback 接入适用 Event forms，任何 provider 失败或缺 Key 时仍能完整保存。
- **Prerequisites**：11E 已提交；10F manual Event save、11C2 AMap transaction 和 11D ManualPlace transaction 均稳定。
- **Scope**：AMap/manual mode 切换、选择确认、existing Place / tagged ProviderPlaceSelection / ManualPlaceDraft 映射、manual review=true、draft 保持、provider failure 回退和保存重试。AMap 保存请求只发送 provider/ref 稳定身份；候选 name/address/coordinates 只供显示，不作为权威写入字段。
- **Explicit non-scope**：不要求所有 Event 必有 Place、不实现 Google、地图、管理员设置或真实网络验收。
- **Expected files**：wizard Place integration、API client、component/integration tests。
- **Database/API compatibility**：manual Event + Manual Place 不依赖 AMap；provider failure 不改变 Event API 的原子/重放合同。
- **Tests**：stubbed AMap success、候选改选、保存 payload 只含 provider/ref、无 Key `provider_unconfigured`、timeout、manual fallback、切换模式保留确认字段、Event/Place 保存失败重试和 stable UUID reuse。
- **Review focus**：AMap 是否成为硬 gate；manual review 默认；provider/ref 是否被用户可编辑文本伪造；前端是否先创建 orphan Place。
- **Commit gate**：无 Key且断开 AMap 后所有 category 仍可携带 Manual Place 完整创建，review/verify 通过，由用户提交。
- **Next session only task**：M2.5-12A。

## 11. M2.5-12 Today integration、core QA 与 configured live acceptance

### M2.5-12A：Enhanced timeline read

- **Unique goal**：唯一负责提供 Today 所需的 legacy/Event 混合 Day timeline endpoint，不改变冻结的旧 snapshot。
- **Prerequisites**：11F frontend integration 已提交；07D canonical Event resource 已稳定。不得要求真实 AMap Key、目标 VM 或 live test。
- **Scope**：权威 Day order；Event discriminator metadata；`category/subtype/event_id/event_role/editable_via`；同日 transport destination/arrival 等渲染所需的最小 Event summary；以及 Today 导航安全判断所需的 provider-aware Place、`needs_location_review`、坐标和 `coordinate_system` metadata。
- **Explicit non-scope**：不重写旧九个 GET、不实现地图或 M3 reorder。
- **Expected files**：enhanced timeline query/API/models/tests。
- **Database/API compatibility**：旧响应 exact shape 不变；新增独立路径或明确版本化 DTO。
- **Tests**：纯 legacy、纯 Event、混合、同日 transport 完整起终点 summary、同日 lodging pair、跨日 pair、discriminator/edit routing metadata、provider-aware Place/coordinate metadata、排序、无 Event orphan、重启读取。
- **Review focus**：双读取来源是否产生不一致；是否使用 `SELECT *`；额外查询是否破坏 snapshot。
- **Commit gate**：旧 API 和新 timeline 测试全部通过，由用户提交。
- **Next session only task**：M2.5-12B。

### M2.5-12B：Legacy/Event rendering 与 authoritative state refresh

- **Unique goal**：Today 只以 enhanced timeline 作为 mixed-day 权威状态，正确区分并渲染 legacy item 与 Event projections。
- **Prerequisites**：12A 已提交。
- **Scope**：角色、category/subtype、时间、起终点摘要、provider-aware Place/coordinate system、现有导航和状态占位；固定时间突出。新版 Today 上的 legacy create/update/delete 成功后，以及 legacy delete 的 uncertain GET reconciliation 完成后，必须重新 GET 当前 Day 的 enhanced authoritative timeline 并整体替换页面状态。新 navigation helper 只为 `needs_location_review=false`、合法坐标且 `coordinate_system=gcj02` 的 AMap 目标生成 URL。
- **Explicit non-scope**：不接 Event edit/delete，不排序、不绘制地图。
- **Expected files**：Today types/API decoding/render components/tests。
- **Database/API compatibility**：旧 M2 mutation response shape 保持不变；不得用其 legacy-only itinerary snapshot 覆盖 mixed timeline，不得临时把 Event projection 降级为 legacy row，也不得依赖页面刷新恢复。
- **Tests**：mixed timeline、single/departure/arrival/check-in/check-out、next item、fixed time、坏 payload 解码；legacy create 后 Event metadata 仍存在；legacy update/delete 后 Event edit routing 正确；uncertain delete reconciliation 后 enhanced state 正确；旧 mutation response 缺 discriminator 时仍由冻结 legacy DTO 正常解码，但不得被当作 mixed-day 权威状态；navigation helper 接受 gcj02 并拒绝 unknown、wgs84、缺失/越界坐标和 review=true，绝不对 unsupported system 静默添加 `coordinate=gaode`。
- **Review focus**：投影是否被误当作独立 Event；destination 是否丢失；time_mode 枚举是否出现在 UI；任何 legacy mutation/reconciliation 是否遗漏 enhanced authoritative refetch。
- **Commit gate**：UI 无 time-mode 文案且现有 Today 回归通过，由用户提交。
- **Next session only task**：M2.5-12C。

### M2.5-12C：Event edit/delete entry

- **Unique goal**：从任一 Event projection 打开 canonical Event 编辑或完整删除流程。
- **Prerequisites**：12B 已提交；08A/08B API 稳定。
- **Scope**：加载 Event；将 persisted category/subtype 以只读形式展示或跳过类型步骤；直接进入对应 subtype form、全部受影响日期 review、expected version、删除整体确认、成功后采用权威 timelines、失败保留状态。
- **Explicit non-scope**：不允许 projection-level details edit/delete，不实现 M3 reorder。
- **Expected files**：Today/wizard integration、Event API client、component/integration tests。
- **Database/API compatibility**：legacy item 继续打开 legacy editor；Event projection 只走 Event API。
- **Tests**：edit UI 不提供 category/subtype 转换；single/pair edit、同 subtype 日期变化、删除确认、不确定结果核对、version conflict、legacy editor 回归。
- **Review focus**：入口是否误调 legacy route；跨日响应是否覆盖当前所选日；删除文案是否说明全部投影。
- **Commit gate**：Event 和 legacy 两套入口不串线，review/verify 通过，由用户提交。
- **Next session only task**：M2.5-12D。

### M2.5-12D：Mobile layout 与 keyboard

- **Unique goal**：完成 wizard、候选列表和 Event 操作在 360/390/430px 及软键盘下的可操作性。
- **Prerequisites**：12C 已提交。
- **Scope**：单列布局、touch target、滚动、底部操作区、长文本、候选列表、pending/error feedback、无横向滚动。
- **Explicit non-scope**：不做 Iteration 1.5 视觉重设计、不引入设计系统或动画扩张。
- **Expected files**：现有/新 feature styles、components、layout tests；必要截图仅使用临时目录。
- **Database/API compatibility**：无后端变化。
- **Tests**：组件可访问性、360/390/430 headless layout、keyboard viewport、touch、无 hover-only 核心操作。
- **Review focus**：保存按钮是否被键盘遮挡；错误时字段是否可恢复；是否产生横向滚动。
- **Commit gate**：三个宽度有实际结果，前端完整 verify 通过，由用户提交。
- **Next session only task**：M2.5-12E。

### M2.5-12E：Mandatory no-key/manual-first full regression 与 device QA

- **Unique goal**：在不依赖真实 AMap Key 或 live provider 的条件下，完成 manual-first 核心全套回归、真实设备验收和可继续执行的核心报告。
- **Prerequisites**：12D 已提交；所有前序单元已通过各自 gate。
- **Scope**：全部 backend/frontend 自动验证、M0—M2 回归、fresh/upgrade migration、manual forms、Manual Place、stubbed AMap、`provider_unconfigured`、Event CRUD、enhanced mixed timeline、Mac Chrome、iPhone/Android、360/390/430、软键盘和后端重启。无 Key 必须正常启动并完成全部 manual-first 流程。
- **Explicit non-scope**：不执行真实 AMap 网络验收，不把 configured provider 标记完成，不修复范围外需求，不开始 M3 或 Iteration 1.5；发现范围外问题只记录。
- **Expected files**：仅回归发现的 M2.5 修复、测试、STATUS 和必要发布/QA 记录。
- **Database/API compatibility**：确认 `0001`、legacy APIs、lockfiles 和生产数据安全；所有测试使用隔离库。
- **Tests**：定向 suites、完整 `./scripts/verify.sh`、migration matrix、360/390/430、软键盘、真实设备编号步骤、AMap stub/unconfigured、Manual Place replay/rollback、backup compatibility preparation；普通测试不访问真实 AMap。
- **Review focus**：数据漂移、回归、秘密、真实设备记录、未完成项是否被误报完成。
- **Commit gate**：所有配置命令退出码为 0，manual/no-key 人工 gate 有实际记录，无 P0/P1 finding；由用户提交。该 gate 允许核心实现继续，但不得单独宣称 configured AMap 或完整计划范围已完成。
- **Next session only task**：M2.5-12F；若合法 Key/目标 VM 不可用，只能请求用户决定继续等待，或另开独立 requirements change session 正式修订需求源及受影响文档。未经该修订、定向 review 和用户 commit，不能自动跳过、声明 reduced completion 或开始 M3。

### M2.5-12F：Configured AMap live acceptance

- **Unique goal**：在批准的目标 VM 环境验证真实 AMap Web Service 搜索、详情、Event transaction Place 复用和失败降级，并记录可复核结果。
- **Prerequisites**：11A、11B、11C1、11C2、11D—11F adapter/backend/frontend integration 和 12A—12E manual-first core integration 均已提交；用户提供合法 Web Service Key、目标 VM 网络权限和批准测试关键词。
- **Scope**：中文关键词、重名 POI、无位置候选、详情解析、provider/ref 复用、Event transaction、配额/错误降级、secret 检查和 manual fallback。
- **Explicit non-scope**：不把真实 Key 写入仓库、日志或 fixture；不修改系统防火墙、不启用 Funnel；不开始 Google、transport lookup、M3 或 Iteration 1.5。
- **Expected files**：必要的 QA/STATUS 记录；只有发现本单元范围内 bug 时，才包含直接相关的 AMap backend/frontend 文件与回归测试。
- **Database/API compatibility**：使用用户批准的隔离 QA 数据库或临时库，不读取 `data/phone-qa.db`，不创建生产 `data/travel.db`。
- **Tests**：先跑全部离线 adapter/manual tests，再执行编号 live steps；记录时间、环境、关键词类别和 sanitized 结果；确认无 Key 退回 `provider_unconfigured` 且 manual provider 始终可用。
- **Review focus**：测试是否真的命中官方 AMap；是否泄漏 Key；provider/ref 是否正确复用；失败是否安全回退；是否把 skipped 误记为通过。
- **Commit gate**：真实测试有可复核记录，任何修复通过定向和完整 verify，无 P0/P1 finding，由用户提交后才可宣称 configured AMap provider 与完整 M2.5 计划范围完成。若前置条件最终不可获得，12F 记为 blocked/not passed，M2.5 保持 open；skipped、deferred 或 unavailable 均不得记作通过。若用户希望缩减范围，必须另开 requirements change session，明确批准并至少审查 `PRODUCT_SPEC.md`、`PLAN_ITERATION_1.md`、本计划、`DECISIONS.md`、`TEST_PLAN.md`、`ROADMAP.md`、`STATUS.md`，按实际影响修订正式需求源与计划，完成定向 review 并由用户 commit 后，才可形成新的 reduced-scope completion 声明。
- **Next session only task**：12F 通过或正式 requirements change 已提交后，重新读取更新后的 Iteration 1 计划；只能在用户明确指定且 M3 前置条件实际满足后开始 M3。否则继续保持 M2.5 open。

## 12. M2.5 完成门槛

以下条件全部满足才能声明 M2.5 完成：

- 01—12F 每个实际执行单元均有独立 session、review、verify 和用户 commit。若 12F 的外部前置条件最终不可获得，它保持 blocked/not passed，M2.5 不完成。只有用户另行批准 requirements change、正式修订 `PRODUCT_SPEC.md` 与 `PLAN_ITERATION_1.md` 以及其他实际受影响的计划/决策/测试/路线/状态文档，并在定向 review 后由用户 commit，才可按新合同重新判断 reduced-scope completion；只更新 STATUS/ROADMAP 不足以改变本 gate。
- `0001_core_schema.sql` 内容/checksum 未改变；最终 `0002`、`0003`、`0004` 各自在独立 commit 后保持 immutable，并通过逐级 fresh/upgrade/rollback/version-name 测试。
- Legacy M2 数据和 API 保持兼容；`event_managed` guard 先于 Event create 上线，Event-backed projection 不能被 legacy mutation 单独修改。
- 所有 category/subtype 可在无 transport provider 情况下手工完成 CRUD。
- Projection preview 与实际写入一致；Event mutation 原子且 Day position 连续；M2.5 reconciliation 遵循稳定 ID、survivor relative order、deterministic compaction、incoming/new tail placement 与 lodging semantic order，并且不会静默丢失 projection-level 用户状态。
- 每个新 Event 都有 immutable create fingerprint/version；v1 existing/no-Place、v2 ProviderPlaceSelection、v3 ManualPlaceDraft 的历史 bytes/replay 均保持，编辑后原始 POST 延迟重放仍收敛，category/subtype 在创建后不可变。
- AMap authoritative Place 只能由服务器在 SQLite write transaction 外按 ref 重新解析，随后在 Event transaction 内原子 create/reuse；客户端 hint/坐标/review 状态不能取得权威性，provider failure 全部零写入。
- 12A—12E manual-first core 不依赖真实 AMap Key 或目标 VM；缺 Key时应用正常启动、AMap 返回 `provider_unconfigured`，Manual Place 与 Event CRUD、mixed timeline、编辑/删除、移动端和键盘路径完整可用。
- Configured AMap 搜索/详情/Event transaction 复用只有在 12F 有真实目标环境结果后才可宣称完成；skipped/deferred/unavailable 不算通过。外部条件缺失不会阻塞 12A—12E，但在当前需求源不变时会阻塞完整 M2.5 和 M3；任何缩减必须先完成正式 requirements-source revision。
- 新 UI 不展示或要求用户选择 `time_mode`。
- 360px、390px、430px、软键盘和触摸路径有实际验证。
- M0—M2 全部回归及仓库完整 verify 通过。
- STATUS 如实记录未完成项；没有开始 M3、Iteration 1.5 或任何 transport 自动识别。

## 13. 明确延后

- Flight、Train、Ferry provider 选择、adapter、review、lookup API 和前端入口。
- Google Place 实际实现。
- Provider/admin settings、认证和安全 credential management；仅属于 Iteration 1.5 contingent candidates，必须先满足 `ROADMAP.md` 与 D-022 的 governance/security gate，本计划不构成实施授权。
- 任意插入/排序、跨日用户移动、状态、JSON backup、完整地点库、DayNote、alternatives、地图、正式 seed 和发布验收；分别按 `PLAN_ITERATION_1.md` 的 M3—M12 执行。
- Iteration 1.5 的最终计划；只有 Iteration 1 review 和冻结后再建立。
