# TripTrack 产品需求规格

## 1. 文档信息

- 产品名称：TripTrack — 私人旅行行程助手
- 文档状态：正式需求源
- 当前版本：1.1
- 最后更新时间：2026-08-25
- 当前首个使用场景：2026 年昆明与大理家庭旅行

本文件是后续设计、实施和验收的需求基准。发生冲突时，应暂停实施并先澄清或修订本文件。

### 需求优先级

- P0：旅行现场必须可用。
- P1：显著改善使用体验。
- P2：可以延后。

### 术语

- 主行程：某一天按确定顺序执行的 `ItineraryItem` 集合。
- 旅行事项：由 `TripEvent` 表达的一次结构化住宿、交通、活动、餐饮或其他安排，是相关业务字段的唯一事实源。
- 时间线投影：由 `TripEvent` 在某一个 `Day` 上生成的 `ItineraryItem`；投影服务于按日展示和排序，不复制为另一份业务事实。
- Legacy item：M2 及之前直接创建、没有关联 `TripEvent` 的 `ItineraryItem`。
- 备选池：某一天尚未进入主行程的 `AlternativeItem` 集合。
- 计划路线：根据主行程地点及其顺序形成的可视化连接，不代表真实移动轨迹。
- 精确位置：经过人工核实、可用于导航的地点名称与经纬度。
- Iteration 1 / Iteration 1.5 / Iteration 2：核心闭环、未来产品化、现场与数据保护增强三个阶段。

## 2. 产品目标

TripTrack 是手机端优先的私人旅行行程执行器，目标是让用户：

- P0：按天查看有序行程，快速找到下一站和重要固定交通时间。
- P0：从精确地点快速跳转高德地图导航。
- P0：在现场创建、编辑、删除、插入、排序及跨日期移动行程。
- P0：记录行程的完成、跳过、评分和体验。
- P0：自动持久化编辑，刷新页面或后端重启后数据不丢失。
- P1：管理每日备选地点，并在备选池和主行程间转换。
- P1：保存每天的文字、待办清单和攻略链接。
- P1：在地图中理解当天地点分布和计划路线。

## 3. 非目标

第一次和第二次迭代均不包含：

- GPS 后台轨迹记录、实际轨迹回放或 GPX 导入。
- 自研语音导航或实时路况导航。
- 自动最优路线排序。
- 自动依据天气修改用户行程。
- 多人实时编辑、复杂账号与权限系统或评论系统。
- 自动抓取小红书或其他第三方内容。
- 完整离线地图。
- 费用分摊。
- AI 自动生成旅行总结。
- 原生 iOS 或 Android App。

## 4. 用户与使用环境

- 主要由一名用户管理和编辑，不设计账号系统。
- 首个场景为四人家庭旅行；父母 50 多岁且有健身习惯。行程偏松弛，同时兼顾自然、人文、美食、咖啡和适量步行。
- 手机端是旅行现场的主要入口；桌面端主要用于旅行前编辑。
- 重点覆盖 360px、390px、430px 手机宽度。
- 应用部署在 Google Cloud VM，仅由连接 Tailscale 的手机或电脑通过私网访问。
- 现场可能出现网络较慢、地图接口失败、页面被后台回收或后端短暂不可达。文本行程和已保存数据不应因地图故障而不可用。

## 5. 核心领域对象

### Trip

一次完整旅行，包含名称、日期范围、简介及按日期排列的 `Day`。

### Day

旅行中的一天，包括：

- 日期、标题、简介。
- 有序主行程。
- 每日备注。
- 每日备选地点池。

同一旅行内日期唯一。

### Place

地点库中的可复用地点，包括：

- 名称、类型、地址。
- 经纬度；未核实时不得编造。
- 可选的高德 POI 信息。
- 推荐上下车点、导航备注、地点介绍和攻略链接。
- `needs_location_review`：未经人工核实的位置必须为 `true`。

M2.5 起，地点支持通用来源语义：

- `source_provider`：当前实现 `amap` 与 `manual`，未来可扩展 `google`。
- `source_ref`：来源系统内的稳定地点标识；不同 provider 的标识不得混用。
- `source_fetched_at`：最近一次取得来源详情的时间。
- `coordinate_system`：坐标所属体系；未知体系不得被静默推断或转换。
- `needs_location_review`：新建手工地点默认是 `true`；具有精确且有效坐标的高德 POI 可以为 `false`。0001 已复核地点的 migration 兼容规则见下文，不能把 legacy manual identity 与新建 `ManualPlaceDraft` 混为一谈。

Provider 与 reference 的组合用于复用 provider-backed 本地 `Place`，不得仅按名称自动合并。现有 `amap_poi_id` 作为兼容字段保留，但不得存放未来 Google Place ID。Manual Place 使用自身稳定 UUID 作为幂等身份，`source_provider=manual`、`source_ref=NULL`，不伪造上游 reference。

同一个 `Place` 可以被多个 `TripEvent` 或 `ItineraryItem` 复用。删除行程实例或 Event 不删除其 `Place`。

#### ManualPlaceDraft

M2.5 的手工地点通过 Event preview/create/update mutation 中的嵌套 `ManualPlaceDraft` 提交，不先调用独立 Place 创建接口。它的稳定字段合同是：

- 必填：客户端生成且重试时复用的稳定 UUID `id`、`name`、`place_type`。`place_type` 映射到现有 `Place.type`；M2.5 不另造枚举，按既有合同接收去除首尾空白后非空、且由客户端稳定复用的机器值。
- 选填：`address`、`latitude`、`longitude`、`coordinate_system`。
- `latitude` 与 `longitude` 必须同时存在或同时为空；提供坐标时必须同时提供 `coordinate_system`。
- 手工坐标不得默认推断为 GCJ-02。不认识或尚未验证的体系使用 `unknown`。
- 服务端固定写入 `source_provider=manual`、`source_ref=NULL`、`needs_location_review=true`；M2.5 客户端不得把手工地点标记为已复核。
- 不按名称合并。UUID 不存在时创建；UUID 已存在且是 manual、规范化 payload 相同时复用；同一 UUID 的 manual payload 不同返回 `409 idempotency_mismatch`；UUID 已属于 provider-backed Place 时返回 `409 place_identity_conflict`。

Event DTO 对同一个地点槽位只允许 `existing_place_id`、`ManualPlaceDraft` 或下述 `ProviderPlaceSelection` 之一。Event create/update、必要的新 Place、projections、positions 与 Day versions 在同一 SQLite transaction 中提交；Event mutation 失败时新 Place 一并回滚，相同 Event UUID/body 重放不得生成重复 Place。M2.5 不提供独立 public `POST /api/places/manual`；独立 Place library 创建和编辑 API 属于 M7。

#### ProviderPlaceSelection 与 AMap 信任边界

M2.5 的 AMap 选择只允许客户端提交稳定业务身份：`provider=amap` 与 `source_ref=<AMap POI ID>`。客户端可以携带仅供界面显示的非权威 hint，但客户端返回的名称、地址、坐标、provider metadata 或 review 状态都不构成可信持久化来源；服务端必须忽略或拒绝把这些值作为 authoritative data。

Event create 请求首先只做足以提取 Event UUID 的 minimal envelope parse，不执行当前最新版完整 DTO validation、不调用 AMap，也不开启 SQLite write transaction。UUID 已存在时必须先按 stored fingerprint version 使用历史 decoder/canonicalizer 比较请求：匹配时直接返回当前 Event；不匹配时立即返回 `409 idempotency_mismatch`。两种结果都不得发送 provider HTTP 或产生数据库写入；stored v2 Event 收到不同 AMap `source_ref` 时尤其不得先查询该 ref。

只有 new UUID create、preview 首次真正消费该 selection，或独立 Event update 更换 provider Place selection 时，后端才在打开 SQLite write transaction 之前，使用仅由服务器持有的 AMap Web Service Key 按 `source_ref` 调用官方详情能力。服务端验证返回 provider/ref 与请求一致、必需字段和坐标合法后，才能生成 normalized authoritative candidate：provider/ref、名称、地址和坐标来自本次服务器解析，坐标系为 `gcj02`；只有完整精确 POI 验证成功时 `needs_location_review=false`。网络请求结束后才允许开启写事务，并在同一事务内按 provider/ref 创建或复用 Place、写 Event、projections、positions 和 Day versions。Event update 是独立 mutation，继续遵守自己的并发合同，不得与 create replay dispatch 混淆。

Timeout、认证或配额错误、缺失 POI、malformed response、ref mismatch 或非法坐标都必须返回脱敏的结构化 provider error，且不创建 authoritative AMap Place、不产生任何 Event mutation 写入；用户可以改用 `ManualPlaceDraft`。不得在 SQLite write lock 内调用 AMap，不得信任前端自称 `review=false`，也不得允许客户端把任意坐标通过把 provider 改成 `amap` 而升级为可信地点。

#### Legacy provider 与坐标回填

0001 允许多个 Place 保存相同的非空 `amap_poi_id`。M2.5 的 provider metadata migration 对每个重复值按 `created_at` 升序、再按 `id` 稳定字典序选择唯一 canonical row：该行回填 `source_provider=amap`、`source_ref=amap_poi_id`。其他重复行保留原 ID、全部字段、旧 `amap_poi_id` 和所有既有引用，但回填为 `source_provider=manual`、`source_ref=NULL`；其旧 `amap_poi_id` 只作为 legacy compatibility information，不再是 authoritative provider identity。非重复且非空的 `amap_poi_id` 正常回填为 authoritative AMap identity；没有非空 `amap_poi_id` 的 legacy row 回填为 `source_provider=manual`、`source_ref=NULL`。不得合并、删除或重写引用。只有 `source_provider=amap` 且 `source_ref` 非空的行参与 provider/ref 唯一约束。

Provider identity 与 coordinate trust 是两个独立维度，manual identity 不等于坐标未经核实。若 0001 row 在 migration 前具有成对、合法的经纬度且 `needs_location_review=false`，0002 必须保留冻结 M2 已用于高德导航的历史语义：回填 `coordinate_system=gcj02` 并保持 `needs_location_review=false`。该规则同样适用于无 `amap_poi_id` 的 legacy Place，以及重复 POI 组中被降级为 manual identity 的 row；因此 `source_provider=manual`、`source_ref=NULL`、`coordinate_system=gcj02`、`needs_location_review=false` 是合法的 legacy 兼容状态。这不是根据 POI ID 推断坐标系，而是保留 M2 已接受并实际作为 Gaode coordinates 使用的复核结果。

若 migration 前 `needs_location_review=true`，或者坐标缺失、不成对、非有限或越界，则不得因存在 `amap_poi_id` 而升级为可信坐标：回填 `coordinate_system=unknown`、`needs_location_review=true`，原有可保存的坐标数值不因 provider identity 被改写。新建 `ManualPlaceDraft` 仍始终是 manual/null ref/review=true，不能借用 legacy compatibility 规则。M7 可以以后人工复核地点，但不属于 provider metadata migration。

### TripEvent

`TripEvent` 是结构化旅行事项的 canonical business entity，负责保存：

- category、subtype 与由服务端从 subtype-specific identifying facts 派生的 canonical title。
- 日期、时间及时区语义。
- 可选的起点、终点或主地点关系。
- subtype-specific details。
- price、currency、reservation 或 booking 信息。
- 属于该事项的 notes。
- 未来外部数据来源的 provenance。
- 并发版本及 created/updated 时间。

一个 `TripEvent` 生成一个或多个 `ItineraryItem` 时间线投影。创建、编辑或删除 Event 时，相关 Event、Place 关系及全部投影必须在同一事务中保持一致，不允许起点/终点或入住/退房形成两份会漂移的业务数据。

每个成功创建的 Event 必须保存不可变的 create idempotency metadata：`create_fingerprint` 与正整数 `create_fingerprint_version`。其业务语义是对服务端验证和规范化后的原始 Event create request 计算稳定 digest，而不是对之后可编辑的当前 Event 状态计算。普通 Event edit、M4 schedule mutation 和 M5 projection status mutation 都不得写入或更新这两个值；Event 删除时它们随 Event 删除。产品合同不锁定 SQLite 物理类型，digest 使用 SHA-256 或 schema review 批准的等价稳定算法。Fingerprint version 表示 create request canonicalization contract，不是 database schema version；既有 Event 的 stored version 和 digest 永不升级或重算。

Create contract 版本链固定为：

- `v1`：M2.5 初始 Event create，支持无 Place 或 `existing_place_id`；不支持 provider-backed draft、`ManualPlaceDraft` 或 M3 placement fields。全部既有合法 v1 canonical bytes 永久不变。
- `v2`：AMap `ProviderPlaceSelection` 上线时启用，并保留 v1 的输入能力。Provider-backed selection 的 fingerprint 只包含 tagged `provider` 与稳定 `source_ref`，不包含服务器取得的名称、地址、坐标、raw payload 或 transient search fields；AMap 详情未来变化不得使原始用户请求失去 replay 能力。
- `v3`：`ManualPlaceDraft` 上线时启用，并保留 v1/v2 的输入能力。Manual branch 纳入稳定 Place UUID 与规范化的用户业务字段；不得改变任何既有 v1/v2 canonical bytes。
- `v4`：M3 positional create 上线时启用，并保留此前全部 Place 输入能力；新增客户端提交的 `day_versions` 与 `projection_targets`。旧 Event 不迁移到 v4。

每个版本都覆盖 Event UUID 之外、该版本中会决定初始 canonical Event 的全部用户输入，并排除 created/updated timestamps、mutable Event version、派生 projection IDs、派生 `time_mode`、provider raw response 和 response metadata；v1—v3 也不包含 M3 placement fields，v4 按上述合同明确纳入客户端提交的 placement/version fields。规范化必须固定 key order、decimal/date/time/timezone 表示及 absent optional field 与 explicit null 的规则，不得依赖语言运行时字典插入顺序。

Event create POST 必须先做只足以提取 Event UUID 的 minimal envelope parse；该阶段不运行最新版完整 DTO validation、不发送 provider HTTP，也不开启 SQLite write transaction。UUID 已存在时，服务端先读取 stored fingerprint version，再用该历史版本的 request decoder/canonicalizer 校验 incoming body；不得先用当前最新版 DTO 拒绝旧请求。Digest 相同则返回当前 canonical Event并标记 replay/reconciled，即使 Event 已经被编辑或应用已升级到 M3；不同则返回 `409 idempotency_mismatch`。匹配和不匹配都不得调用 AMap 或其他 provider，也不得进行数据库写入。UUID 不存在时才使用当前 create contract version 做完整验证，并在该版本需要 provider selection 时完成事务外的服务器权威解析。不得从当前 Event details 反推原始 POST、不得仅按 UUID 无条件接受，也不得修改旧 Event 的 stored fingerprint。

所有新 Event 都必须包含 `category`、`subtype`、足以派生 canonical `title` 的 subtype-specific identifying facts，以及能生成 projection 的单日锚点或起止日期。客户端不直接创建或编辑 canonical `title`；服务端在 validated subtype facts 存在后派生并持久化它。`notes`、`price_amount` 和 `currency` 可选；`price_amount` 与 `currency` 必须同时存在或同时为空。`price_amount` 使用非负十进制表示，不使用浮点数；`currency` 使用三个 ASCII uppercase letters。`duration_minutes` 若存在必须是正整数。Event `notes` 是该事项的业务备注，不是 M8 `DayNote`。

下方字段矩阵描述产品级逻辑业务字段，不允许同一事实同时以共用关系型字段和 `details_json` 两份值保存。Canonical `title` 的映射固定为：transport 由 origin/destination/service identifying facts 形成；lodging/activity/dining/other 的必填 `name` 是 subtype-specific identifying fact，服务端以后基于经验证的值形成 `title`，但不得借 title derivation 改写 concrete details 中保留的原始字符串，也不再保存另一份可独立编辑的 title truth。`notes`、`price_amount`/`currency` 与 primary/origin/destination Place relations 是 Event-level common truth；它们虽然按适用 subtype 列在矩阵中，但不复制进 concrete details。日期时间、reservation 等其余事实也各自只有一个 canonical 值；versioned `details_json` 只承载经 concrete details model 验证的 subtype-specific 表示，不是客户端可写的任意 JSON。

本节矩阵是产品级 Event facts 与 requiredness 的需求源；`PLAN_M2_5.md` 的“05B Transport/lodging details authoritative contract”在该产品边界内进一步冻结四个 schema-v1 concrete details models 的 exact storage surface、null/serialization、string 与 chronology 语义。两层分别回答“产品有哪些事实”和“05B 的 `details_json` 精确保存哪些字段”，不是两套可互相覆盖的业务字段合同。

### ItineraryItem

某一天时间线上的一条具体安排。它可以是 `TripEvent` 的按日投影，也可以是 M2 及之前创建的 legacy item。它可以引用一个 `Place`，也可以是不含地点的任务，例如寄存行李或午休。

至少包含：

- 所属日期、标题、类型、排序位置。
- 可选的建议开始时间、建议结束时间、预计停留时间。
- 兼容时间模式、优先级、状态。
- 描述、用户备注、评分、跳过原因。
- 可选的实际体验备注和实际停留时间。

Event-backed projection 还包含 `event_id` 和 `event_role`。投影负责 `day_id`、position、按日展示标题、planned start/end、place 关系以及 status、rating 等 projection-level 状态；canonical Event 详情只能通过 Event API 修改。

M2 既有 item 不自动转换或推断为 `TripEvent`，其 `event_id` 保持为空，并继续通过冻结的 legacy API 创建、读取、编辑和删除。Event-backed projection 不允许通过 legacy item mutation 单独修改或删除。在第一个 Event create API 可以写入 projection 之前，服务端 mutation boundary 必须已对此返回结构化 `event_managed` 冲突，不能只依赖前端隐藏入口。

`time_mode` 暂时保留为数据库与旧 API 的兼容字段。新 Event API 不接收用户提供的 `time_mode`，新 UI 不显示“时间模式”或下列枚举名称；后端按 Event 语义为 projection 推导：

- transport：`fixed`。
- lodging 的 check-in 和 check-out：`fixed`。
- activity 或 dining 的 `reservation_status=reserved` 且有具体时间：`fixed`。
- activity、dining 或 other 有时间但不是硬预约：`suggested`。
- 没有时间：`flexible`。

### TripEvent 分类与创建

M2.5 的一级 category 与稳定机器 subtype 为：

- `transport`：`flight`、`train`、`ferry`。
- `lodging`：`lodging`。
- `activity`：`attraction`、`check_in_spot`、`experience`。
- `dining`：`breakfast`、`lunch`、`dinner`、`cafe`、`other_dining`。
- `other`：`other`。

Subtype 是不随界面语言变化的机器值。Activity 与 dining 的 `reservation_status` 只允许 `not_required`、`recommended`、`required`、`reserved`。`reservation_details` 非空时必须同时提供 `reservation_status`；反向不要求，四种 status 都可以没有 details，`not_required` 也可以附带例如 walk-in 说明。下列矩阵是 M2.5 产品级 category/subtype 业务事实的唯一需求源；后续计划、模型、表单和测试必须保持一致。05B 与 05C concrete details 的 exact storage matrices 由 `PLAN_M2_5.md` 在不增加产品事实的前提下规范化列出。

05B schema v1 的每个 concrete details object 都有 required、non-null、exact subtype token 的 `kind`。其 optional fields 可以 omitted 或显式 JSON `null`，二者没有业务差异；canonical JSON 保留完整字段 surface，并把空值写为 `null`。05B 保留的 business strings 使用 strict、nonblank Unicode string 语义并原样保存：普通短字段最多 256 Unicode code points，`check_in_instructions` 最多 2000；详细边界见 `PLAN_M2_5.md` 与 D-038。

05C schema v1 的九个 activity/dining/other subtype 都以必填 `name` 作为 title-identifying business fact，并复用 details-v1 的 strict、nonblank、原值保留字符串语义；`name` 最多 256 Unicode code points。`reservation_details` 与 `recommended_dishes` 都是最多 2000 Unicode code points 的 free-form text，不是 list、object、booking confirmation 或结构化 menu。`duration_minutes` 若存在必须是正整数。05C 的 `date` 与可选 local time/duration 只是 canonical business facts；本阶段不增加 timezone、DST/chronology、duration-derived end time 或跨午夜推断。

完整 details domain 由 13 个 exact subtype branches 组成，并在 05C 以唯一公共类型 `EventDetails` 表达。它只组合经验证的 concrete details，不是 Event common + details envelope，也没有 unknown-kind fallback；`other` 是精确 subtype，不是 catch-all。

#### `transport / flight`

- 必填：`flight_number`、`origin_name`、`destination_name`、`departure_date`、`departure_time`、`arrival_date`、`arrival_time`。
- 选填：`origin_place_id`、`destination_place_id`、`origin_timezone`、`destination_timezone`、`origin_terminal`、`destination_terminal`、`gate`、`seat`、`cabin`、`booking_reference`、`price_amount`、`currency`、`notes`。
- 不另设与 `departure_date` 重复的 `flight_date`。

#### `transport / train`

- 必填：`train_number`、`origin_name`、`destination_name`、`departure_date`、`departure_time`、`arrival_date`、`arrival_time`。
- 选填：`origin_place_id`、`destination_place_id`、`origin_timezone`、`destination_timezone`、`carriage`、`seat`、`ticket_gate`、`booking_reference`、`price_amount`、`currency`、`notes`。

#### `transport / ferry`

- 必填：`service_or_route`、`origin_name`、`destination_name`、`departure_date`、`departure_time`、`arrival_date`、`arrival_time`。
- 选填：`origin_place_id`、`destination_place_id`、`origin_timezone`、`destination_timezone`、`seat_or_cabin`、`booking_reference`、`price_amount`、`currency`、`notes`。

`check_in_deadline`、`suggested_airport_arrival` 与 `suggested_terminal_arrival` 不属于 05B schema-v1 canonical transport schedule facts。仅用 LocalTime 无法无歧义表达前一日或跨午夜 operational reminder；三者延后到未来独立冻结的 operational/reminder metadata contract。当前可在 Event `notes` 中记录非结构化提醒；M2.5 不为它们发明 LocalDateTime、duration、offset 或 relative-minutes schema。

#### `lodging / lodging`

- 必填：`name`、`check_in_date`、`check_in_time`、`check_out_date`、`check_out_time`。
- 选填：`primary_place_id`、`room_type`、`booking_reference`、`price_amount`、`currency`、`phone`、`check_in_instructions`、`notes`。
- `check_out` 当地 wall-clock datetime 必须严格晚于 `check_in`。Check-out date 较晚时允许；同日仅允许 `check_out_time > check_in_time`；日期更早、同日相等或同日更早均拒绝。M2.5 不允许零时长住宿，也不引入两端 timezone；未来 instant-aware lodging validation 需另行批准。

#### `activity / attraction|check_in_spot|experience`

- 必填：`name`、`date`。
- 选填：`primary_place_id`、`arrival_time`、`duration_minutes`、`reservation_status`、`reservation_details`、`price_amount`、`currency`、`notes`。
- `date` 是 projection Day anchor，不得省略。

#### `dining / breakfast|lunch|dinner|cafe|other_dining`

- 必填：`name`、`date`。
- 选填：`primary_place_id`、`arrival_time`、`reservation_status`、`reservation_details`、`recommended_dishes`、`price_amount`、`currency`、`notes`。
- `date` 是 projection Day anchor，不得省略。Dining 的 `price_amount` 可表示预算或预计消费；M2.5 不区分会计意义上的实际支出与预算。

#### `other / other`

- 必填：`name`、`date`。
- 选填：`primary_place_id`、`time`、`duration_minutes`、`price_amount`、`currency`、`notes`。
- `name` 是用户提供的 identifying fact，服务端据此形成 canonical `title`；`date` 是 projection Day anchor，不得省略。

Activity 与 dining 的 `reservation_details` 是当前 reservation state 的自由文本补充，`recommended_dishes` 是 dining 自由文本；M2.5 不把二者解析为 list 或 object，也不由 status 推导 booking confirmation。Activity、dining 与 other 的日期、当地时间和 duration 不建立 ordering、timezone 或 end-time 合同；这些 details 本身不生成 projection 或 `time_mode`。

上述合同不包含 provider 自动查询字段。未来交通自动结果只能预填同一合同中允许用户提供的业务事实；canonical `title`、版本和其他 service-owned metadata 仍不可由客户端直接编辑。不保存完整 provider raw response。

创建流程固定为 category → subtype → subtype-specific 手工表单 → 投影预览 → 原子保存。M2.5 是 manual-first：所有类别仅凭手工填写即可完整创建、编辑和删除。

Event 一旦创建成功，其 `category` 与 `subtype` 在 M2.5 和 Iteration 1 中均不可变；即使两个 subtype 当前生成相同 role，也不支持类型转换。编辑流程固定使用已存在的 category/subtype，直接进入对应 subtype 表单、projection preview 和保存，不向用户提供类型选择。未来 Event update 对可编辑 Event state 使用 full replacement semantics，不是 PATCH-style partial mutation；若用户需要改变类型，应创建新的正确 Event，再经明确确认删除旧 Event，系统不得把类型转换暗中实现为 delete+create。Event update 必须拒绝 category/subtype 变化且零写入，稳定错误码在 M2.5-08A API review 中从结构化 conflict 或 immutable-field validation 中冻结一种。

M2.5 不实现 Flight、Train 或 Ferry 自动识别。只有在合法、稳定的数据 provider 经批准后，才可作为独立未来扩展分别规划；不得抓取 12306、票务网站或其他未授权网页服务。

投影规则（M2.5 Event-backed projections）：

| Canonical details | 条件 | 按顺序生成的 role | Day anchor | `planned_start` | `place_id` |
| --- | --- | --- | --- | --- | --- |
| `flight`、`train`、`ferry` | `departure_date == arrival_date` | `single` | `departure_date` | `departure_time` | `origin_place_id` |
| `flight`、`train`、`ferry` | `arrival_date > departure_date` | `departure`、`arrival` | 各自使用 `departure_date`、`arrival_date` | 各自使用 `departure_time`、`arrival_time` | 各自使用 `origin_place_id`、`destination_place_id` |
| `lodging` | 同日或跨日 | `check_in`、`check_out` | 各自使用 `check_in_date`、`check_out_date` | 各自使用 `check_in_time`、`check_out_time` | 两者都使用 `primary_place_id` |
| `attraction`、`check_in_spot`、`experience` | 始终 | `single` | `date` | `arrival_time` | `primary_place_id` |
| `breakfast`、`lunch`、`dinner`、`cafe`、`other_dining` | 始终 | `single` | `date` | `arrival_time` | `primary_place_id` |
| `other` | 始终 | `single` | `date` | `time` | `primary_place_id` |

- Transport 的 same-day/cross-day 判断只比较两端各自的 local calendar date，不做 UTC 或 timezone-normalized date 比较。同日 transport 的 arrival date/time 不写入 projection planned fields；标题与 enhanced Event metadata 仍须完整表达 origin → destination、arrival 和两端 timezone。
- 上表中 pair 的顺序是产品语义的一部分：跨日 transport 固定为 `departure → arrival`，lodging 固定为 `check_in → check_out`；同日 lodging 仍生成两条。
- M2.5 由 Event 生成的全部 projections 都固定 `planned_end=NULL`，没有例外。Projection 只表达 Event anchor；canonical arrival、check-out 与 duration facts 继续只保留在 Event details。
- `duration_minutes` 不计算 `planned_end`，不改变 Day，不产生额外 projection，也不触发 rollover、truncate、wrap、warning 或 rejection。包括 `23:30:00 + 180 minutes` 及更大的合法正数在内，projection 仍只保存原 local `planned_start` 与空 `planned_end`。
- 所有 `planned_start` 都原样使用 details 中的 local wall-clock `LocalTime`；不转换 UTC、不猜 timezone。Activity/dining 的 `arrival_time` 或 other 的 `time` 为空时，`planned_start=NULL`。
- 对应 Place relation 为空不是错误，projection 的 `place_id` 保持为空；不得在 primary/origin/destination 之间 fallback、互换或猜测。
- Event 任一必需 anchor date 超出 Trip 范围或缺少对应 Day 时，整体拒绝且不返回部分 projections；系统不自动扩展 Trip 日期。
- M2.5 新 projection 只追加到对应 Day 尾部；任意位置插入和排序属于 M3。同一 Event mutation 对每个受影响 Day 的 `order_version` 至多递增一次。

Transport 的 `departure_date` 和 `arrival_date` 是两端各自的当地日期，flight/train/ferry 使用同一 chronology contract。`origin_timezone` 与 `destination_timezone` 各自 independently optional；两者都存在、都缺失或只存在一个都可进入验证。`arrival_date < departure_date` 始终拒绝，不受 timezone 是否存在影响；timezone 非空时必须是合法 IANA name。

任一 endpoint timezone 缺失时，不执行 absolute-instant comparison，也不根据 `(date, time)` tuple 或当地钟面大小推断实际先后；第一层 date ordering 通过后，同日 `arrival_time <= departure_time` 仍可保存。保存前的 projection preview 必须显示“时间顺序未验证” warning，即使当地钟面看似递增；该 user-visible warning 由 preview/service response 承载，不由 05B details model 或纯 projection descriptor 生成。

两端 timezone 都存在时，每个 `(local date, local time, IANA timezone)` 必须恰好映射到一个真实 instant。Spring-forward gap 等 nonexistent local time 必须拒绝，不得 normalize、前移、后移或静默选 offset；fall-back overlap 等 ambiguous local time 也必须拒绝，schema v1 不引入 `fold` 或 explicit UTC offset，也不默认选择 `fold=0`/`fold=1`。只有两端都 unique-resolved 后才要求 `arrival_instant > departure_instant`；相等或更早都拒绝。允许 same-date、overnight、cross-date 与 multi-day，只要满足以上规则。任何路径都不得伪造 duration；05B details validation 也不生成 warning、projection 或 `time_mode`。

Projection reconciliation 的稳定 identity 映射为：role 不变时保留原 ID；`single → departure + arrival` 时原 `single` ID 改作 `departure` 并新建 `arrival`；`departure + arrival → single` 时保留 `departure` ID 改作 `single` 并删除 `arrival`；lodging 普通日期编辑中 `check_in`/`check_out` 各自保留 ID。不允许随机删除全部 projection 再重建。M5 引入 projection-level 用户数据后，任何 reconciliation 若将删除含非默认 status、rating、experience、skip reason 或 projection user note 的 projection，必须默认拒绝并返回结构化 warning/conflict；只能在用户显式确认重置后继续，不得静默丢失。具体确认 UX 在 M5 实施前冻结。

M2.5 reconciliation 的稳定 position 原则是保留 retained projection 相对于同一 Day 其他 surviving items 的相对顺序，而不是保留原 numeric position。服务端先取得 mutation 前的权威序列，移除 leaving projections，再按原相对顺序把 survivors 稳定压缩到 `0..n-1`；因此前置 item 离开时，retained projection 的 ID 和相对位置不变，但 numeric position 可以确定性减小。Retained ID 若 Day 改变，则从旧 Day 移除并追加到目标 Day 尾部；新 ID/role 也追加尾部。同一 mutation 有多个 projections 进入同一 Day 时，作为连续尾部 block 按稳定 semantic role order 排列，当前 lodging order 为 `check_in → check_out`。

若同日 lodging 一个 role 留在该 Day、另一个进入，而简单尾部插入会造成 `check_out < check_in`，则保留两个 ID，从 surviving sequence 取出 retained lodging role，并把两条作为 `check_in → check_out` 连续 block 一起追加到尾部；其余 survivors 相对顺序保持。若两个 roles 原已在同 Day且 membership 都未变化，则保留其相对于 survivors 的原有合法顺序，不要求相邻，但 numeric positions 可以因其他 item 离开而压缩。每个受影响 Day 最终 positions 必须严格连续、每个 item 恰有一个 position；只有实际成员或顺序变化的 Day 才递增 `order_version`，每 Day 每次 mutation 至多一次。任何 expected Event/Day version conflict 都必须逐表零写入。

### DayNote

每天的整体备注，不属于某个具体地点。Iteration 1 支持普通文字、待办清单和外部链接；Iteration 2 增加图片、图片说明和图片排序。

### AlternativeItem

属于某一天的备选项目。第一版使用简单备选池，不设计复杂条件引擎。

- 默认不进入主时间线，也不接入主计划路线。
- 有位置时可查看详情和地图标记。
- 可指定插入位置加入主行程。
- Legacy 主行程项目可移回当天备选池。
- Iteration 1 的 M9 只支持 legacy itinerary item 与 alternative item 双向转换，以及独立 alternative draft 的创建和编辑。
- 任一 `event_id` 非空的 projection，无论 single 或 multi-role，都不得复制、移动或转换为 Alternative；服务端返回结构化 `event_alternative_unsupported`，Event 与全部 projections 保持不变。
- Alternative 不保存或复制 Event `details_json`，不删除 canonical `TripEvent`，也不建立第二份 canonical data。结构化 Event alternatives 只有在未来单独冻结 Event reference/lifecycle 后才能实现，当前不承诺版本归属。

## 6. 状态定义

Iteration 1 的 `ItineraryItem` 仅支持：

- `planned`：未开始。
- `completed`：已完成。
- `skipped`：已跳过。

标记完成时可填写 1 至 5 分评分、实际体验备注和可选的实际停留时间。评分若存在必须是 1 至 5 的整数。

标记跳过时可填写：天气、时间不足、排队过长、临时关闭、兴趣不大、交通问题或其他；选择“其他”时允许填写说明。

每次状态改变必须持久化；刷新页面和后端重启后仍须保留。

## 7. 行程 CRUD 与排序行为

Event-backed projection 的业务内容由 Event API 统一管理；legacy item 继续使用原 item API。单独操作 departure、arrival、check-in 或 check-out projection 必须被拒绝。编辑多日 Event 时，由后端在单事务中协调投影日期、角色、位置和受影响 Day 的顺序版本。

- 创建：可在末尾或用户指定的两个项目之间创建。
- 查看：按日期及稳定顺序展示完整详情。
- 编辑：Legacy item 可编辑本实例字段；Event-backed projection 的业务内容通过 Event API 编辑；地点库字段需通过地点编辑处理。
- 删除：Iteration 1 和 M2.5 使用二次确认后的直接删除。删除 Event 时原子删除其全部 projections，但不删除 Place；legacy item 保持已冻结的直接删除语义。Iteration 1 不实现 soft delete、recycle bin 或恢复 UI；这些属于 Iteration 2，只能通过正式 roadmap/decision 修订提前。
- 复制：Legacy item 或 canonical Event 可在 M7 明确业务语义下复制并复用原 `Place`；不得只复制一个 Event projection，也不得错误共用 projection 状态和用户备注。该复制能力不等于 M9 alternatives 转换；M9 排除全部 Event-backed projections。
- 插入：在所选相邻项之间建立新顺序。
- 拖动排序：保存最终顺序，不以纯前端临时状态作为成功。
- 跨日期移动：Legacy item 或符合 M4 simple-move 资格的 single Event 可选择目标日期和位置，不复制 `Place`；multi-role Event 及任何会改变 role set 的日期变化通过 canonical Event schedule mutation 和 projection reconciliation 完成，不能单独移动其中一个 role。
- 移入备选池：仅 legacy item 可从主时间线移除并生成或恢复当天备选关系；Event-backed projection 返回 `event_alternative_unsupported`。
- 从备选池加入：独立 AlternativeItem 或 legacy 转换记录可在指定位置进入主时间线，备选记录移除或标记已启用；M9 不由此创建 TripEvent。

每一天主行程的排序位置必须唯一、确定且连续，或采用等价的稳定排序表示。所有写入成功后，界面、数据库、刷新后的顺序及地图编号必须一致。插入、删除、排序和移动必须同步更新受影响日期的计划路线。

M2.5 的 Event create 仍只向每个受影响 Day 尾部追加 projection。M3 开始，新 UUID 的 Event create 使用 fingerprint/create-contract v4：请求携带每个受影响 `day_id` 唯一一份 `expected_order_version`，并为服务端根据 canonical Event 计算出的每个 `event_role` 提供恰好一个 `{day_id, target_position}`。Role 集合不得缺失或额外，role 的 Day 必须与服务端计算结果一致；同日 lodging 的 `check_in` 必须排在 `check_out` 前。Event、全部 projections、全部 Day version 和位置在一个事务内验证及写入，任一冲突零写入。Existing UUID 不得先经过 v4 required-field validation，而必须按 stored v1/v2/v3/v4 decoder 重放；旧 Event 的 fingerprint 不迁移。M3 仍不允许单独移动 multi-role projection 或借排序修改 canonical Event 语义。

M3 完整序列 reorder 除成员集合和 `order_version` 外，还必须保护同日 lodging semantic order：同一个 lodging Event 的 `check_in` 与 `check_out` 都位于该 Day 时，完整序列中的 check-in index 必须小于 check-out index；中间允许其他 item。反转请求返回结构化 `semantic_order_conflict`，不得自动交换，positions 与 Day version 零变化。

M2.5 的 full-replacement Event update 可以按上述 tail reconciliation 规则处理同 subtype 日期变化。M4 上线后，该接口演进为 full-replacement non-schedule update：只允许不会改变 projection Day mapping 或 role set 的 subtype identifying facts、notes、booking、price、reservation、same-Day time 等业务字段；任何会改变 Day membership、增删 Day 或改变 role set 的 full-replacement generic Event update request 都返回 `event_schedule_mutation_required` 且零写入，即使 Event version 当前也不能绕过 Day version protection。

M4 的 concurrency-safe Event schedule mutation 统一处理 single Event move、transport single↔pair、lodging 日期变化和其他会改变 projection Day mapping 的修改。请求携带 `expected_event_version`、old/new union 中每个受影响 Day 的精确 `expected_day_versions`、更新后的 schedule 字段，以及按服务端 old/new projection plans 要求的 `projection_targets`。M4 只继承 M2.5 的 stable projection identity、role mapping 和 state-safety 原则，不继承 M2.5 的尾部 placement policy；经验证的 `projection_targets` 是 resulting positions 的唯一事实源。服务端在单事务中计算 old/new plans、确定 retained/new IDs、验证 exact Day/version/target sets、Trip、roles、目标 positions 和 semantic ordering，再按 targets 构造并连续化最终序列。用户选择目标非空 Day 的 position 2 时，成功结果必须位于规范化后的 position 2；尾部位置也必须由客户端显式提交，不存在隐式 tail fallback。任一冲突返回结构化 409 且 Event、projections、positions 和 Day versions 全部不变；成功时每个实际变化 Day 至多增版一次。用户仍不得单独移动 multi-role projection。

Simple single move 只适用于 activity、dining、other 和原本 `departure_date == arrival_date` 的 same-day transport。Activity/dining/other 把 canonical `date` 改为 target Day 并保持时间和其他字段；same-day flight/train/ferry 必须把 departure/arrival date 一起设置为 target Day，保持两端 local time、timezone、地点和其他字段，并继续生成 `single`。只改一端日期必须拒绝；same-day→cross-day 属于完整 schedule edit。Cross-day transport 与 lodging 不允许使用 simple move，只能修改 canonical Event schedule。

## 8. 地图与计划路线

地图表达计划路线，不表达真实 GPS 轨迹。

### Iteration 1

- 按日期查看当天正式行程中的地点。
- 地图先派生 Event-aware logical route occurrences，再做坐标过滤；不得把 projection compatibility relation 与同一个 canonical Event endpoint 重复计为两个节点，也不得按全局 Place ID 粗暴去重。
- Legacy item 只以 `projection.place_id` 作为 map source。Event-backed transport 使用 canonical origin/destination semantic endpoints，不再把兼容 `projection.place_id` 另算一个节点；同日 transport 恰有一个 origin occurrence 和一个 destination occurrence。Activity/dining/other 使用 canonical primary Place；lodging 使用 canonical primary Place 与当天 check-in/check-out occurrence。Cross-day transport 按当天 role 选择当前 endpoint，同时保留完整 Event relation。
- Logical occurrence identity 至少区分 Day、Event/itinerary occurrence 与 semantic endpoint role。不同 Event 再次访问同一 Place 必须保留为真实重复 stop；只消除同一 Event、同一 role 因 projection/canonical 双重表示产生的 duplicate。
- AMap 几何数据必须在每个 endpoint 独立校验坐标：只有合法且 `coordinate_system=gcj02` 的 Place 才能直接进入 marker、polyline、route-ordering geometry 或 camera bounds。`unknown`、`wgs84`、缺失体系或非法坐标不得静默当作 GCJ-02 或静默转换。
- 按主行程顺序编号。
- 使用简单折线连接相邻且坐标可被当前地图 provider 安全渲染的地点；仅有数值坐标不构成可渲染资格。
- 点击标记查看行程项摘要和高德导航入口。
- 备选地点使用视觉上可区分的半透明标记。
- 无定位任务不显示地图标记。
- 备选地点不编号进入主序列，也不接入主路线。

坐标不受当前 AMap geometry 支持时，文本时间线、Event 和 Place 查看编辑仍须正常，并显示“该地点坐标无法用于当前地图”的可理解状态；该点不生成 marker 或折线端点。同日或跨日 transport 的两端分别过滤，只有一端可渲染时不得构造假完整线路，并须将 route geometry 标记为 incomplete。未来 WGS84→GCJ-02 转换必须有独立、显式且经过测试的转换合同，不属于当前 M10 默认范围。

高铁、飞机、观光车和未知交通方式可使用简化虚线，不得伪装成真实道路路线。

### Iteration 2

- 高德驾车和步行真实道路路线。
- 路线缓存。
- 插入、删除和排序后的局部重新计算。
- 当前手机位置显示。
- 第三方路线请求失败时降级为简单折线。

## 9. 具体可验收行为

### 插入

Given 主行程为 `A → B → C`，When 用户在 A 与 B 间插入 X，Then 结果为 `A → X → B → C`：

- 排序正确，其他无关顺序不变。
- 地图标记编号更新。
- 原 A→B 计划段失效。
- Iteration 1 生成 A→X 与 X→B 简单连线。
- 刷新后仍保持该顺序。

### 删除

Given 主行程为 `A → B → C`，When 用户确认删除 B，Then 结果为 `A → C`：

- B 不再出现在主行程，A 与 C 成为相邻项目。
- 地图更新为 A→C。
- B 对应的 `Place` 不受影响。
- Iteration 1 直接删除 B，不提供应用内恢复；soft delete/recycle bin 只在 Iteration 2 正式规划后适用。

### 拖动排序

Given 主行程为 `A → B → C`，When 将 C 拖到 A 与 B 之间，Then 结果为 `A → C → B`：

- 数据库顺序与界面顺序一致。
- 地图编号与线路同步。
- 刷新后顺序不回退。

### 跨日期移动

Given 一个行程项位于 8 月 3 日，When 用户将其移至 8 月 4 日并选择位置，Then：

- 8 月 3 日不再包含该行程实例。
- 8 月 4 日在所选位置出现该实例。
- `Place` 数据不重复创建。
- 两天的排序、地图编号与路线均正确更新。

### 备选加入主行程

Given 独立备选项目 X 不在主时间线和主路线、仅显示为备选标记，且 X 不是 Event-backed resource，When 用户选择“加入主行程”并指定位置，Then：

- X 进入指定位置。
- X 从备选池移除或标记为已启用。
- 地图编号更新，主路线连接 X。
- 刷新后结果不回退。

### 主行程移回备选池

Given legacy item X 位于主行程，When 用户将 X 移回备选池，Then：

- X 从主时间线移除并重新出现在当天备选池。
- X 的 `Place` 保留。
- X 不再编号或接入主路线。
- 刷新后结果不回退。

## 10. 页面规格

### 今日

默认页面，突出日期、当日主题、完成进度、下一站、重要固定交通时间、有序时间线、高德导航按钮、状态操作、当日备注和备选地点池。创建结构化事项时使用 category-first 多步表单，并在保存前展示将影响的日期和投影。

### 全部行程

支持查看所有日期、进入单日编辑、创建和编辑、排序、跨日期移动，并查看已完成和已跳过项目。

### 地图

支持日期切换、当天主行程标记、简单计划路线、备选标记、标记摘要和高德导航。

### 地点库

支持新增、编辑、搜索地点，查看地点被哪些行程项引用，以及从地点库创建行程项。M2.5 先提供高德关键词搜索、候选选择、详情确认、Place 创建或复用及手工兜底；完整地点库在后续里程碑完成。仍被引用的地点不得无提示删除。

### 设置

支持完整 JSON 导出和导入、数据状态、应用版本、健康检查状态，以及 Iteration 2 的 PWA 安装信息。

## 11. 每日备注

Iteration 1 支持：

- 新增、编辑和删除文字。
- 新增清单及勾选清单项。
- 新增链接，编辑链接标题与摘要。
- 调整备注块顺序并持久化。

链接只保存用户提供的外部 URL，不自动抓取受限制网页内容。Iteration 1 删除备注必须二次确认并直接删除，不承诺应用内恢复。

## 12. 外部导航

每个有精确位置的行程项支持打开高德导航、在网页地图中查看和复制地址。终点应尽量使用经人工核实的经纬度与名称，不得只依赖模糊文本搜索。

导航必须同时要求 `needs_location_review=false`、经纬度成对且在合法范围，以及 `coordinate_system` 为目标导航 provider 明确支持的体系。AMap 在当前合同中只接受 `gcj02`；`unknown`、未经批准转换的 `wgs84`、缺失或越界坐标均不得生成导航 URL，也不得静默添加 `coordinate=gaode`。未经人工核实的地点必须设置 `needs_location_review = true`，不得编造坐标。无精确位置时隐藏或禁用导航，并清楚说明原因。

## 13. 数据持久化与备份

- SQLite 数据库位于 `data/`，用户图片位于 `data/uploads/`，备份位于 `data/backups/`。
- SQLite 启用外键；适合时启用 WAL 和 `busy_timeout`。
- Iteration 1 支持完整 JSON 导出和空目标恢复；导入前验证格式及引用关系。目标必须是空数据库或执行计划明确定义的空 Trip store，不允许覆盖、合并或重复写入非空正式数据。
- 首次 restore 成功后，对同一已非空目标再次 restore 必须返回结构化 conflict 且数据库完全不变。“相同输入幂等成功”不适用于 JSON restore。
- 完整 JSON 必须覆盖 TripEvent、projections、legacy items 与 Place provider provenance；不得包含 AMap API Key 或任何未来 credential。
- M11 种子行程导入必须幂等，重复执行不得产生重复数据；这是与 backup restore 不同的独立合同。
- 自动测试使用独立临时数据库，禁止操作生产数据库。
- 后端重启后数据仍存在。
- 保存过程显示保存中、成功或失败；失败不得被静默吞掉。

## 14. 错误与降级

错误必须结构化、可理解、可重试，并保留用户尚未成功保存的编辑：

- API 不可达或返回错误：显示失败状态和重试入口。
- 保存失败：不得假装成功；保留表单内容。
- 地图加载或高德接口失败：降级到文本行程、地址复制及可用的外部导航入口。
- 高德 Place provider 未配置、超时或失败：明确显示 provider 状态并允许继续使用手工地点，不阻断 legacy CRUD 或手工 Event 表单。
- 地点无坐标：不显示标记或导航，并提示需核实位置。
- 排序冲突：拒绝含糊结果，重新加载最新顺序后允许用户重试。
- 重复提交：Event create 等获准 mutation 按各自幂等合同避免重复；JSON restore 对非空目标返回 conflict，不把重复导入伪装成幂等成功。
- 非法导入文件：拒绝导入并报告可定位的验证错误，不污染现有数据。
- 链接格式错误：阻止保存并指出字段。
- 数据库忙或锁定：在有限次数安全重试后明确报错，不丢弃编辑。

地图或路线失败不得阻断文本行程查看，也不得导致用户编辑丢失。

## 15. 非功能需求

- 手机端优先；360px、390px、430px 均无横向滚动。
- 触摸目标适合手机，不依赖 hover；底部导航不得遮挡内容或表单。
- 软键盘弹出时表单可操作。
- 下一站、固定交通时间和导航等关键按钮在户外强光下可识别。
- 页面刷新不得出现前端路由 404。
- 所有 `/api` 输入均需验证，健康检查不暴露敏感信息。
- 不提交秘密、`.env` 或生产数据。
- Iteration 1 的 AMap Web Service Key 只由后端环境变量读取；不得返回前端、写入日志或进入旅行数据导出。缺 Key 不得阻断 manual-first CRUD。
- 单用户环境保持实现简单，可在约 4GB 内存 VM 上运行。
- 默认单个 Uvicorn worker。
- 生产服务只监听 localhost，通过 Tailscale Serve 提供 HTTPS；不得开放公网应用端口。
- 生产环境倾向由 FastAPI 同源提供前端构建文件。

## 16. 迭代划分

### Iteration 1

- 按天行程及行程项 CRUD。
- Category-first 的 manual-first 结构化事项创建。
- `TripEvent` 与单日/多日时间线投影。
- 高德地点搜索、选择、Place 创建或复用，以及手工地点兜底。
- 任意插入、拖动排序和跨日期移动。
- 地点库。
- 状态、评分和跳过原因。
- 每日文字、清单和链接备注。
- 简单备选池。
- 高德导航链接。
- 地图标记和简单折线。
- SQLite 持久化及完整 JSON 导入导出。
- 云南行程种子数据；真实坐标必须人工核实。
- 手机响应式。
- Tailscale 私网部署。

在当前需求源不变时，M2.5 的 configured AMap live acceptance 是完整 M2.5 的完成条件。若合法 AMap Web Service Key、目标 VM 网络或其他明确外部条件不可获得，12A—12E 的 no-key/manual-first 核心仍可完成，但 12F 保持 blocked/not passed，M2.5 保持未完成，依赖“M2.5 complete”的 M3 不得开始。Skipped、deferred 或 unavailable 均不等于 passed。

若用户决定正式缩减该验收范围，必须另开 requirements change session，明确批准并按实际影响修订本需求源、Iteration 1/M2.5 计划、相关决策、测试计划、路线图和状态，完成定向 review 并提交后，才可按新合同声明 reduced-scope M2.5 完成并满足 M3 前置条件。只更新 STATUS/ROADMAP 不足以改变需求；Codex 不得因环境缺失自行降低范围。

### Iteration 2

- 真实驾车和步行路线。
- 路线缓存及局部更新。
- 图片备注、图片压缩和缩略图。
- 当前手机位置。
- PWA 和基础离线只读查看。
- 软删除和回收站完善。
- 自动备份完善。
- 手机交互和诊断信息优化。

Iteration 1、未来产品化阶段与 Iteration 2 的能力归属以 `docs/ROADMAP.md` 为准；详细执行步骤不在本产品规格中重复。

## 17. 完成定义

### Feature Done

需求与验收场景明确；实现、必要测试和错误处理完成；相关自动测试通过；适用的手机手工测试有实际结果；文档同步。仅“代码已经编写”不算完成。

### Milestone Done

里程碑内所有功能达到 Feature Done；lint、typecheck、测试和 production build 均按仓库实际配置通过；关键集成流程有实际结果；`STATUS.md` 更新，未完成项和人工测试如实记录。

### Iteration Done

迭代范围内所有里程碑完成；端到端核心流程、持久化、备份恢复、地图降级及目标手机宽度通过实测；无 P0/P1 Bug；未把下一迭代功能提前计入。

### Release Ready

Iteration Done 条件满足；目标 VM 私网部署验证通过；刷新路由、后端重启持久化、高德导航、JSON 恢复和秘密扫描有实际结果；发布报告列出版本、命令、设备、风险和回退方案。

## 18. 开放问题

- 高德 Web Service Key 的申请方式、配额、目标 VM 网络和代表性 POI 实测尚待确认；缺 Key 时手工地点与核心 CRUD 必须继续可用。
- 云南实际地点坐标及推荐上下车点尚待人工核实。
- Iteration 2 图片的最大尺寸与压缩参数尚待确定。
- 离线编辑是否进入 Iteration 2；当前只确定基础离线只读查看。
- 完整地点库除 provider 搜索外是否需要本地全文搜索，仍可在 M7 规划时决定。
