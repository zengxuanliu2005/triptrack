# TripTrack 测试计划

## 1. 测试目标

测试优先保护旅行现场的真实数据与核心闭环：

- 行程数据不丢失，状态和备注可持久化。
- 排序稳定，插入、删除及跨日期移动正确。
- 主行程与备选池转换正确。
- 地图标记、编号、计划路线与时间线一致。
- 手机端可操作，保存失败明确可见。
- 完整 JSON 备份能够在隔离环境恢复。
- `TripEvent` 与一个或多个按日 projections 始终一致，legacy M2 数据与 API 不回归。
- AMap Place provider 失败或缺少 Key 时，manual-first Event 与地点流程仍可完整使用。

## 2. 测试层级

### 后端单元测试

覆盖排序位置计算、任意插入、删除后重新相邻、跨日期移动、TripEvent details 校验、纯 projection generation、时间模式推导、状态枚举校验、1 至 5 分评分、跳过原因、备选池双向转换、导入格式与引用验证、幂等种子导入。对边界、重复请求和事务失败编写明确断言。

### API 测试

覆盖 `/api` 下的 Day、Place、ItineraryItem CRUD，以及新增的 Place provider 和 Event preview/create/read/update/delete；继续覆盖排序接口、跨日期移动、AlternativeItem、DayNote、JSON 导入导出、错误响应结构、不存在资源、非法输入和重复请求。验证失败请求不留下部分写入。

### 前端单元和组件测试

覆盖 legacy/Event 混合时间线、category/subtype wizard、全部 manual forms、projection review、AMap 候选选择和 fallback、插入按钮、编辑表单、删除确认、状态切换、评分和跳过原因、备选池、每日备注、保存中/成功/失败反馈、无坐标时隐藏导航，以及地图失败时文本仍可用。

### 前后端集成测试

覆盖新增后刷新仍存在、排序后刷新仍存在、后端重启后仍存在、备选加入后地图更新、删除后相邻路线更新，以及导出 JSON、清空隔离测试库、重新导入后的数据一致性。

### 地图测试

Iteration 1：

- 标记编号与主行程顺序一致。
- 地图数据来自 projection-associated Place 和 canonical Event 的 primary/origin/destination Place relations，不从 `details_json` 猜测。
- Same-day transport 的 origin 与 destination 都进入 marker、navigation 和 route ordering；cross-day transport 在对应日期使用各自 endpoint。
- 简单折线只连接相邻且坐标可被当前地图 provider 安全渲染的地点；unsupported coordinate system 不得进入几何数据。
- 备选点仅显示备选标记，不接入主路线。
- 无坐标任务不显示标记。
- 地图加载失败时文本行程和编辑仍可用。

Iteration 2：

- 使用 mock 测试高德路线，不依赖真实高德 API 完成自动测试。
- 插入、删除和排序仅使相关路线段失效。
- 第三方路线失败时降级为简单折线。

## 3. 手机手工测试

每次发布候选至少覆盖：

- 360px、390px、430px 视口，无横向滚动。
- iOS Safari 与 Android Chrome；记录真实设备和版本。
- 竖屏主流程。
- 软键盘弹出时编辑、保存和关闭表单。
- 触摸拖动及误触检查。
- 底部导航不遮挡正文、按钮或表单。
- 长标题、长地址、长备注和长链接摘要。
- 户外强光下快速扫读下一站、固定交通时间与导航按钮。
- Category/subtype 多步表单的前进、返回、取消和 subtype 变更确认。
- AMap 候选列表触摸选择、慢网响应和 manual fallback。
- Projection review 与保存按钮在软键盘弹出时仍可操作。

## 4. 核心验收场景

以下场景必须使用隔离测试数据库和已核实的测试夹具。理想邦、文笔村、大理古城和才村只作为名称标识；测试不得临时编造坐标。

### 场景 A：插入、排序、刷新与删除

前置条件：某测试日主行程包含相邻的“理想邦”与“文笔村”，二者的测试位置数据已核实；记录初始 JSON 导出。

步骤与预期：

1. 在理想邦和文笔村之间插入“测试咖啡店”；预期时间线变为“理想邦 → 测试咖啡店 → 文笔村”，编号和两段简单折线同步更新。
2. 将测试咖啡店拖到该日另一个指定位置并保存；预期界面与 API 返回顺序一致，其他项目相对顺序不变。
3. 刷新页面；预期拖动后的顺序不回退。
4. 确认删除测试咖啡店；预期删除前出现二次确认，确认后项目不再位于主行程。
5. 检查删除前后的地点；预期原相邻项目重新相邻，地图编号和简单折线同步，测试咖啡店对应 Place 不被意外删除。

清理：删除本场景创建的行程实例；若测试专用 Place 不再被引用，按地点删除规则清理；与初始导出比较，确认除预期测试记录外无残留。需要恢复时只向空的隔离测试库导入初始 JSON。

### 场景 B：备选池双向转换

前置条件：同一测试日中“大理古城”为独立 AlternativeItem 或可转换的 legacy item，“才村”为主行程项目；两者都不是 Event-backed projection。

步骤与预期：

1. 选择大理古城“加入主行程”，插入才村之后；预期大理古城离开或标记退出备选池，进入才村之后，地图编号更新并接入主路线。
2. 刷新；预期上述状态和顺序保持。
3. 将大理古城移回备选池；预期它退出主时间线和主路线，Place 保留，并重新以备选标记出现。

清理：确保大理古城恢复为初始备选状态；比较相关 Day、AlternativeItem、ItineraryItem 和 Place 数量，确认没有重复。

### 场景 C：完成与跳过

前置条件：准备两个状态为 `planned` 的测试景点。

步骤与预期：

1. 将景点一标记为已完成，填写 1 至 5 分评分、体验备注和可选实际停留时间；预期保存成功，刷新后字段保留。
2. 将景点二标记为已跳过，选择规定原因并填写必要说明；预期保存成功，刷新后原因保留。
3. 尝试非法评分；预期前端阻止或 API 返回结构化验证错误，原数据不变。

清理：将两个测试景点恢复为 `planned` 并清空测试评价字段，或删除专用测试实例。

### 场景 D：每日备注

前置条件：使用不含测试备注的隔离测试日。

步骤与预期：

1. 添加文字备注；预期保存反馈明确，刷新后保留。
2. 添加含多个项目的清单并勾选一项；预期勾选状态持久化。
3. 添加合法外部链接及标题、摘要；预期原 URL 被保存，不触发第三方内容抓取。
4. 调整三类备注块顺序；预期刷新后顺序一致。

清理：逐项确认删除测试备注，确认该日其他备注未改变。

### 场景 E：JSON 导出与恢复

前置条件：完成上述测试数据准备，使用隔离源数据库和另一个空目标测试数据库。

步骤与预期：

1. 导出完整 JSON；预期文件可解析，包含版本/格式信息和所有相关实体。
2. 将 JSON 导入空目标测试数据库；预期格式与引用验证通过。
3. 核验 Trip、Day、provider-aware Place、TripEvent、ItineraryItem projections、legacy items、AlternativeItem、DayNote 的数量、标识、引用、provider provenance、顺序、状态和内容一致；导出中不得包含 API Key 或 credential。
4. 再次向同一目标导入相同 backup；预期返回结构化 conflict，且目标数据库逐表逐字段完全不变。相同输入不得被当作幂等成功。

M11 seed 另行验证相同受管种子重复执行的幂等性；该合同与 JSON restore 无关，不能用于放宽上述空目标限制。

清理：删除本场景的两个临时数据库、导出文件及临时上传目录；不得清空或改写生产 `data/travel.db`。

## 5. 失败场景

每个失败场景均需验证错误可理解、可重试且没有错误的成功提示或部分数据：

- 断网时保存、API 返回 500、SQLite busy。
- 连续快速点击保存、重复提交排序请求。
- 地图接口不可用。
- 无效 URL、非法评分、空名称、超长文本。
- 无效 JSON、引用缺失的 JSON、向非空目标重复 restore。
- 浏览器刷新、页面被后台回收、后端进程重启。

断网或服务失败恢复后，应能重试尚未成功保存的编辑。地图接口不可用时，时间线和已保存数据仍须可查看。

## 6. 数据安全

- 自动测试使用每次独立创建的临时数据库。
- 不得读取、清空或改写生产 `data/travel.db`。
- 普通自动测试和 QA 不得读取、清空或改写 `data/phone-qa.db`；需要人工 QA 时只能使用用户另行批准的隔离数据库。
- 上传测试使用临时目录，不使用 `data/uploads/` 的生产内容。
- 测试结束清理临时数据库、上传、备份和导出文件。
- 备份恢复必须先在测试目录验证，不得直接覆盖生产库。
- 测试夹具不得包含真实 API Key、秘密或未经确认的坐标。

## 7. 发布门槛

- P0 和 P1 Bug 为零。
- 仓库配置的自动测试全部通过。
- 前端 lint、typecheck、测试和 production build 全部通过。
- 后端单元、API 和集成测试全部通过。
- 手机核心流程在目标宽度和真实浏览器通过。
- JSON 导入导出及空测试库恢复通过。
- 后端重启持久化通过。
- 地图失败降级通过。
- 仓库中不存在秘密、`.env` 或生产数据误提交。

## 8. 测试结果记录格式

后续在 `STATUS.md` 或 `RELEASE_REPORT.md` 中逐项记录，不得只写“测试通过”：

| 字段 | 记录要求 |
| --- | --- |
| 命令或场景 | 完整命令，或可重复的人工步骤编号 |
| 日期 | `YYYY-MM-DD` |
| 结果 | 通过、失败或未运行 |
| 失败原因 | 实际错误摘要；通过时写“不适用” |
| 是否已修复 | 是、否或不适用，并链接 Bug |
| 复测结果 | 修复后的命令、日期和结果 |
| 人工验证设备 | 设备、操作系统、浏览器及版本；自动测试写“不适用” |

## 9. M2.5 专项测试

本节增加 M2.5 的必要覆盖，不替代或删除 M0—M2 既有测试。普通自动测试不得访问真实 AMap、`data/travel.db` 或 `data/phone-qa.db`；真实 AMap 只在明确 opt-in 的目标 VM QA 中运行。

### Compatibility

- `backend/migrations/0001_core_schema.sql` 内容和 checksum 不变。
- 空临时库按 0001→0002→0003→0004 顺序迁移；重复启动不重复应用。
- 0002、0003、0004 各自从前一个真实已应用版本升级：真实 0001 rows→0002、真实 0002→0003、真实 0003→0004。
- 0003 首次提交即为 immutable create fingerprint/version 提供最终存储位置；覆盖尚无 Event create API 时的安全启动，以及 schema review 冻结的 nullable/NOT NULL 中间策略。0003 提交后 07C 不得回头补字段。
- 每个 migration 的中途失败都完整回滚，不留下半套本版本 schema；migration version/name 与文件一致。
- 任何已提交历史 migration 都保持 immutable，后续启动不会按新内容重新解释已记录版本，也不以修改旧文件补齐 schema。
- M1 九个 GET 和 M2 mutation 的 exact response shape 不变。
- Legacy item 的 create/read/update/delete 与重启持久化不变。
- 新数据库列不会因 `SELECT *` 传入 `extra=forbid` Pydantic 模型而破坏旧读取。
- Legacy rows 保持 `event_id=NULL`，不发生自动推断或转换。

### Place provider schema

- 非重复且非空 `amap_poi_id` 的既有 Place 回填为 authoritative AMap/ref；没有非空 POI ID 的既有 Place 回填为 manual/null ref。Provider identity 不直接决定 coordinate trust 或 review 状态。
- 重复非空 `amap_poi_id` 的真实 0001-shape fixtures 覆盖 created_at 不同，以及 created_at 相同、id 不同；按 created_at/id 只选择一个 authoritative AMap row。
- 重复组中两行均被 itinerary item 引用时，升级后两个 Place、全部原字段、旧 `amap_poi_id` 和引用保持不变；非 canonical 行变为 manual/null ref，旧 POI ID 不再参与 authoritative identity，coordinate trust 继续按其 migration 前 review/coordinates 独立判断。
- 重复 fixture 升级后 AMap provider/ref unique index 成功建立，再次打开数据库结果稳定；不得按名称合并或删除行。
- `amap_poi_id` 与 AMap provider reference 保持兼容，不接受 Google reference。
- Manual Place 默认 `needs_location_review=true`。
- 精确有效 AMap POI 与不完整候选的 review 状态分别有明确断言。
- 经纬度必须成对、有限、合法，并与 `coordinate_system` 一致；未知体系不静默转换。
- Legacy coordinate trust fixtures 必须覆盖：无 `amap_poi_id`+合法成对坐标+review=false → manual/null ref/gcj02/review=false 且导航保留；被降级 duplicate+合法坐标+review=false → manual/null ref/gcj02/review=false 且导航保留；无 POI+合法坐标+review=true → manual/null ref/unknown/review=true 且导航阻断；有 POI 但坐标非法或不完整 → provider identity 可为 AMap，但 coordinate unknown/review=true 且导航阻断；缺失 coordinate pair 不得生成导航。
- Post-0002 冻结 legacy Today 与 provider-aware navigation helper 都只接受 review=false、合法成对坐标和 `gcj02`；拒绝 unknown、wgs84、缺失/越界坐标和 review=true，且不静默添加 `coordinate=gaode`。测试必须明确证明 provider=manual 不会单独禁用合法 legacy reviewed gcj02，也不会让新 ManualPlaceDraft 越过 review=true。
- 同一 `(provider, ref)` 的创建或并发请求只复用一个 Place。
- 同名不同 ref 不合并；切换 provider 不因名称相同产生错误复用。
- Provider 重新解析不静默覆盖用户已经编辑的本地字段。

### Event models

#### 05A Common Event contract tests

- Exact category/subtype pair matrix：覆盖全部 13 个合法 pair，并拒绝所有 category/subtype cross-pair、大小写变体、前后 whitespace 和未知值，不做 silent normalization。
- Common Create 只接受 `id`、`trip_id`、`category`、`subtype`、`notes`、`price_amount`、`currency`、`primary_place_id`、`origin_place_id`、`destination_place_id`；前四项缺失即拒绝，其余 optional nullable，omitted/explicit null 均覆盖。逐项证明 `title`、`details`、`details_json`、`details_schema_version`、`version`、`create_fingerprint`、`create_fingerprint_version`、timestamps、`time_mode`、subtype-specific fields、provider raw fields 和 typo fields 因 `extra="forbid"` 被拒绝。
- Common Update 是 full replacement common state：`notes`、`price_amount`、`currency` 和三个 Place IDs 六个 nullable fields 均须显式出现，`null` 可清除；遗漏任一字段拒绝。逐项证明 `id`、`trip_id`、`category`、`subtype`、`title`、`details`、`details_json`、`details_schema_version`、persisted `version`、fingerprint metadata、timestamps、`time_mode` 与 subtype-specific fields 被拒绝。独立 concurrency precondition 使用 `expected_version`，不把 persisted `version` 当作 writable state。
- Common Persisted/Read 只接受 explicit common relational projection：`id`、`trip_id`、`category`、`subtype`、`title`、`notes`、`price_amount`、`currency`、三个 Place IDs、`details_schema_version`、`version`、`create_fingerprint`、`create_fingerprint_version`、`created_at`、`updated_at`；不接受 raw `SELECT *` extra columns 或 `details_json`。
- Persisted `details_schema_version`、`version`、`create_fingerprint_version` 分别覆盖 1 与大于 1 的 positive integer，并拒绝 0、negative、bool 和 non-integer；details schema version 不得被实现为 `Literal[1]`。`create_fingerprint` 只接受 exact lowercase 64-character SHA-256 hex，拒绝 uppercase、非 hex、长度不足/超出。
- UUID fields 覆盖标准 parser 可接受的合法 textual variants、canonical string serialization 与 malformed rejection；不要求输入文本预先为 lowercase canonical spelling，也不查询 FK existence。
- `price_amount`/`currency` 覆盖 both-null、both-non-null、任一单独存在；decimal JSON string 转为 non-negative finite decimal，zero 和不限小数位的合法值接受，JSON number/binary float、negative、NaN、Infinity 拒绝。Currency 只接受三个 ASCII uppercase letters，拒绝 lowercase、whitespace、non-ASCII 和错误长度。
- `title` 仅在 Persisted/Read 出现；Common Create/Update 拒绝。`notes` Create/Update/Persisted 往返时不 silent strip/lower/blank-to-NULL，且不自创 max length。
- Shared Local Date 覆盖 ISO date 与 `date` semantic type，并明确拒绝 `datetime`。
- Shared Local Time JSON 合法 fixtures 精确覆盖 `"00:00:00"`、`"08:30:00"`、`"12:34:56"`、`"23:59:59"`；它们解析为无 tzinfo、零 microseconds 的 `datetime.time`。
- Shared Local Time JSON 拒绝 `"08:30"`、`"8:30:00"`、`"08:30:0"`、`"08:30:00.0"`、`"08:30:00.1"`、`"08:30:00.123"`、`"08:30:00.000000"`、`"08:30:00Z"`、`"08:30:00+08:00"`、`"08:30:00-07:00"`、空字符串、whitespace-padded strings，以及 `"24:00:00"`、`"12:60:00"`、`"12:00:60"` 等 malformed/range-invalid strings；不 trim、round、truncate、silent add/remove seconds 或做 offset normalization。
- Shared Local Time Python semantic tests 覆盖 `time(..., microsecond=0, tzinfo=None)` PASS、非零 microseconds FAIL、aware `time` FAIL、`datetime` object FAIL；canonical JSON serialization 精确断言 `time(8, 30, 0) -> "08:30:00"` 与 `time(8, 30, 5) -> "08:30:05"`，seconds 不得省略，不输出 fractional seconds、timezone suffix 或 offset。本 05A gate 不测试 chronology、departure/arrival、check-in/out 或 reservation。
- Timezone 使用 `ZoneInfo`，接受 `Asia/Shanghai`、`America/Los_Angeles`、`UTC`，拒绝 invalid IANA name 和 fixed-offset substitute，不 fallback UTC。
- 所有 05A DTO 都明确证明 no `details`、no `details_json`、no subtype-specific fields、no `time_mode`；不以 `dict[str, Any]`、permissive envelope、fake union 或 whole-model `strict=True` 规避字段合同。

#### 05B frozen transport/lodging model coverage

05B tests 直接验证四个 concrete models；不得依赖或促成 production four-branch partial union。以下 A—U 是 implementation gate 的完整 frozen matrix：

- **A. Four exact field matrices**：测试侧独立 hard-code 下列 expected sets，再断言实际 `model_fields`/等价 production surface 恰好相等；不得从 production model metadata 生成 expected sets：
  - Flight required non-null：`kind`、`flight_number`、`origin_name`、`destination_name`、`departure_date`、`departure_time`、`arrival_date`、`arrival_time`；optional nullable：`origin_timezone`、`destination_timezone`、`origin_terminal`、`destination_terminal`、`gate`、`seat`、`cabin`、`booking_reference`。
  - Train required non-null：`kind`、`train_number`、`origin_name`、`destination_name`、`departure_date`、`departure_time`、`arrival_date`、`arrival_time`；optional nullable：`origin_timezone`、`destination_timezone`、`carriage`、`seat`、`ticket_gate`、`booking_reference`。
  - Ferry required non-null：`kind`、`service_or_route`、`origin_name`、`destination_name`、`departure_date`、`departure_time`、`arrival_date`、`arrival_time`；optional nullable：`origin_timezone`、`destination_timezone`、`seat_or_cabin`、`booking_reference`。
  - Lodging required non-null：`kind`、`name`、`check_in_date`、`check_in_time`、`check_out_date`、`check_out_time`；optional nullable：`room_type`、`booking_reference`、`phone`、`check_in_instructions`。Lodging field surface 无 timezone。
- **B. Required omission/null**：对四个 models 的每个 required field 分别做 omission 与 explicit `null` regression，二者都 FAIL；不得用 default 补 `kind` 或 identifying/schedule fact。
- **C. Optional omitted/null/canonical key**：每个 optional field 分别覆盖 omitted PASS、explicit `null` PASS、两者对应 domain field value 都为 `None`；两种输入的 `model_dump(mode="json")` 结果必须相同、包含完整正式 field surface，且该 optional key 存在并为 JSON `null`。不得用 `exclude_none=True` 或 `exclude_unset=True` 形成 canonical details。测试不得要求两种输入的 `model_fields_set` 相同、为空或被删除；framework-internal provenance 不是 contract assertion，若被观察，最多只能证明其差异不影响 domain value 与 canonical dump。
- **D. Strict business strings and limits**：对所有 retained string fields 参数化拒绝 int、float、bool、bytes、collection/object；`""`、`" "`、`"\t"`、`"\n"`、`" \t\n "` 按 Unicode whitespace blank policy FAIL。Non-ASCII whitespace fixtures 还必须覆盖单个 IDEOGRAPHIC SPACE `"\u3000"` FAIL、多个 `"\u3000\u3000"` FAIL、mixed Unicode-whitespace-only `" \t\u3000\n"` FAIL；nonblank control `"\u3000A\u3000"` PASS 且原值保留。`"ABC"`、`" ABC "`、`"A B"` 也 PASS 且 dump 保留原值；不得把 05B Unicode blank policy 混同于 05A persisted title 的 SQLite ASCII-space trim contract。所有 short fields 按未修改原值计数，保留 ASCII 256 code points PASS/257 FAIL，并以 UTF-8 多字节但单 code point 的 `"你"` 冻结 `"你" * 256` PASS、`"你" * 257` FAIL。`check_in_instructions` 同时覆盖 ASCII 2000 PASS/2001 FAIL，以及 `"你" * 2000` PASS、`"你" * 2001` FAIL，以检测误用 `len(value.encode("utf-8"))`；计数单位仍是 Unicode code points，不是 bytes 或 grapheme clusters。`phone` 只按 strict/nonblank/256 测试，不加入 phone parser；不得 normalization flight/train number、booking reference 或其他 strings。
- **E. Exact `kind` literal**：每个 model 只接受自己的 exact lowercase token；missing、null、其他三个 token、大小写变体、前后 whitespace、alias 都 FAIL。
- **F. Runtime extra rejection and no common-field duplication**：除 A 的独立 exact-surface assertions 外，使用其余字段全部合法的 payload 做代表性 runtime validation：Flight 加 `carriage`、Train 加 `gate`、Ferry 加 `ticket_gate`、Lodging 加 `departure_date`，以及至少一个 transport model 加 `room_type`，均必须以该 target field location 的 `extra_forbidden` ValidationError FAIL，确保失败原因与其他字段无关；不要求 subtype × field 全笛卡尔积。另逐项把 `category`、`subtype`、`title`、`notes`、`price_amount`、`currency`、`primary_place_id`、`origin_place_id`、`destination_place_id`、`details_schema_version`、`schema_version`、`version`、fingerprint metadata、timestamps 作为 extra 输入并断言 FAIL；`origin_name`/`destination_name`/lodging `name` 仍是合法 identifying facts。
- **G. No deferred auxiliary fields**：Flight 的 `check_in_deadline`、`suggested_airport_arrival` 与 Ferry 的 `suggested_terminal_arrival` 均因 `extra="forbid"` FAIL；不得以 LocalTime、LocalDateTime、duration、offset 或 relative-minutes 旁路加入。
- **H. Transport date ordering**：flight/train/ferry 对 `arrival_date < departure_date` 始终 FAIL，覆盖 both/none/only-one timezone；same-date、next-date 与 multi-day 进入后续相应规则。
- **I. Two-timezone absolute chronology**：两端 timezone 都有值时，两 endpoint 先按 IANA zone/date unique-resolve，再比较 instants；`arrival_instant > departure_instant` PASS，不能用 local `(date,time)` tuple 代替。
- **J. Missing-timezone chronology**：仅缺 origin、仅缺 destination、两端都缺分别覆盖；只执行 H 的 date ordering，不比较 wall clock。同日 `arrival_time < departure_time` 与 equal 都 PASS；05B model 不生成 warning、duration、projection 或 `time_mode`。
- **K. DST unique local time PASS**：用固定 IANA/date fixtures 验证唯一 wall-clock 可解析，例如 `2026-03-08 03:30:00 America/New_York`；不得依赖机器当前 timezone 或运行日期。
- **L. DST nonexistent local time FAIL**：固定 fixture `2026-03-08 02:30:00 America/New_York` 在任一 transport endpoint 都 FAIL；不得 shift/normalize 或静默选择 offset。
- **M. DST ambiguous local time FAIL**：固定 fixture `2026-11-01 01:30:00 America/New_York` 在任一 endpoint 都 FAIL；不得默认 `fold=0`/`fold=1`，schema 不含 fold/explicit offset，direct Python `time(..., fold=0/1)` 也都不能绕过拒绝。
- **N. Equal absolute instant FAIL**：例如冬季 `10:00:00 Europe/London` departure 与同日 `18:00:00 Asia/Shanghai` arrival 表示相同 instant，必须 FAIL。
- **O. Cross-timezone clock appears earlier but instant later PASS**：例如同日 `10:00:00 Asia/Shanghai` departure、`09:00:00 Europe/London` arrival，unique-resolved arrival instant later，必须 PASS。
- **P. Clock appears later but instant earlier FAIL**：例如同日 `10:00:00 Europe/London` departure、`17:00:00 Asia/Shanghai` arrival，local clock later但 arrival instant earlier，必须 FAIL。
- **Q. Lodging same-day wall-clock rule**：同日 `check_out_time > check_in_time` PASS；equal 与 earlier FAIL。
- **R. Lodging cross-date rule**：checkout date later 无条件通过 time comparison layer，包括次日相同或更早 clock；checkout date earlier FAIL。不得加入 lodging timezone、instant/DST 或 duration。
- **S. No public partial production union at the 05B milestone**：05B completion baseline的production exports/symbols不存在 `EventDetails`、`TripEventDetails`、`ManualDetails` 或其他公共 four-branch union；若 discriminator测试使用`TypeAdapter`，只能test-local。05C合法发布exact complete13-branch `EventDetails`时，本milestone-sensitive scanner必须按下文05C gate O最小演化，只豁免该完整alias并继续拒绝partial/secondary aliases；不得把本条原样用于拒绝合法complete union。
- **T. JSON round-trip with canonical nulls**：四个 models 都覆盖 omitted input → model → full canonical JSON dump with all optional null keys → validate，以及 explicit-null input 的同路径；两条路径的 domain values 与 canonical dumps 相同。Pydantic 可以保留不同的 `model_fields_set` 或等价 internal provenance；测试不要求其相等、为空、被删除或被归一化，只要求它不影响 canonical business semantics。
- **U. No time/provider/raw payload**：逐项拒绝 `time_mode`、duration、provider fields、provider/raw payload、carrier/operator、address、URL、`reservation_status`、`confirmation_number`、`room_number` 与其他矩阵外字段；details JSON 只含 A 中 frozen surface。

所有 05B date/time tests 必须复用 committed 05A `LocalDate`、`LocalTime`、`IanaTimezone`，并保留 exact `HH:MM:SS`、second precision、no offset、no fractional seconds。DST/zone fixtures 必须写死 calendar date 与 IANA zone，测试进程 timezone、当前日期或夏令时状态不得影响结果。

#### 05C frozen activity/dining/other 与 complete `EventDetails` gate

05C focused tests 是 implementation gate，不是 later-coverage 摘要。Expected field/model/branch/token/limit sets 必须由 test side 独立 hard-code；不得从 production `model_fields`、shared base、union、registry或constraint metadata生成 expected value再自证。Negative payload除目标错误外其余字段必须合法，必要时断言 target location与`extra_forbidden`/validation type；不得 skip、xfail或conditional bypass。

- **A. Exact nine subtype/model matrices**：恰好覆盖 `attraction→AttractionDetails`、`check_in_spot→CheckInSpotDetails`、`experience→ExperienceDetails`、`breakfast→BreakfastDetails`、`lunch→LunchDetails`、`dinner→DinnerDetails`、`cafe→CafeDetails`、`other_dining→OtherDiningDetails`、`other→OtherDetails`，不重新定义05B models。测试侧分别 hard-code exact field sets与required sets：
  - 三个 activity：required `kind/name/date`；optional `arrival_time/duration_minutes/reservation_status/reservation_details`。
  - 五个 dining：required `kind/name/date`；optional `arrival_time/reservation_status/reservation_details/recommended_dishes`。
  - Other：required `kind/name/date`；optional `time/duration_minutes`。
  - 每个 model 的 actual `model_fields`/等价 surface 必须恰好相等；任何额外或缺失字段失败。每个 required field分别 omission FAIL、explicit null FAIL；不得以default补值。
- **B. Exact strict `kind`**：九个 model 各自只接受自己的 lowercase exact token且无default。对每个 model覆盖 missing、null、其他05C token、至少一个05B token、大小写变体、前后whitespace、unknown、int/float/bool/bytes/collection；全部FAIL。JSON Schema的`kind`必须是required string exact const。`other`不得接受unknown kind。
- **C. Optional/null/canonical semantics**：对每个 concrete model的每个optional field durable覆盖 omitted PASS、explicit null PASS、两者domain value均为`None`、`model_dump(mode="json")`含完整正式surface与该null key、两种canonical dump完全相同。不得canonical使用`exclude_none`/`exclude_unset`，不得断言两种input的`model_fields_set`相同或要求其被清空；internal provenance non-normative。
- **D. `name` strict short string**：全部九个`name`参数化拒绝int、float、bool、bytes、bytearray、list、dict、object；`""`、ASCII whitespace、`\u3000`与mixed Unicode-whitespace-only失败；`"ABC"`、`" ABC "`、`"A B"`、`"\u3000A\u3000"`原样保留。Test-owned边界覆盖ASCII 256 PASS/257 FAIL、`"你"*256` PASS/257 FAIL、combining sequence恰好256/257 code points、以及leading/trailing whitespace使原值恰好256/257的trim-before-count fixture；证明按原值Unicode code points，不按bytes、graphemes或trimmed value。
- **E. Long free-form strings**：activity/dining的`reservation_details`与dining的`recommended_dishes`分别覆盖strict primitive拒绝、Unicode blank、original preservation、ASCII 2000/2001、multibyte `"你"*2000/2001`、combining 2000/2001 code points与trim-before-count 2000/2001。二者domain value必须是string，不得被split/parse为list/object；expected 2000 limit由test hard-code。
- **F. Strict `duration_minutes`**：activity与other分别覆盖 omitted/null PASS、`1`与一个更大int PASS；0、negative、`True`、`False`、`1.0`/`30.0`、numeric string、`Decimal("30")`、bytes与其他non-int FAIL。没有max，至少一个large positive integer PASS。Dining携带`duration_minutes`必须 isolated `extra_forbidden`；不产生end time/warning/projection。
- **G. Reservation exact domain/dependency**：activity与dining都覆盖status omitted/null及四个exact tokens `not_required/recommended/required/reserved` PASS。大小写、leading/trailing whitespace、`booked`/unknown、int、float、bool、bytes、bytearray、list、dict、object全部FAIL。`reservation_details` omitted/null PASS；non-null遵守long string。`details non-null + status omitted/null` FAIL；四个status分别`details=None` PASS；至少一个`not_required + non-null details` PASS，证明没有发明反向或status-specific dependency。不得出现booking reference、confirmation、party size、ticket/ticket URL、opening hours、reservation date/time或structured payload。
- **H. Cross-group与common extras**：至少以其他字段全合法的payload覆盖 Activity + `recommended_dishes`、Dining + `duration_minutes`、Dining + `meal_type`、Other + `reservation_status`、Other + `recommended_dishes`、Dining + `time`、Activity + `time`，全部在目标field isolated `extra_forbidden`。Representative common/service fields逐项拒绝：`id`、`trip_id`、`category`、`subtype`、`title`、`notes`、`price_amount`、`currency`、三个Place IDs、`details_schema_version`、`schema_version`、`version`、fingerprint metadata、timestamps、`time_mode`、`order_version`、`position`。所有canonical dumps与forbidden set不相交。
- **I. Date/local-time与no chronology**：九个`date`以及activity/dining `arrival_time`、other `time`必须复用committed 05A primitives，保留exact date与`HH:MM:SS` lexical/semantic tests；`timezone`、`origin_timezone`、`destination_timezone`、`iana_timezone`、`utc_offset`、`fold`等timezone/IANA/offset/DST fields均`extra_forbidden`。合法fixture覆盖late-night time + duration跨午夜可能性并确认model只保留原facts、不生成end date/time。05C不写timezone/DST/ordering tests来假设derived behavior，也不生成`time_mode`或projection。
- **J. Concrete JSON round-trip与schema sanity**：九个models分别执行validate→full `model_dump(mode="json")`→validate，required values、original strings与所有null keys稳定。Schema机械断言exact kind const、required sets、optional nullable、string max 256/2000、strict positive integer surface与`extra="forbid"`意图一致；不冻结整份schema bytes/key order。
- **K. Exact complete union behavior**：production必须存在唯一public `EventDetails`。Test side独立hard-code完整13 mapping：`flight→FlightDetails`、`train→TrainDetails`、`ferry→FerryDetails`、`lodging→LodgingDetails`、`attraction→AttractionDetails`、`check_in_spot→CheckInSpotDetails`、`experience→ExperienceDetails`、`breakfast→BreakfastDetails`、`lunch→LunchDetails`、`dinner→DinnerDetails`、`cafe→CafeDetails`、`other_dining→OtherDiningDetails`、`other→OtherDetails`。使用test-local `TypeAdapter(EventDetails)`逐branch验证合法payload解析为exact class；不得从production alias/registry生成expected mapping。
- **L. Union discriminator/failure/round-trip**：结构性断言`EventDetails`恰好13个无重复concrete branches，discriminator exact `kind`，没有`Any`、dict/raw/permissive/fallback branch。Missing kind、null kind、unknown kind、wrong kind全部FAIL；`other`不fallback。Wrong-branch fixtures至少覆盖`kind=train + gate`、`kind=dinner + duration_minutes`、`kind=other + recommended_dishes`并因branch concrete `extra="forbid"`失败。13 branches各自validate→canonical dump→union validate round-trip回exact class，null keys保留。
- **M. Complete public Pydantic model surface**：05C focused test接管`events` module最终public module-defined Pydantic class surface。Implementation session从committed code提取现有05A public models，并在test side与05B四个、05C九个class names一起independently hard-code expected set；任何额外public module-defined Pydantic model FAIL。Private `_...` bases/helpers允许。不得让05B旧surface assertion继续独占最终global surface。
- **N. Publication detectors、exact details-union predicate 与 false-positive safety**：05C focused tests必须把以下三类职责分开验证；可以共享test-local helper，但不得合并成“typing graph或runtime object只要出现details class即FAIL”的宽泛规则。
  - **N1. Public Pydantic model surface**：继续只负责M中exact module-defined public Pydantic model classes；private `_...` models/bases允许，不负责typing alias或runtime registry判定。
  - **N2. Details-union node**：对一个typing graph node先透明解包`Annotated`与`TypeAliasType`；若解包后的node是PEP 604 union或`typing.Union`，且其union alternatives中至少一个经同样透明解包后直接解析为test-owned Event concrete details model，该node就是details-union node。`NoneType`可以作为Optional alternative存在但不取消details性质，因此`FlightDetails | None`仍是details-union node；`FlightDetails | str`与`FlightDetails | str | None`也同样命中。Unrelated alternative本身不冒充details model，`str | None`与`int | str`不命中。Expected 13个concrete details classes必须test-side独立hard-code，不得从production `EventDetails`、registry或scanner结果生成。
  - **N3. Wrapper recursion**：普通generic如`list`、`dict`、`tuple`、`Sequence`、`Mapping`本身不是details-union node，但scanner必须递归检查全部type arguments，在任意深度寻找N2 node；`Annotated`与`TypeAliasType`是transparent wrappers。因而`list[FlightDetails | TrainDetails]`、`tuple[str, list[FlightDetails | TrainDetails]]`、外层`Annotated[...]`及`TypeAliasType(..., FlightDetails | TrainDetails)`均命中；`list[FlightDetails]`、`dict[str, TrainDetails]`与仅并列models而没有union node的`tuple[FlightDetails, TrainDetails, FerryDetails, LodgingDetails]`均不命中。
  - **N4. Forbidden alias与唯一canonical exemption**：`backend.app.models.events`任一public module-global typing alias/object的graph只要在任意递归深度包含details-union node，默认就是禁止的secondary public details-domain alias。唯一豁免是名为`EventDetails`的实际canonical public global本身，且它还必须由K/L独立证明exact 13 branches、`kind` discriminator、无fallback及无`Any`/dict branch；不能只按名字或“最终能解包到13 branches”豁免。Direct partial union、完整05B-only union、05C-only union、第二个13-branch alias、mixed/Optional details union及generic/deep/Annotated/TypeAliasType wrapped union全部FAIL。另一个public binding即使直接指向canonical `EventDetails`也FAIL；`list[EventDetails]`等secondary wrapper也FAIL，因为exemption只属于canonical `events.EventDetails` global binding。
  - **N5. Alias-detector positive controls**：test-local self-tests至少固定并断言detected：`FlightDetails | TrainDetails`、`typing.Union[FlightDetails, TrainDetails]`、`FlightDetails | None`、`FlightDetails | str`、`FlightDetails | str | None`、`list[FlightDetails | TrainDetails]`、`tuple[str, list[FlightDetails | TrainDetails]]`、`Annotated[list[FlightDetails | TrainDetails], ...]`、`TypeAliasType`包裹该partial union，以及test-local secondary exact13 union。Canonical production `events.EventDetails`本身必须先被识别为details union，再仅通过N4的exact canonical exemption获准；test-local第二13-branch alias与模拟public `list[EventDetails]`必须被判为forbidden，不能用production alias反射结果生成expected rule。
  - **N6. Alias-detector negative controls**：test-local self-tests至少固定并断言not detected：`str | None`、`int | str`、`list[str | None]`、`Annotated[list[str | None], ...]`、`tuple[FlightDetails, TrainDetails, FerryDetails, LodgingDetails]`、`list[FlightDetails]`、`dict[str, TrainDetails]`和一个plain unrelated generic。它们只证明details-union alias scanner不误杀non-union details references或unrelated unions；不表示鼓励这些类型成为public API，若另一个独立surface contract禁止某symbol，应由对应detector判断。
  - **N7. Public adapter/registry detector**：与alias detector分开，只禁止职责实际为Event-details validation/dispatch的public runtime publication object，例如public-shaped `TypeAdapter(EventDetails)`/等价details-domain adapter，以及kind→concrete-details-model dispatch mapping；不泛化成禁止所有public `TypeAdapter`、dict、mapping或constant。Checker必须有test-local positive controls覆盖`TypeAdapter(EventDetails)`和含05B/05C kind→details-model entries的registry，并有unrelated negative controls覆盖`PUBLIC_LABEL = "triptrack"`、`PUBLIC_VERSION = 1`、`PUBLIC_METADATA = {"source": "test"}`、`PUBLIC_OPTIONAL_TEXT_TYPE = str | None`及等价普通public constants/type aliases。Production仍不得发布public EventDetails adapter、validator singleton、details registry或kind→model map；test adapter只能test-local。
  - **N8. Bounded implementation**：只需递归当前`events.py` publication contract会出现的typing aliases与上述test-local fixtures，并识别明确的Event-details adapter/registry semantic content；不要求通用Python type-system analyzer、任意runtime object-graph crawler或source AST security scanner。
- **O. 05B publication-test evolution/non-regression**：05C implementation必须最小更新`test_event_transport_lodging_details.py`的旧exact public model surface与旧“任何含四个05B models即失败”scanner，只豁免exact complete `EventDetails`；不得删除scanner。既有four-model non-union tuple negative control必须保留，scanner不得退化成“typing graph出现任何05B model即FAIL”；更新后的publication tests按N的exact node predicate、canonical exemption与正负controls执行。该文件其余Flight/Train/Ferry/Lodging matrices、required/null、kind、strings/Unicode/length、transport chronology、DST/fold/year boundaries/cross-timezone、lodging chronology、serialization和scope rejection tests不得修改或削弱，完整05B focused suite必须重跑。05C focused test拥有最终global surface和alias contract。
- **P. Scope boundary**：05C test/import surface不得出现Event common+details envelope、Event API/persistence DTO、title derivation、fingerprint、Place/provider query、projection或05D derivation。`details.kind == Event.subtype`留给future composition；05C只验证union branch selection。

#### 05D frozen `derive_time_mode` gate

05D focused test 的唯一文件是 `backend/tests/unit/test_event_time_derivation.py`。它是 implementation gate，不是 later-coverage 摘要。Kinds/classes、status cases、time-presence cases 与 expected `TimeMode` values 必须由 test side 独立 hard-code；不得从 production mapping、private constant/helper、`EventDetails` union reflection 或 `derive_time_mode` 的实际结果生成 expected output。不得 skip、xfail 或 conditional bypass。05A/05B/05C focused suites 不因 05D 修改。

- **A. Exact public callable/signature contract**：`app.models.events.derive_time_mode` 必须存在且 callable，production 定义位于 `backend/app/models/events.py`。Runtime focused test使用`inspect.signature`以及`typing.get_type_hints(..., include_extras=True)`或语义等价reflection：`list(signature.parameters) == ["details"]`；唯一parameter的`kind is inspect.Parameter.POSITIONAL_OR_KEYWORD`且`default is inspect.Parameter.empty`；resolved `details` annotation恰为`EventDetails`，resolved return annotation恰为existing `app.models.core.TimeMode`。因此default、positional-only、keyword-only、额外parameter、`*args`与`**kwargs`全部不合约；不得冻结annotation quote style、whitespace或source AST spelling。Test还必须用同一个合法exact-domain object分别证明`derive_time_mode(valid_details)`与`derive_time_mode(details=valid_details)`均成功。每次调用结果必须是`TimeMode` instance，不是裸string、dict、tuple、dataclass/Pydantic result。
- **B. Exact validated input domain**：test side独立hard-code并通过正常validation path构造runtime class精确为以下13类的object：`FlightDetails`、`TrainDetails`、`FerryDetails`、`LodgingDetails`、`AttractionDetails`、`CheckInSpotDetails`、`ExperienceDetails`、`BreakfastDetails`、`LunchDetails`、`DinnerDetails`、`CafeDetails`、`OtherDiningDetails`、`OtherDetails`。Allowed base set不得从`EventDetails` union、production registry或private helper反射生成。每个exact base object直接传给callable并断言结果是`TimeMode` instance且符合test-owned expected member；不能只比较裸string。对上述13个test-owned bases逐一建立一个test-local subclass并全部断言`TypeError`；可以显式定义13类，也可以对hard-coded base list使用`type(f"Derived{Base.__name__}", (Base,), {})`等语义等价方式，但不得从production反射bases。每个derived class必须使用对应base的正常合法fields成功构造为Pydantic model object后再调用，确保失败目标是exact runtime type boundary而不是model construction；相应13个exact base controls仍必须全部accepted。`model_construct`、事后mutation或monkeypatch非法object不属于normative valid fixtures，05D不重新validate。Callable不接收category、subtype、Common Create/Update/Persisted、TripEvent row、projection、Day、Place或common+details envelope。
- **C. Test-owned all-13 baseline mapping**：独立 hard-code `flight→fixed`、`train→fixed`、`ferry→fixed`、`lodging→fixed`；`attraction`、`check_in_spot`、`experience` 为下述 activity conditional rule；`breakfast`、`lunch`、`dinner`、`cafe`、`other_dining` 为下述 dining conditional rule；`other` 为下述 other conditional rule。Expected values使用 existing type，例如 `TimeMode("fixed")`、`TimeMode("suggested")`、`TimeMode("flexible")`，不得依赖 enum member identifier spelling，也不得从 production dispatch生成 cases。
- **D. Transport durability**：runtime class精确为Flight、Train、Ferry的test-owned合法object各至少一个并均返回`fixed`。Fixtures还必须durable证明same-day与cross-day都为`fixed`，并以合法05B inputs代表性覆盖timezone absent、origin/destination one-sided与both-present；timezone state、departure/arrival clock与日期跨度不改变mode。不要在05D复制完整05B DST suite，也不得期待role、Day、planned time或place output。
- **E. Lodging durability**：runtime class精确为Lodging的same-day valid object与cross-day valid object都返回`fixed`。结果恰为`TimeMode`，不生成`check_in`/`check_out`或其他derived output。
- **F. Activity complete matrix**：Attraction、CheckInSpot、Experience每个subtype都执行同一test-owned `10` cases（`3×10 = 30` normative cases），即time presence `ABSENT/PRESENT`与status `None/not_required/recommended/required/reserved`的完整笛卡尔积。ABSENT统一使用`arrival_time=None`，五种status依次全部得到`flexible`；PRESENT统一使用`arrival_time=00:00:00`，status为`None/not_required/recommended/required`依次全部得到`suggested`，`reserved`得到`fixed`。每个subtype都必须执行全部10 cases；expected modes由test侧hard-code。可以另加`12:34:56` sanity control，但不得替代或缩减完整midnight present矩阵。
- **G. Dining complete matrix**：Breakfast、Lunch、Dinner、Cafe、OtherDining每个subtype都执行与F相同的test-owned `10` cases（`5×10 = 50` normative cases）。`arrival_time=None`搭配`None/not_required/recommended/required/reserved`五种status全部为`flexible`；`arrival_time=00:00:00`搭配前四种status全部为`suggested`，搭配`reserved`为`fixed`。每个subtype都必须执行全部10 cases，不得只依赖shared base或单一Dining branch；optional non-midnight control不能替代完整矩阵。
- **H. Other matrix**：`time=None,duration=None→flexible`；`time=None,duration=positive→flexible`；`time=00:00:00,duration=None→suggested`；`time=00:00:00,duration=positive→suggested`。Other不得产生`fixed`，两条present cases共同锁定midnight不受duration影响。
- **I. Time-presence and precedence**：测试锁observable domain predicate而非source syntax：activity/dining的validated `arrival_time`、other的validated `time`仅在value为`None`时语义上absent，任一valid `LocalTime`（包括`00:00:00`）都present。Midnight fixtures用于锁定present-time truth table，不声称区分源码使用哪种Python boolean表达，也不得增加AST/source check强制出现`is not None`。Activity/dining仍须在业务语义上先区分absence/presence，所以no-time + `reserved`为`flexible`，present时才由status区分`fixed`/`suggested`。
- **J. Duration and cross-midnight irrelevance**：activity representative `arrival_time=23:30:00,duration_minutes=180` 的结果只由 status 决定；other `time=23:30:00,duration_minutes=180→suggested`。至少一个 D-039 允许的更大 positive duration证明 mode不变。测试只断言 mode，不期待 end time、next-day date、overflow、warning 或 projection；无 time + duration仍 `flexible`。
- **K. Reservation text and dishes irrelevance**：Activity/Dining representative保持相同 `arrival_time` 与 `reservation_status`，只切换 `reservation_details` null/non-null，结果必须相同。Dining 另切换 `recommended_dishes` null/non-null并证明结果不变；`reservation_details` presence本身不能把 event变为 fixed。
- **L. Pure function and input unchanged**：all-13 baseline table或等价覆盖在调用前保存`model_dump(mode="json")`，调用后逐项断言dump unchanged；函数不mutate model、nested values或global state。相同正常validated exact-domain object重复调用得到相同`TimeMode`。测试不访问DB、network、provider、Day、Place或正式数据。
- **M. Closed-domain runtime rejection**：test-owned rejection set至少包括`None`、`{}`、`"flight"`、`object()`、B中由13个hard-coded concrete bases逐一产生并正常合法构造的全部13个derived objects、test-local `ForeignDetails(BaseModel)`合法实例`ForeignDetails(kind="flight")`，以及一个字段完整、若交给`FlightDetails`本可成功validation的non-empty raw flight dict；全部直接传给`derive_time_mode`并只断言`TypeError`。Valid-looking raw dict必须在test侧硬编码且不得先经`TypeAdapter`、`FlightDetails`或其他model转换；foreign fixture由test定义，production不得为其增加helper。该集合必须击穿per-family/per-class `isinstance` dispatch、generic `BaseModel` acceptance、`hasattr(kind)`/kind duck-dispatch、mapping-only coercion与TypeAdapter parsing，而无需穷举任意Python object；可选再加合法Common Event object，但不是第二个mandatory typed fixture。Exception message、repr与class-list顺序non-normative。
- **N. Valid-domain totality/error surface**：对每个由正常validation path产生且runtime class精确属于test-owned closed 13-class set的object，callable始终返回`TimeMode`，不得预期或允许`ValidationError`、`ValueError`、`AssertionError`、`NotImplementedError`、`TypeError`或custom domain exception。05D没有“invalid valid-event combination”或unsupported valid subtype branch；人为构造的malformed exact-class object不属于本guarantee。
- **O. No composition mismatch ownership**：05D 不接收 subtype/category，因此 focused test 不得构造 subtype/details、category/details 或 projection mismatch case，不得期待 mismatch exception，也不得为不存在的第二输入创造组合校验。`details.kind == Event.subtype` 继续由 future composition/service 拥有。
- **P. No 06/projection behavior**：05D tests不创建或断言 projection role、projection Day、`planned_start`、`planned_end`、`place_id`、projection UUID、`event_id`/`event_role`、position、`order_version`、identity reuse或reconciliation。Callable只返回 `TimeMode` 已直接证明 output无这些字段；06 projection engine单独测试 role/day/time/place mapping。
- **Q. Timezone/DST exclusion**：05D focused tests只用 D 中合法 transport timezone variants证明 timezone不影响 `fixed`；不要求或允许05D新建 `ZoneInfo`/DST resolver，也不重复validate ambiguous/nonexistent local times。05B focused suite继续唯一拥有 transport chronology/DST semantics，review/code-scope gate必须确认05D未增加第二套 resolver。
- **R. No client-writable field and existing-suite ownership**：保留现有05A Common Create/Update/Persisted及05B/05C details拒绝 `time_mode` 的 regressions；05D callable不得要求修改这些 model或 tests。`TimeMode` 只复用 `core.py` existing type，05D不修改`core.py`。05D completion定向重跑完整05A/05B/05C focused suites，但不得为新 callable改变其 expected surfaces或冻结语义。
- **S. Test/publication independence and milestone gate**：runtime focused tests只持久锁`derive_time_mode`存在/callable、A的exact signature和call behavior、exact-13/results/matrices与closed-input rejection；production可使用必要private `_...` helper/constant，但tests不能import private dispatch或从其反射expected values。05D formal review另以`git diff`/production diff执行milestone-scoped static gate：本次`events.py` diff新增的module-defined public top-level API definition恰好只有`derive_time_mode`，且没有新public result class/model、registry/mapping、deriver/dispatch object、helper或第二derivation callable。该review不把05D前已有public symbols或为annotation/return导入canonical `app.models.core.TimeMode`的binding误判为新result type，也不建立永久AST/runtime exact-module-surface snapshot，避免未来milestone按新合同新增合法API时被05D tests误杀；但05D不得定义第二个`TimeMode`。Static gate只审查新增public surface与scope，不扫描`is not None`字符串，也不冻结if/elif、match、helper name或branch order。
- **T. Implementation/closeout lifecycle scope**：从05D implementation开始，targeted tests、formal adversarial review、finding fixes、narrow re-review直到full `./scripts/verify.sh` PASS的整个implementation/review phase，working diff中本milestone新增范围恰好只有`backend/app/models/events.py`与`backend/tests/unit/test_event_time_derivation.py`，`docs/STATUS.md`必须保持未修改。只有final review P0/P1/P2 = 0且full verify PASS后，才进入mandatory STATUS-only closeout并只新增`docs/STATUS.md`变更；最终commit expected scope恰好为上述两个implementation/test files加`docs/STATUS.md`。Closeout不得携带`PRODUCT_SPEC.md`、`PLAN_M2_5.md`、`PLAN_ITERATION_1.md`、`DECISIONS.md`、`TEST_PLAN.md`或其他scope；若合同需repair，先STOP并另开docs checkpoint。

### Projection engine

#### 06 frozen `derive_projection_plan` gate

06 focused suite的唯一文件是`backend/tests/unit/test_event_projection_plan.py`。它是implementation gate，不是later coverage摘要。Expected classes、dates、UUIDs、roles、times、places、modes与tuple order必须由test side独立hard-code；不得从production mapping、registry、private helper或callable result生成expected values。不得skip、xfail或conditional bypass。

- **A. Exact public module/callable/signature**：`app.event_projections.ProjectionDescriptor`与`app.event_projections.derive_projection_plan`必须存在，production定义恰在`backend/app/event_projections.py`。使用`inspect.signature`及`typing.get_type_hints(derive_projection_plan, include_extras=True)`（或严格语义等价且保留`Annotated` metadata的机制）锁定parameter names/order为`details, day_ids_by_date, primary_place_id, origin_place_id, destination_place_id`；前两项`POSITIONAL_OR_KEYWORD`且无default，后三项`KEYWORD_ONLY`且无default；resolved semantic hints精确为`details: EventDetails`、`day_ids_by_date: Mapping[date, UUID]`、三个Place参数各为`UUID | None`，return为`tuple[ProjectionDescriptor, ...]`。证明前两项positional与keyword都可用，三个Place slots即使为`None`也必须显式keyword传入；省略、加default、positional-only、`*args/**kwargs`或额外context均失败contract。Runtime test不冻结annotation quote/repr、source whitespace或AST spelling。
- **B. Exact immutable descriptor/output**：使用`dataclasses.fields`与`typing.get_type_hints(ProjectionDescriptor, include_extras=True)`（或严格语义等价且保留`Annotated` metadata的机制）断言`ProjectionDescriptor`恰好按顺序包含`role/day_id/planned_start/planned_end/place_id/time_mode`，resolved semantic hints分别为exact five-token`Literal`、`UUID`、canonical `LocalTime | None`、canonical `LocalTime | None`、`UUID | None`、existing`app.models.core.TimeMode`；`LocalTime`的`Annotated` metadata不得被bare `datetime.time`替代或在比较前剥离。六个field的default/default_factory都为`dataclasses.MISSING`。机械断言它是dataclass且实例没有`__dict__`，class `__slots__`按field order精确对应上述六个slots，从而使普通non-slotted frozen dataclass不能通过；同时字段赋值触发frozen error且new attribute assignment失败。不冻结generated repr/hash、`Field` repr或CPython private attributes。它是trusted internal typed value object而不是runtime schema：用一个arity/name正确的compact direct-constructor case放入代表性错误Literal/UUID/LocalTime/TimeMode values并断言dataclass自身不因semantic field types拒绝；role五token与其他hints只作为06 engine output invariant和static contract，manual invalid construction不保证`TypeError`。Formal production-diff review另确认没有`__post_init__`、Pydantic或任何字段类型runtime validator，而derive outputs逐项仍满足exact hints/roles。不得含id/event_id/trip_id/position/order_version/title/category/subtype/details/duration/warning/error/metadata。每次成功返回tuple而非list/wrapper/DTO/ItineraryItem；repeat call的equal result是fresh tuple和fresh descriptors。
- **C. Test-owned complete 13-class baseline matrix**：hard-code并真实调用Flight、Train、Ferry、Lodging、Attraction、CheckInSpot、Experience、Breakfast、Lunch、Dinner、Cafe、OtherDining、Other。每个expected row独立声明`count`、ordered roles、day UUIDs、planned starts、all planned ends、place UUIDs、TimeMode与order；不得由production branch表或`EventDetails`reflection产生expected。Baseline同时证明exact13 accepted、role vocabulary没有activity/dining/other/start/end token、single categories只有一个元素。
- **D. Three transport same-day/cross-day matrices**：Flight、Train、Ferry每个至少各执行same-day与cross-day两个真实cases。Same-day只因endpoint local dates相等生成一个`single`，Day=departure mapping、start=departure local time、end=None、place=origin；arrival clock无论早晚都不进入planned fields。Cross-day只因arrival local date更晚生成ordered`departure, arrival`，各自使用endpoint Day/time，places精确为origin/destination，ends均None。六个cases都逐descriptor hard-code并断言existing`TimeMode.FIXED`，pair内mode相同。用timezone跨offset但local dates固定的合法fixtures锁定criterion不做UTC或timezone-normalized date comparison；tuple不能转set比较。
- **E. Lodging matrix/defensive chronology**：至少覆盖valid same-day与cross-day，二者都输出ordered`check_in, check_out`，各自Day/time、同一primary Place、all end=None和fixed mode精确断言。同日也不能合并。使用明确注释为defensive-only的malformed exact Lodging construction覆盖date earlier、same-day equal与same-day earlier并断言`ValueError`；不得借此修改D-038正常validation或建立timezone/DST/duration规则。Message不冻结。
- **F. Activity/dining/other real branches**：Attraction、CheckInSpot、Experience、Breakfast、Lunch、Dinner、Cafe、OtherDining、Other全部九个branches真实调用。每个branch至少锁time present与time absent的代表性路径：activity/dining从`arrival_time`，other从`time`；present原样成为planned_start，absent为None；planned_end恒None，place精确为primary或None。每个fixture都test-side hard-code其D-040 expected mode，整体至少覆盖fixed/suggested/flexible；不在06重复05D完整80-case truth matrix。
- **G. Global planned-end/duration/cross-midnight**：所有13 baseline及same/cross/pair cases逐项断言`planned_end is None`。Activity与Other分别比较`duration_minutes=None`、positive与cross-midnight-like large positive，保持date/time/status/places不变时descriptor tuple必须完全相同；present-time组至少包含`23:30:00 + 180`和一个更大合法值。另以一个`reservation_status=None, reservation_details=None`的representative Activity分别执行`arrival_time=None + duration None/positive/large positive`，并以Other分别执行`time=None + duration None/positive/large positive`；每组三个outputs都逐值hard-code为同一个`single`、同Day UUID、`planned_start=None`、`planned_end=None`、同primary Place与05D `TimeMode.FLEXIBLE`，不得产生default start、next-day Day、overflow、warning、error、rollover、truncate或extra projection。Large value只需是D-039合法且明显cross-midnight-like的test-owned正整数，不把具体magic number升级为产品语义；descriptor field surface不含duration。Dining没有duration field，不伪造该case。
- **H. Exact Place mapping/no fallback**：硬编码UUID并分别锁same-day transport→origin、cross departure→origin、cross arrival→destination、lodging/activity/dining/other→primary。完整13-class matrix各自另有对应relation=`None`的真实调用并断言每个descriptor`place_id=None`；至少以same-day transport的origin None + destination non-null、cross transport的origin/destination单边None、以及primary None + other slots non-null证明每个descriptor只读指定slot且不fallback/swap/guess；改变不适用slot不改变该descriptor。06不接受Place object/collection/provider metadata，也不查询dangling UUID；non-null existence由07B另测。
- **I. Exact Day mapping/missing gates**：使用test-owned hard-coded`date→UUID`mapping。覆盖single missing Day、cross transport departure missing、cross transport arrival missing、lodging check-in missing、lodging check-out missing，全部`ValueError`且call没有返回partial tuple。还覆盖mapping完整时descriptor只复制对应UUID、不创建或修改Day，以及额外非anchor Trip dates被忽略且不改变output/order。Message不冻结。
- **J. 05D integration/single truth source**：用代表性validated details验证fixed/suggested/flexible值逐descriptor传播，multi-role Event所有descriptors mode相同且type是existing`TimeMode`。Expected mode由test side独立写，不从production mapping生成。Formal production-diff review必须确认06实际调用`app.models.events.derive_time_mode(details)`、没有duplicated mode truth table或caller-provided mode；不冻结内部调用次数，也不建立source-call-count test。
- **K. Closed exact-13 input gate**：13 exact bases均accepted；对test-owned 13个concrete bases逐一建立并正常合法构造一个subclass object，13/13直接调用都必须`TypeError`。另以foreign`BaseModel(kind="flight")`与字段完整valid-looking raw flight dict直接调用并断言`TypeError`。Allowed bases与derived fixtures不得从production union/registry反射生成。Invalid object必须在访问branch fields前变成`TypeError`，不得出现`AttributeError/KeyError`、kind duck-dispatch、`TypeAdapter`parse或mapping coercion。Common Event、subtype/category、TripEvent row不属于callable参数。
- **L. Purity/input mutation durability**：对C的all-13 populated details逐项保存调用前`model_dump(mode="json")`并比较调用后unchanged；对普通dict以及一个read-only/custom Mapping fixture保存before/after equality；UUID inputs不变。相同inputs重复调用equal，outputs immutable且fresh。Suite不得访问DB、filesystem、network、provider、timezone source、production/QA data或global mutable registry。
- **M. Normative error/result surface**：unsupported/noncanonical details只断言`TypeError`；missing Day与mandated lodging chronology只断言`ValueError`；messages non-normative。Successful output只有complete tuple，failure不返回error object/Either/result/partial plan。Focused suite不构造subtype/details mismatch、dangling Place DB、Trip existence、DB/position/version conflict或preview warning作为06 behavior。
- **N. Formal static/scope gate**：06 production diff新定义的public API恰好只有descriptor与callable；annotation/implementation所需的canonical imported bindings不误判为06新定义的domain API，且不得重新定义其canonical types。Diff不含SQLite/repository、ItineraryItem construction、UUID generation、event_id、position、order_version、tail append/compaction、reconciliation/role-ID reuse、legacy scan/backfill、provider、HTTP/FastAPI、composition/title、structured warning/error wrapper、canonical details复制、D-038 timezone resolver、D-040 mode table、descriptor `__post_init__`或Pydantic/Literal/UUID/LocalTime/TimeMode runtime validator。Private helper允许，但不能扩大observable contract；不得修改0001—0004或创建0005。
- **O. Implementation/closeout lifecycle**：implementation、targeted tests、formal adversarial review、finding fixes、narrow re-review直到full`./scripts/verify.sh`PASS，working diff恰好只有`backend/app/event_projections.py`与`backend/tests/unit/test_event_projection_plan.py`，STATUS保持未修改。只有formal review P0/P1/P2=0且full verify PASS后才进入mandatory STATUS-only closeout；final successful06 commit恰好再加`docs/STATUS.md`，其他docs不得出现。Contract若需变化先STOP并另开docs checkpoint。

#### 07B composition/title/preview warning and 07C persistence gate

- 07B在调用06前按固定顺序验证Common Event/category/subtype与exact details composition、强制`details.kind == Event.subtype`、从DB读取并验证Trip/required Days、构造完整`day_ids_by_date`、验证每个non-null Place UUID存在且用于正确relation，然后使用既有server-side rule唯一派生canonical title并finalize fully composed create result，再调用06。07B tests对每个subtype hard-codecanonical title expected并断言handoff value已finalized。Current Place是无`trip_id`的全局可复用资源，测试不得发明额外Place-belongs-to-Trip predicate；未来active Trip-scope policy若新增则仍由07B gate接管。Missing Trip/Day/dangling Place与composition mismatch在service/API层结构化拒绝且零写入；nullable Place合法并让06返回`place_id=None`。
- 07C只消费07B fully composed result并把already-derived title逐值持久化；07C integration test把07B产生的test-owned title交给persistence后断言数据库值exact unchanged，且formal diff review确认07C/repository没有independent title derivation、normalization、guess或mutation logic。Future update composition/service复用canonical title rule，future persistence/reconciliation仍不是derivation owner；此gate不提前冻结update callable/module。06 focused suite不构造、读取或测试title。
- “时间顺序未验证”warning只由07B preview response拥有。仅缺origin timezone、仅缺destination timezone、两端都缺，以及两端timezone完整的no-warning state，分别与当地clock递增、相等或倒序组成既有trigger matrix；该完整missing-side×clock-order matrix必须在same-day和D-038正常validated cross-day两个date-span维度各自执行，改变date span不得改变对应warning expected。每一对same-day/cross-day fixtures只改变date-span维度，其余warning-relevant facts保持相同；cross-day fixture不能使用非法date/time制造warning。Invalid IANA、DST gap/overlap、arrival date earlier或absolute arrival不晚由正常EventDetails validation拒绝，不能借06再实现resolver。Expected warnings必须test-owned，不得从production warning helper、rule registry或06 output生成。
- 07B预览重复请求得到相同title/descriptors/warnings，数据库前后逐表一致。06 focused suite不期待warning field或wrapper；M5 reconciliation warning/conflict另属M5。

### Event transaction

- Event 与全部 projections 原子 create/update/delete。
- Canonical Event GET/DTO/version 与 mixed Day timeline 分别测试；M2.5-07D 不承担 mixed timeline，enhanced Day timeline endpoint 和 discriminator tests 只在 M2.5-12A gate 完成。
- Legacy PATCH/DELETE 的数据库边界 `event_managed` guard 必须先于任何 Event create 写入能力交付；未满足此 gate 时 Event create tests 不得启用。
- M2.5-07C 的 create transaction service 覆盖稳定 Event UUID、fingerprint v1 的相同创建重放和不同 payload conflict，但应用路由表中不得出现 Event POST；07D 只有在这些测试已通过后才同时公开 canonical GET 与 replay-protected POST。V1 只接受无 Place 或 existing_place_id，不接受 provider/manual/placement tagged branch。
- Fingerprint canonicalization 覆盖 deterministic key order、decimal/date/time/timezone canonical forms、absent optional field 与 explicit null 的冻结规则；排除服务器时间戳、mutable Event version、projection ID、derived time mode、server-generated Day version、provider raw payload和响应 metadata。Normalization-equivalent payloads 产生同一 fingerprint/version。
- Create-contract/fingerprint 版本链分别测试：v1 为 initial existing/no-Place create；v2 为 AMap ProviderPlaceSelection且 digest 只含 stable provider/ref；v3 为 ManualPlaceDraft stable UUID与规范化用户内容；v4 为 M3 new-create 的 day_versions/projection_targets。每次新增版本都保留全部历史合法 canonical byte fixtures、decoder、stored fingerprint/version 和 replay结果，既有 Event永不升级或重算。
- Existing UUID 请求的 Phase 0 只做 minimal Event UUID envelope parse/lookup，不执行当前完整 DTO validation、provider HTTP 或 SQLite write transaction；读取 stored fingerprint version 后再按历史 decoder canonicalize。Fingerprint match 直接返回当前 Event，mismatch 直接返回 `idempotency_mismatch`；两者都断言零 provider HTTP、零 DB write。New UUID 才走当前完整 DTO，并在需要时先于写事务执行 provider resolution。覆盖 v1/v2/v3 Event 在 M3 后延迟原始 POST 均成功、修改后的历史 payload mismatch，以及 new UUID 缺 v4 day_versions/targets 拒绝；不得先以 v4 required fields 拒绝 old UUID。
- Event create→立即 replay 成功；create→edit→延迟原始 POST 仍返回当前 canonical Event并标记 replay/reconciled，且零 provider HTTP；create→edit→延迟不同原始 POST 返回 `idempotency_mismatch`，且零 provider HTTP、零 DB write。Edit 前后 stored fingerprint/version逐字段不变，不得用当前 Event state重建原始请求或只按 UUID接受。
- 07D 覆盖 POST response lost 后按 Event UUID GET 确认、相同 POST 安全重试和不同 payload conflict；不得存在 route 已公开但重放/GET 尚未交付的 commit。
- 第二个 projection 写入失败时 Event、首个 projection、position 和 Day version 全部回滚。
- `ManualPlaceDraft` 覆盖 `place_type` 到既有 `Place.type` 合同的映射、新 UUID 创建、同 UUID/同规范化 payload 复用、同 UUID/不同 payload `idempotency_mismatch`、provider-backed UUID `place_identity_conflict`、同名不同 UUID 不合并，以及 existing_place_id/ProviderPlaceSelection/ManualPlaceDraft 三个 tagged branch 互斥。
- Event create/update 失败时新 Manual Place 回滚；相同 Event UUID/body 重放不复制 Place。Preview 验证 draft 但不写 Place；无 Key 时 Event + Manual Place create/update 完整通过。
- Fingerprint v3 包含 ManualPlaceDraft stable ID 与规范化业务内容：相同 Event UUID/不同 ManualPlaceDraft content 冲突，规范化等价 draft replay；11D 接入后不得改变 v1/v2 bytes 或 stored fingerprints，也不得修改 0003。
- Role 不变保留原 projection ID；`single → departure + arrival` 复用 single ID 作为 departure 并只新建 arrival；`departure + arrival → single` 复用 departure ID 并删除 arrival；lodging 普通日期编辑保留 check-in/check-out 各自 ID。
- Role-set transition 不得采用删光后随机重建；未来存在非默认 projection-level 用户状态时，删除相关 projection 默认 conflict，只有显式确认才可重置，且不得静默丢失。
- Reconciliation position 覆盖 stable relative ordering after deterministic compaction，而非原 numeric position：先按权威序列移除 leaving projections，再保持所有 survivors 的相对顺序压缩为 `0..n-1`；`single↔departure` retained-ID remap在 Day 不变时遵守同一相对保序，Day 改变时尾部追加；new ID/role 尾部追加；多个 roles 进入同 Day时形成 deterministic semantic tail block。
- 必测压缩 fixtures：`check_in@0, check_out@1` 且 check-in离开后，check-out ID保留并变为position 0；`unrelated@0, retained@1, leaving@2`保留 survivors相对顺序并连续化；leaving item在retained之前时允许retained numeric position减小；多个unrelated survivors的相对顺序不变；所有最终positions严格连续。
- Lodging position 覆盖：两 roles 一起进入同 Day时按 `check_in→check_out` 连续尾部 block；一个 role保留、另一个进入且简单尾部插入会反转时，保留两 IDs、取出 retained role并把两者一起移为尾部 block；两者原已在同 Day且 membership未变时经稳定压缩保留合法、不必相邻的相对顺序。每个实际变化 Day只增版一次，未变化 Day不增版；Event或任一 expected Day version conflict时全部表零写入。
- Category change、同 category 内任意 subtype change 均返回冻结的 immutable error 且 Event、fingerprint、projections、positions 和 Day versions 零变化；同 subtype 普通编辑继续成功。08A role reconciliation 只覆盖同一 transport subtype 的 single↔pair、lodging 固定 pair 和 activity/dining/other 固定 single。
- Delete 不删除 Place，也不留下 orphan projection。
- 受影响 Day 的 positions 始终连续且确定。
- 同一 mutation 对每个受影响 Day 的 `order_version` 至多递增一次；纯内容更新不冒充排序版本。
- 旧 Event version 和 SQLite busy 返回结构化、可重试语义正确的错误。
- Legacy item mutation 路由对 Event-backed projection 返回 `event_managed` 且零写入；legacy item 成功路径不变。
- Event projection 的 legacy PATCH/DELETE conflict 不改变 position 或 `order_version`，且 guard 不依赖前端。

### AMap Place provider

- 未配置 Key 时返回 `provider_unconfigured`，应用启动、legacy CRUD 和 manual Event 可用。
- Timeout、认证错误、quota/rate limit、5xx、invalid JSON 和 malformed candidate 都映射为脱敏结构化错误。
- 日志、响应、OpenAPI 示例、前端 bundle 和旅行 JSON 不包含 Key。
- 快速关键词变化时旧响应不能覆盖新结果；取消请求不显示虚假失败。
- 用户明确选择 candidate 后才解析详情，不自动采用第一项。
- Provider/ref 命中时复用 Place；同名不同 ref 保持独立。
- AMap 失败、无结果或无 Key 时可切换 manual，并保留尚未保存的 Event draft。
- 持久化 `ProviderPlaceSelection` 的可信客户端字段只有 `provider=amap` 与 `source_ref`。伪造 client coordinates 被拒绝或忽略且不持久化，伪造 address/review/provider metadata不能取得权威性；changed provider拒绝。Existing v2 UUID 的 changed source_ref 必须先由历史 v2 fingerprint 判定 mismatch，且零 HTTP、零 DB write；只有 new UUID create、preview 或独立 Event update 中的新 ref 才进入服务器解析。
- Backend 必须在 SQLite write transaction 之外使用 server-held Key重新解析 ref，并验证 returned ref、必需字段和合法坐标。Ref mismatch、timeout、auth/quota、missing/malformed/invalid-coordinate response均返回结构化 provider error且 Event/Place/projection/position/Day version零写入；instrumentation必须证明 HTTP期间没有 SQLite write lock。
- 只有成功 server-side verified POI 可规范化为 amap/ref/gcj02/review=false；随后才在 Event transaction中创建/复用 provider-backed Place。Event失败不得留下无意 orphan，同 ref重放只复用一个 Place。覆盖 existing v2 UUID + same ref 直接 replay 且零 HTTP、AMap offline 时仍成功；existing v2 UUID + different ref 立即 409 且零 HTTP/DB write；new v2 UUID + AMap offline 返回 provider error且零写入；Event update更换ref会在write transaction外执行server-side resolution；服务器后来返回的name/address/coordinates变化不改变原始v2 fingerprint。
- 真实 AMap 测试必须 opt-in，在 12A—12E manual-first core 完成后由独立 12F 在目标 VM 使用批准 Key 和代表性中文/重名 POI，记录 sanitized 实际结果；不得成为普通 CI 或 12A—12E 的网络依赖。
- 12F skipped、deferred 或 unavailable 均不算通过。若合法 Key/目标 VM 最终不可获得，默认把 12F 标记 `BLOCKED / NOT PASSED`、保持 M2.5 未完成并阻止 M3。任何缩减完成声明必须先经过用户明确批准的独立 requirements change session，按实际影响修改正式 requirements source、Iteration/M2.5 plans、ADR、测试、路线图和状态；PRODUCT_SPEC 与 PLAN_ITERATION_1 必须实质重定义 acceptance/completion scope，通过定向 review并由用户提交后才可按新合同验收。只更新 STATUS/ROADMAP 的测试必须失败。

### Frontend

- Category/subtype 步骤覆盖全部冻结枚举。
- Create draft 在首次保存前改变 subtype 会提示可能丢失的不兼容字段，确认与取消路径都经过测试；编辑 persisted Event 时 category/subtype 只读或跳过类型步骤，不提供最终会被 API 拒绝的转换入口。
- Flight、train、ferry、lodging、全部 activity/dining 和 other 均能仅用手工表单完成。
- 每个适用地点槽位支持 existing Place、ProviderPlaceSelection 或 ManualPlaceDraft 三选一；AMap选择保存 payload只提交provider/ref而不提交权威坐标/地址/review，无 Key时携带Manual Place的全部category仍能完成preview/create/update/delete。
- Projection review 精确显示受影响日期、角色、地点和尾部追加语义。
- 新 UI 不出现 `time_mode`、`fixed`、`suggested`、`flexible` 或“时间模式”。
- 保存失败保留全部 draft；重试复用 UUID；不确定 mutation 通过权威读取收敛。
- Today 同时正确渲染 legacy item 与 Event projection，编辑/删除进入各自正确 API。
- Today 启用 enhanced timeline 后，legacy create/update/delete 成功及 uncertain delete GET reconciliation 完成时，必须重新 GET 当前 Day 的 enhanced authoritative timeline 并替换页面状态。
- Legacy create 后 Event metadata 保留；legacy update/delete 后 Event edit routing 正确；uncertain delete reconciliation 后 enhanced state 正确；旧 mutation response 缺 discriminator 时仍由冻结 legacy DTO 正常解码，但不得覆盖或降级 mixed timeline。
- Event 整体删除有明确确认；不能只删除一个 role。
- Provider-aware navigation 只对 review=false、合法 gcj02 Place 可用；unknown、wgs84、缺失/越界坐标和 review=true 均有明确禁用原因。
- 360px、390px、430px 无横向滚动；软键盘不遮挡关键输入和保存操作。
- 核心操作适合触摸且不依赖 hover。

### M2.5 review 和发布 gate

- 每个 `PLAN_M2_5.md` 最小单元先运行定向测试，再执行 review 修复和完整 `./scripts/verify.sh`。
- 每个最小单元的验证结果、review finding、修复和人工步骤按本文件记录格式写入 STATUS。
- M2.5 完成前必须重新运行全部 M0—M2 回归，不得通过删除测试或降低断言通过。
- M2.5-12E 的强制 core gate 包含 Mac Chrome、真实 iPhone/Android、360/390/430、无 Key `provider_unconfigured`、完整 manual Event/Place、mixed timeline、后端重启和移动端键盘结果，不依赖真实 AMap 或目标 VM live test。
- M2.5-12F 单独验证 configured AMap 和目标 VM；当前 requirements source 下只有 12F 通过才能宣称 M2.5 完成并满足 M3 prerequisite。若 12F 外部条件不可用，12A—12E 结果仍有效但整体 gate 保持 open；只有已 review、已由用户提交的正式 requirements-source revision 才能改变该结论，Codex 不得自动缩减范围。

### M3 multi-role insertion contract

- M2.5 仍只 tail append；这些测试只属于 M3，不得提前实现。
- New Event UUID 使用 create-contract/fingerprint v4，缺 `day_versions` 或 `projection_targets` 均拒绝；targets 是 normalized create payload的一部分，相同 targets replay、不同 targets mismatch。
- Existing UUID 必须在当前 v4 DTO validation前 minimal parse/lookup，并按 stored v1/v2/v3/v4 decoder重放。分别覆盖 M2.5 v1/v2/v3原始请求在M3后延迟重放成功、修改后的历史 payload mismatch、stored fingerprint/version不变和历史 canonical byte fixtures不变。
- Cross-day transport 的 departure/arrival 在两个 Day 可使用不同目标位置；cross-day lodging 同样覆盖两个 Day。
- Same-day lodging 的 check_in/check_out 都有 target，且 check_in 必须排在 check_out 前。
- `projection_targets` 必须恰好覆盖服务端重新计算的全部 roles；缺失、额外、重复或错误 Day 均返回结构化 conflict 且零写入。
- `day_versions` 对每个受影响 Day 只提交一次；任一 Day version conflict 时 Event、全部 projections、positions 和所有 Day versions 完全不变。
- Full-sequence reorder 中同一 Day、同一 lodging Event 的 check-in index 必须小于 check-out index；中间允许 unrelated item。合法顺序接受，反转返回 `semantic_order_conflict` 且 positions/order_version零变化；不得自动交换，member set与版本验证仍执行既有 conflict priority。

### M4 Event schedule mutation concurrency contract

- M4 后 full-replacement generic Event update 只接受不会改变 projection Day mapping/role set 的字段。Direct full-replacement update 把 activity date从 Day1改为Day2必须返回 `event_schedule_mutation_required`，即使 Event version当前也逐表零写入；同类 bypass覆盖 lodging/transport role-set变化。
- Event schedule mutation携带 `expected_event_version`、old/new union每个 affected Day恰好一份 `expected_day_versions`、updated schedule字段和服务端要求的 `projection_targets`；source==target时该 Day只提交一份。服务端计算 old/new plans并在单事务验证 Event version、current membership、exact Day set、同 Trip、roles、positions与日期语义。
- M4 只继承 M2.5 stable identity/role/state mapping，不继承 M2.5 tail placement。验证后的 `projection_targets` 是 resulting positions 的唯一事实源：activity移入非空target Day的中部必须落在准确请求position；retained projection ID保持但position按target变化；same-day transport simple move同样支持准确中部target；lodging和其他multi-role schedule edit的每个resulting role都有明确target。若 UI 选择尾部，也必须提交显式tail target，M2.5 tail rule不得覆盖它。
- 分别覆盖 Event version stale、source Day stale、target Day stale、另一 tab只重排任一 affected Day、stale numeric target position、source==target、缺失/额外 Day version或target和事务故障；任一失败返回结构化409且 Event、fingerprint、projections、positions和全部Day versions逐字段不变。
- Simple move eligibility只含 activity、dining、other和same-day transport。前三类把canonical date设为target Day并保持其他字段；same-day flight/train/ferry把departure_date与arrival_date同时设为target Day，local times/timezones/places保持且role仍single。只改一个transport date拒绝；same-day→cross-day必须走完整schedule edit；cross-day transport、lodging和任何multi-role projection不得使用single move。
- 成功时 canonical Event schedule/version、stable projection identity及affected Day positions原子更新；每个实际变化Day只递增一次order_version，immutable create fingerprint/version不变。Multi-role projection的单独move仍返回`event_managed`。

### M9 alternatives boundary

- Legacy item 可以与 AlternativeItem 双向转换，独立 alternative draft 可以 CRUD。
- Event-backed single 和 multi-role projection 都返回 `event_alternative_unsupported`；Event、全部 projections、positions、Day versions 和 alternatives 逐字段不变。
- Alternative persistence 和 JSON backup 不包含 Event details 副本，禁止通过复制 `details_json` 绕过 guard。

### M10 AMap coordinate geometry boundary

- Logical map-node derivation先区分 legacy 与 Event-backed occurrence：legacy只用 projection Place；Event transport只用canonical origin/destination semantic endpoints，activity/dining/other只用primary Place，lodging用primary Place加当天role。Compatibility projection relation不得重复产生同一Event endpoint。
- Same-day transport origin和destination各恰好一次，禁止`origin→origin→destination`；activity projection+primary Place不重复；marker numbering稳定。Occurrence identity包含Day、itinerary/Event与semantic role，不按全局Place ID去重，因此两个独立Event形成的`A→B→A`保留两个A stops；legacy行为不变。
- 合法 `gcj02` 可以进入 AMap marker、polyline、route-ordering geometry 和 camera bounds；unknown、wgs84、缺失 coordinate_system、非有限/越界/不成对坐标全部排除，且不得静默转换或只因 review=false 绕过体系检查。
- Unsupported Place 的文本 itinerary、Event/Place 查看编辑继续可用，并显示坐标不能用于当前地图的状态；不生成 marker 或折线端点。
- Same-day transport origin/destination 分别过滤；destination unsupported 时只渲染 supported origin、route geometry 标为 incomplete，不构造假完整线路。Cross-day transport endpoint 使用同一规则。
- Unsupported coordinate filtering必须发生在canonical logical-node derivation之后，既不能让compatibility duplicate复活，也不能因过滤一个endpoint而全局折叠另一个真实重复stop。
- 地图过滤和脚本失败都不得影响文本 CRUD；自动测试使用 mock，不调用真实 AMap。

### Backup format evolution gate

- JSON restore 第一次只对空目标成功；第二次对同一非空目标返回结构化 conflict，且数据库完全不变。
- M11 seed 的重复执行幂等性单独测试，不与 restore 重试语义混用。
- M7 必须增加推荐上下车点和结构化攻略/参考链接，因此必须在同一 milestone 升版 backup format、同步 export/import、逐字段 round-trip，并覆盖旧 backup compatibility 或结构化版本拒绝；不得再以“只操作已有字段”为由跳过 evolution gate。
- M8/M9 及以后任何新增持久字段或实体都执行相同 evolution gate；禁止出现 export 成功但 restore 丢字段。
- Iteration 1 与 M2.5 的删除为二次确认后的直接删除；Event 删除全部 projections，legacy item 保持原语义，测试不得假设 recycle bin 或 soft-delete recovery 存在。
