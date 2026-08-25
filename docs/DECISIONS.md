# TripTrack 架构与产品决策

本文件使用轻量 ADR 格式，只记录已经确定且会影响后续工作的决策。

## D-001：单用户、Tailscale 私网部署，不做账号系统

- 状态：已接受
- 背景：应用服务于一名主要管理者和家庭旅行，部署于 Google Cloud VM。
- 决策：应用仅经 Tailscale 私网访问，不设计账号、登录或复杂权限系统。
- 原因：降低现场使用和运维复杂度，符合私人单用户边界。
- 影响：不得开放公网应用端口；无法提供多用户隔离或公开访问。
- 未来重新考虑条件：明确出现多个互不信任用户或公网访问需求。

## D-002：React + TypeScript + Vite、FastAPI、SQLite

- 状态：已接受
- 背景：项目需要手机 Web UI、简单 API 与可靠的单机持久化。
- 决策：前端使用 React + TypeScript + Vite，后端使用 FastAPI，数据库使用 SQLite。
- 原因：技术栈轻量、成熟，适合单用户 VM。
- 影响：前端用 npm，Python 依赖用 uv；输入需验证，SQLite 需正确处理外键和并发。
- 未来重新考虑条件：出现 SQLite 无法承载的实证瓶颈或部署形态根本变化。

## D-003：不使用 Docker

- 状态：已接受
- 背景：部署目标是单台可控的 Google Cloud VM。
- 决策：直接在 VM 上管理运行环境和服务，不引入 Docker。
- 原因：减少镜像、卷和容器编排复杂度。
- 影响：部署文档需明确 uv、npm 构建、系统服务和文件权限。ROADMAP 中 Iteration 1.5 的 Docker self-hosting 仅是 contingent candidate，不构成实施授权；正式规划前必须单独 review 本决策的重新考虑条件并显式修改或替代 `AGENTS.md` 和本决策，在此之前不得开始 Docker 实现，也不得改变 Iteration 1 的无 Docker 合同。
- 未来重新考虑条件：部署目标扩展到多环境且容器能显著降低已确认的运维成本。

## D-004：Place 与 ItineraryItem 分离

- 状态：已接受
- 背景：同一地点可能跨天或跨行程复用，而每次安排有独立时间、顺序和状态。
- 决策：`Place` 保存可复用地点资料，`ItineraryItem` 保存某天的一次具体安排并可引用 `Place`。
- 原因：避免重复地点数据，同时保留行程实例独立状态。
- 影响：删除行程实例不删除地点；移动项目不重复创建地点；删除被引用地点需保护。
- 未来重新考虑条件：领域事实证明地点从不复用，或当前分离造成无法接受且无法简化的复杂度。

## D-005：地图显示计划路线，不记录真实 GPS 轨迹

- 状态：已接受
- 背景：用户需要理解计划顺序，而非记录实际移动。
- 决策：地图只展示计划地点和计划路线，不采集、保存或回放真实 GPS 轨迹。
- 原因：满足核心需求并避免隐私、耗电和后台定位复杂度。
- 影响：路线视图不得被描述为实际轨迹。
- 未来重新考虑条件：产品定位经正式修订并完成隐私、权限和耗电评估。

## D-006：第一版使用简单折线，真实道路路线放入 Iteration 2

- 状态：已接受
- 背景：Iteration 1 首先需要地图与行程顺序一致。
- 决策：Iteration 1 用简单折线；驾车和步行真实道路路线、缓存及局部重算属于 Iteration 2。
- 原因：先形成稳定闭环，降低第三方路线接口依赖。
- 影响：第一版不得将折线伪装成真实道路路线。
- 未来重新考虑条件：Iteration 1 闭环完成且路线接口、配额和失败降级方案已验证。

## D-007：备选地点使用每日本地备选池，Iteration 1 排除 Event-backed 转换

- 状态：已接受
- 背景：现场需要少量人工选择的替代项目。
- 决策：每个 `Day` 使用简单备选池，不实现自动条件引擎。Iteration 1 的 M9 只允许 legacy itinerary item 与 AlternativeItem 双向转换，以及独立 alternative draft CRUD；所有 `event_id` 非空的 single 或 multi-role projection 都返回 `event_alternative_unsupported`，不得进入 alternatives。
- 原因：人工选择透明、可控，足以满足首个场景。
- 影响：备选默认不进入主路线，可显式加入或由 legacy 主行程移回。M9 不复制 Event `details_json`、不删除 canonical Event，也不建立第二份 canonical data；UI 对 Event-backed projection 禁用并解释该操作。结构化 Event alternatives 没有当前版本承诺。
- 未来重新考虑条件：积累明确、重复且可验收的自动选择规则；或者独立设计并冻结 Event reference/lifecycle、备份和转换事务合同。

## D-008：Iteration 1 每日备注只支持文字、清单和链接

- 状态：已接受
- 背景：首轮需要轻量、可靠的每日信息记录。
- 决策：Iteration 1 支持文字、清单和链接；图片、说明、排序、压缩和缩略图属于 Iteration 2。
- 原因：先避免上传、存储与移动网络优化复杂度。
- 影响：Iteration 1 不实现图片备注。
- 未来重新考虑条件：Iteration 1 完成且图片存储、尺寸、压缩和备份策略确定。

## D-009：生产环境尽量由 FastAPI 同源提供前端构建

- 状态：已接受
- 背景：单 VM 私网部署应降低 CORS 和服务配置复杂度。
- 决策：生产环境尽量由 FastAPI 同源提供 Vite 构建产物和 API。
- 原因：简化域名、HTTPS 和跨域配置。
- 影响：需支持前端路由回退，且 `/api` 与静态资源边界清晰。
- 未来重新考虑条件：经验证的性能或部署需求要求独立静态服务。

## D-010：SQLite 单 worker，数据位于 data/ 逻辑目录

- 状态：已接受
- 背景：SQLite 并发写入有限，持久数据需集中管理。
- 决策：默认单个 Uvicorn worker；数据库位于 `data/`，上传位于 `data/uploads/`，备份位于 `data/backups/`。
- 原因：减少写冲突，明确持久数据与备份边界。
- 影响：需启用外键，适合时启用 WAL 与 `busy_timeout`；测试必须使用隔离临时目录。
- 未来重新考虑条件：出现多 worker 的明确需求，或数据库迁移到支持并发服务的系统。

## D-011：外部实时导航交给高德地图 App

- 状态：已接受
- 背景：应用需要快速开始导航，但不应自研导航能力。
- 决策：使用经过核实的地点名称和经纬度调起高德地图 App 或导航链接。服务端 Place 响应在前端解码时必须拒绝非有限、越界、缺一或错误类型的坐标；导航 URI 生成层还要独立验证地点名非空、`needs_location_review=false`、经度位于 `[-180, 180]`、纬度位于 `[-90, 90]`，以及 `coordinate_system` 为目标 provider 明确支持的体系。AMap 当前只接受 `gcj02`，不能只依赖 TypeScript 类型或上游校验。
- 原因：复用成熟的实时导航能力。
- 影响：无核实坐标、`unknown`、未经批准转换的 `wgs84` 或其他不支持体系都需提示并限制导航；不得静默标为高德坐标或编造第三方接口细节。导航 URI 使用固定 HTTPS scheme 和安全参数编码，坏坐标不得被截断、修正或生成部分 URI。
- 未来重新考虑条件：高德不再满足目标设备或旅行区域需求。

## D-012：服务监听 localhost，通过 Tailscale Serve 提供 HTTPS

- 状态：已接受
- 背景：应用只允许 Tailscale 私网访问。
- 决策：生产应用服务只监听 localhost，由 Tailscale Serve 提供 HTTPS。
- 原因：避免公网暴露并简化私网 TLS。
- 影响：不得启用 Tailscale Funnel 或开放公网应用端口。
- 未来重新考虑条件：网络安全模型经正式批准发生变化。

## D-013：使用 sqlite3、请求内短连接和编号式前向 SQL migration

- 状态：已接受
- 背景：M1 需要可靠持久化、可重复 schema 初始化和可替换的测试数据库，同时保持单用户、单 worker 部署简单。
- 决策：后端使用 Python 标准库 `sqlite3` 和直接读取函数；每次读取操作打开一个统一配置的短连接并在结束时关闭。业务读取和 schema status 使用 SQLite URI `mode=rw`，只打开已有文件；仅 migration runner 使用 `mode=rwc` 创建数据库。由多个相关 SELECT 组装的响应在同一连接内使用显式 read transaction，保证来自同一 snapshot。生产 schema 由 `backend/migrations/` 中严格连续编号的前向 SQL migration 管理，应用 lifespan 启动时应用待执行版本并记录到 `schema_migrations`。任何已提交 migration 都是 immutable；后续 schema 变化必须使用新的连续版本，禁止 provisional 文件或跨 commit 改写同一版本。
- 原因：当前四实体和只读 API 不需要 ORM、session 框架或通用数据访问分层；显式 SQL 更容易核验外键、约束、事务和测试路径。
- 影响：所有连接统一启用外键、文件数据库 WAL 和有限 `busy_timeout`；读取期间数据库文件丢失会返回结构化错误，不会隐式创建替代文件。migration set 必须包含命名固定的初始版本，migration 失败回滚当前版本，不提供自动 down migration；每个新版本都需验证 fresh sequence、从上一真实版本升级、failure rollback、version/name 以及历史文件未被重新解释。四张核心表的日期、日内时间和 UTC 时间戳使用数据库可验证的 canonical 文本格式；测试使用临时文件数据库，测试环境解析到 `data/travel.db` 时立即拒绝。
- 未来重新考虑条件：模型和查询复杂度出现经过测试证明的维护问题，且 ORM 或专用迁移工具能明确降低风险而不扩大运行与部署复杂度。

## D-014：M2 写接口返回权威单日快照，顺序冲突保护分阶段投入

- 状态：已接受
- 背景：M2 只支持当天末尾创建、普通字段编辑和确认删除；M1 的九个读取路径与响应合同已经冻结，而完整序列重排和跨日期并发保护分别属于 M3、M4。
- 决策：M2 写接口使用 `/api/days/{day_id}/itinerary-items` 嵌套路径，不改变 M1 GET 路径。创建使用客户端稳定 UUID；相同 UUID 和相同内容重放返回已有结果，不同内容返回 `409`。创建和删除在 `BEGIN IMMEDIATE` 事务中规范化当天位置并递增 `order_version`；普通字段编辑不改变版本。所有写响应返回受影响项目以及服务器权威单日快照。DELETE 的网络失败、连接中断、无法解码的成功响应或 404 不能单独证明删除成功或失败；前端必须重新读取发起操作时对应 Day 的权威 snapshot，只有 item 已不存在时才收敛为成功。M2 不接收 `expected_order_version`，M3 的完整顺序提交和 M4 的集中冲突保护再引入对应版本校验。
- 原因：在不提前实现 M3/M4 的前提下，避免重复创建和部分顺序写入，并让前端只以服务器确认的数据展示成功。
- 影响：M2 的两个不同尾部创建由 SQLite 写事务串行化；普通编辑仍采用单用户场景下的后提交覆盖。删除重放在没有 tombstone 时继续返回 404，前端通过既有 `GET /api/days/{day_id}/itinerary` 核对，不改变 DELETE 合同。核对响应绑定发起操作的 day 和选择代际，日期切换后不得覆盖新日或自动切回旧日。M2.5 的 mixed timeline 使用独立 enhanced DTO 后，legacy create/update/delete 成功或 uncertain delete reconciliation 完成时，Today 必须重新 GET 当前 Day 的 enhanced authoritative timeline；不得用旧 mutation response 的 legacy-only snapshot 覆盖 mixed state。后续 M3/M4 必须沿用权威读取和明确的 expected-version 合同，不能静默覆盖旧顺序。
- 未来重新考虑条件：M3/M4 的冲突测试证明当前响应结构不足，或产品正式引入可恢复删除、操作日志或多用户编辑。

## D-015：TripEvent 是 canonical entity，ItineraryItem 是 daily projection

- 状态：已接受
- 背景：住宿和跨日交通需要在多个 Day 展示，但复制完整业务详情会导致入住/退房或起点/终点漂移。
- 决策：结构化旅行事项由一个 `TripEvent` 保存 canonical 业务数据；一个或多个 `ItineraryItem` 只作为按日时间线 projection，负责 Day、position、展示字段和 projection-level 状态。
- 原因：为多日事项建立唯一事实源，同时复用现有按日时间线、排序和状态模型。
- 影响：Event 创建、编辑和删除必须原子协调全部 projections；地图按 role-aware logical occurrence 使用 canonical Event 的 primary/origin/destination Place relations，Event-backed compatibility `projection.place_id` 不另算同一 semantic endpoint，legacy item 才只使用 projection Place。地图不得按全局 Place ID 去重真实重复停靠；备份也按 Event/Projection 分工，均不得把 projection 或 `details_json` 变成第二份业务事实源。
- 已拒绝方案：仅增加 `linked_group_id`；在多条 item 中复制完整 `details_json`；把所有 subtype 字段堆到 `itinerary_items`。
- 未来重新考虑条件：实践证明 canonical Event 无法表达必要的独立 projection 语义，且有经过测试的替代模型。

## D-016：M2 legacy item 保持 legacy，不做推断性迁移

- 状态：已接受
- 背景：M2 item 只有通用类型和文本，信息不足以可靠推断 category、subtype 或多日业务关系。
- 决策：既有 item 保持 `event_id=NULL`，不自动转换为 `TripEvent`，继续通过冻结的 legacy API 创建、读取、编辑和删除。
- 原因：避免猜测业务语义、改变既有数据或破坏 M0—M2 合同。
- 影响：M2.5 及后续时间线必须同时支持 legacy item 和 Event projection；完整 JSON 也需保留两种形态。
- 已拒绝方案：按 `item_type` 自动批量转换；首次编辑时静默升级；用标题关键词推断 subtype。
- 未来重新考虑条件：用户明确批准独立、有预览和回滚保护的 legacy conversion 工具。

## D-017：Event-backed projection 只通过 Event API 管理

- 状态：已接受
- 背景：单独编辑或删除 arrival、departure、check-in 或 check-out 会破坏 canonical Event 与其他 projection 的一致性。
- 决策：Event-backed projection 不允许通过 legacy item mutation 单独编辑或删除；此类请求返回结构化 `event_managed` 冲突。guard 位于数据库 mutation 边界，并必须在任何 Event create API 可以写入 projection 之前交付；业务修改统一进入 Event API。
- 原因：把一致性边界放在服务端，不能依赖前端隐藏按钮。
- 影响：Today 必须根据资源类型进入 legacy editor 或 Event editor；guard 前置是 Event create 的硬依赖，不能只靠前端隐藏；M3 排序仍可只修改 projection position。
- 已拒绝方案：单 projection 修改后异步同步其他行；把 item mutation 静默转发为 Event mutation；只做前端限制。
- 未来重新考虑条件：出现有明确产品语义、允许单 projection 独立编辑的字段，并完成数据职责 review。

## D-018：M2.5 manual-first，交通自动识别延后

- 状态：已接受
- 背景：当前没有已批准、合法且稳定的 Flight、Train 或 Ferry 数据 provider。
- 决策：M2.5 所有 category/subtype 必须只靠手工填写即可完整 CRUD；不建设 transport adapter、lookup API、自动识别入口或 fake provider infrastructure。
- 原因：先交付可靠闭环，避免把抓取或未授权、不稳定接口变成核心依赖。
- 影响：每个未来 transport provider 必须在数据源批准后独立实现、review、提交，再在新的 session 增加前端入口。
- 已拒绝方案：抓取 12306 或票务网站；先建通用 fake transport provider 平台；把 Flight provider 作为 M2.5 gate。
- 未来重新考虑条件：某类 transport 获得合法、稳定、覆盖满足需求并经用户批准的数据源。

## D-019：time_mode 对用户隐藏并由后端推导

- 状态：已接受；其中 `reservation_status=confirmed` 的旧 token wording 已由 D-039 narrow-supersede 为 `reservation_status=reserved`，time-mode ownership 与其余推导边界继续有效。
- 背景：`fixed/suggested/flexible` 是内部显示和兼容概念，用户无法稳定理解或正确选择。
- 决策：保留数据库和旧 API 的兼容 `time_mode`；新 Event API 不接收用户值，新 UI 不展示字段或枚举。按 D-039 的 current token domain，后端推导为：transport 与 lodging 固定为 `fixed`；activity/dining 只有 `reservation_status=reserved` 且有明确时间时为 `fixed`；activity/dining/other 有时间但不满足前述硬预约条件时为 `suggested`；无时间为 `flexible`。
- 原因：减少表单认知负担，并保证同类事项得到一致语义。
- 影响：推导真值表必须有后端单元测试；legacy item 合同保持不变。
- 已拒绝方案：继续显示下拉框；由前端推导并信任提交；删除旧列并破坏兼容。
- 未来重新考虑条件：产品引入了比当前三值更清晰、可验收的用户时间承诺概念。

## D-020：M2.5 Place provider 为 AMap 与 manual，Google 延后

- 状态：已接受
- 背景：默认手填地点容易产生模糊或不可导航位置，但未来旅行区域可能需要非高德 provider。
- 决策：M2.5 实现 AMap 搜索/详情和 manual fallback；Place 保存通用 provider/reference、抓取时间、坐标系和复核状态；Google 只保留扩展边界，不发送请求。Provider-backed Place 按 provider/ref 复用；新建 manual Place 使用稳定 Place UUID，固定为 `source_provider=manual`、`source_ref=NULL`、`needs_location_review=true`。0001 已复核 legacy Place 的坐标兼容状态按 D-029 保留，不能套用新建 draft 默认值覆盖。
- 原因：满足当前中国旅行精确地点需求，同时避免把高德 POI ID 当成通用标识。
- 影响：不按名称自动合并；保留 `amap_poi_id` 兼容；未知坐标系不得静默转换。Manual Place 通过 Event mutation 的嵌套 draft 原子创建或复用，不先留下无意 orphan；详细幂等身份见 D-030。
- 已拒绝方案：仅手工地点；名称去重；把 Google ID 写进 `amap_poi_id`；M2.5 同时接入 Google。
- 未来重新考虑条件：Google provider 在 Iteration 1.5 或以后获得明确产品范围、凭据和坐标转换策略。

## D-021：Iteration 1 的 AMap secret 仅使用环境变量

- 状态：已接受
- 背景：当前工程规则要求所有秘密使用环境变量，且 M2.5 不需要网页 credential 管理。
- 决策：AMap Web Service Key 在 Iteration 1 仅由后端环境变量读取；缺 Key 时 provider 为 unconfigured，manual 和核心 CRUD 继续可用。
- 原因：保持当前单 VM 部署和秘密边界简单，不提前建设产品化管理设施。
- 影响：raw Key 不得进入前端、日志、错误、OpenAPI 示例、旅行 JSON 或仓库；应用启动和 manual-first 核心实现不得依赖外部连接测试。Configured AMap live acceptance 可以在核心集成后独立执行；没有合法 Key/目标 VM 时不得把 skipped 记作通过，也不得宣称 AMap provider 已完整验收。只要当前 requirements source 仍要求该验收，12F 未通过就必须保持 M2.5 未完成；任何缩减都受 D-036 的正式需求变更 gate 约束。
- 已拒绝方案：`0600` secret file、SQLite secret store、加密 credential store、前端持有 Key。
- 未来重新考虑条件：Iteration 1.5 按 D-022 完成独立 governance/security review，并取得修改现行 no-account 与 secrets environment-only 规则的明确批准。

## D-022：Provider/admin Dashboard 延后到 Iteration 1.5

- 状态：已接受
- 背景：Dashboard 会引入独立认证、CSRF、credential 生命周期和产品化运维边界，超出私人 Iteration 1 闭环。
- 决策：M2.5 和余下 Iteration 1 不实现 admin Dashboard、admin auth、网页 Key CRUD、secret file 或 key rotation。Provider/admin settings、管理员认证、网页 credential 管理和可能的非环境变量 secret storage 只作为 Iteration 1.5 contingent candidates，不构成实施授权。
- 原因：避免为单个环境变量 Key 提前引入账号和秘密管理系统。
- 影响：`PLAN_ITERATION_1_5.md` 只有 Iteration 1 完成、review 和冻结后才创建。在把上述候选写入正式可执行计划前，必须独立进行 governance/security review：明确管理员运维身份是否构成 D-001 所称 account system；显式修改、替代或限定 `AGENTS.md` 的 no-account 与 secrets environment-only 规则；重新评估 secret threat model、backup、Docker/self-hosting 场景；同步更新本文件。治理变更获批前不得实现 admin auth、credential CRUD，也不得把 secret 从环境变量移入 file/database。D-001 与 Iteration 1 env-only 合同当前继续有效。
- 已拒绝方案：因 Tailscale 私网而提供无认证 Dashboard；在 M2.5 建最小 admin；把 raw Key 存旅行 SQLite。
- 未来重新考虑条件：Iteration 1.5 requirements baseline 完成上述独立 governance/security review，并取得修改现行工程规则的明确批准。

## D-023：同日 transport 只生成一个 single projection

- 状态：已接受
- 背景：同日交通在按日时间线上生成 departure 和 arrival 两行会增加重复视觉内容和操作歧义。
- 决策：出发和到达本地日期相同时生成一个 `single` projection：`planned_start` 为出发端当地时间，`planned_end=NULL`，`place_id` 精确使用 `origin_place_id`且该relation为空时保持`NULL`，title 显示完整 origin → destination；到达日期/时间、destination 和两端 timezone 由 canonical Event metadata 提供给 enhanced timeline。跨日 transport 固定按`departure → arrival`生成，两条 projection 各自只表达所在端日期与当地`planned_start`，place分别精确使用`origin_place_id`与`destination_place_id`且空relation保持`NULL`；两条`planned_end`都固定为`NULL`。
- 原因：保留完整交通语义，同时让同一 Day 时间线保持简洁。
- 影响：`departure_date`/`arrival_date` 是各端当地日期；arrival date 早于 departure date 或 timezone 非法时拒绝。两端 IANA timezone 都存在时验证 arrival instant 严格晚于 departure instant，否则拒绝；任一端 timezone 缺失时不按当地钟面推断实际先后，无论钟面正序或倒序，preview 都必须给出“时间顺序未验证” warning，且不得伪造 duration。旧 legacy DTO 必须能安全解码 single projection，新 UI 通过 Event metadata 展示完整起止信息。
- 已拒绝方案：所有 transport 永远两条；只保留 departure；把同日交通拆成两个独立 Event。
- 未来重新考虑条件：真实手机 QA 证明 single projection 无法清楚展示或导航起终点，并经产品决策修订。

## D-024：跨日 transport 与 lodging 使用固定角色投影

- 状态：已接受
- 背景：跨日交通和住宿必须在对应日期可见，同时仍属于同一个业务事项。
- 决策：跨日 transport 生成 `departure` 与 `arrival`；lodging 无论同日或跨日始终生成 `check_in` 与 `check_out`；activity、dining、other 生成 `single`。Reconciliation 的 identity 固定为：role 不变保留原 ID；`single → departure + arrival` 时原 single ID 改作 departure 并新建 arrival；`departure + arrival → single` 时保留 departure ID 改作 single 并删除 arrival；lodging 普通日期编辑保留 check-in/check-out 各自 ID。禁止删光后随机重建。
- 原因：角色明确、可确定生成，并避免跨日事项在某一天缺失。
- 影响：Event 日期变化必须原子 reconciliation，并按 D-033 保持确定位置；任一日期超出 Trip 或缺 Day 时整体拒绝，不自动扩展 Trip。M5 引入 projection-level 用户状态后，若 reconciliation 将删除带非默认状态的数据，默认返回结构化 warning/conflict；只有显式用户确认后才可重置，不得静默删除，确认 UX 必须在 M5 前冻结。
- 已拒绝方案：只在开始日显示；每个角色独立 canonical item；自动扩大 Trip 日期。
- 未来重新考虑条件：产品正式加入新的多日 category 或不同角色集合。

## D-025：M2.5 projection 只追加到 Day 尾部

- 状态：已接受
- 背景：M2 只支持尾部创建，而完整 position 插入和排序属于尚未开始的 M3。
- 决策：M2.5 新 projection 只追加到对应 Day 尾部；同一 mutation 对每个受影响 Day 的 `order_version` 至多递增一次。
- 原因：避免通过 Event 创建提前实现 M3，并保持冻结 M2 顺序语义。
- 影响：projection review 必须明确显示受影响日期和尾部追加。M3 再统一排序 legacy item 与 Event projection，并为new UUID的single、lodging和跨日transport Event create以fingerprint v4接受完整per-Day expected order versions与per-role target positions；服务端必须重新计算并精确校验角色/日期集合，任一冲突零写入。Existing UUID必须先按D-031的stored历史版本重放，不能被v4 required fields阻断；同日lodging full reorder也必须保持check-in早于check-out。
- 已拒绝方案：M2.5 表单选择任意位置；按 planned time 自动插入；创建后静默重排整天。
- 未来重新考虑条件：M3 完成并提供正式 reorder contract。

## D-026：M2.5 每个最小微里程碑使用独立 Codex session

- 状态：已接受
- 背景：M2.5 同时涉及兼容清理、migration、领域模型、事务、wizard 和真实 provider，单次大提交难以 review 和回退。
- 决策：`PLAN_M2_5.md` 的每个最小单元，包括带字母子里程碑，独立执行实现、定向测试、review 修复和完整 verify；由用户提交后，新 session 才能开始下一单元。
- 原因：缩小变更面，使 review finding 在同一上下文修复，并保留明确提交边界。
- 影响：Codex 不执行 Git 写操作；不得把多个字母子里程碑合并到一次 session。
- 已拒绝方案：一次完成整个 M2.5；review 后留待下一 session 修复；跨微里程碑共享未提交工作区。
- 未来重新考虑条件：M2.5 完成后，是否提升为全仓库规则由独立决策处理。

## D-027：Iteration 1 JSON restore 只接受空目标

- 状态：已接受
- 背景：把 backup restore 当作对非空正式数据的覆盖、合并或可重复写入会造成重复、冲突或数据丢失。
- 决策：Iteration 1 的 JSON restore 只允许写入空目标数据库，或由后续正式计划明确界定的空 Trip store。第一次成功后，同一目标已非空，第二次 restore 必须返回结构化 conflict 且数据库完全不变；相同输入不得被视为幂等成功。
- 原因：保持恢复语义简单、可验证，并把正式数据保护放在便利性之前。
- 影响：M6 必须测试首次空目标成功和第二次 conflict 的逐表不变性。M11 seed 的幂等导入是独立合同，不能用于放宽 restore。
- 已拒绝方案：覆盖非空库；合并导入；相同 backup 对非空目标重复执行并返回成功。
- 未来重新考虑条件：独立设计出可预览、可回滚、可处理引用与业务冲突的 merge/restore 产品合同。

## D-028：Iteration 1 使用确认后的直接删除，恢复能力延后

- 状态：已接受
- 背景：M2 已采用二次确认后的直接删除，而在 M2.5 同时引入 soft delete 会扩大 schema、API、备份和 UI 范围。
- 决策：Iteration 1 与 M2.5 继续使用二次确认后的直接删除；legacy item 保持当前语义，Event 删除在一个事务中删除全部 projections，但不删除引用的 Place。Soft delete、recycle bin 和恢复 UI 属于 Iteration 2。
- 原因：维持冻结合同和清晰事务边界，同时避免半套恢复机制。
- 影响：所有 Event 删除都必须原子且无孤儿；Iteration 1 不得以“以后恢复”为由弱化删除确认。若要提前 soft delete，必须先正式修改 ROADMAP 和本决策。
- 已拒绝方案：M2.5 顺便增加 deleted_at；只软删除 Event 但保留可见性不明的 projections；在无恢复 UI 时混用软删和硬删。
- 未来重新考虑条件：Iteration 2 正式规划回收站、保留期限、backup 交互和恢复权限。

## D-029：Legacy provider identity 与坐标信任独立回填

- 状态：已接受
- 背景：0001 允许重复非空 `amap_poi_id`，也允许无 POI ID 的 Place 以合法坐标和 `needs_location_review=false` 通过冻结 M2 导航；当前 M2 navigation 已把所有这类坐标作为 Gaode coordinates 使用。把 provider identity 与 coordinate trust 绑定，会在升级时错误禁用已经复核的 P0 导航。
- 决策：Provider identity 仍按 POI ID 独立回填：非重复且非空的 `amap_poi_id` 成为 authoritative AMap identity；重复组按 `created_at`、再按 `id` 选择唯一 authoritative row；其余 duplicate 及无 POI ID row 不删除、不合并、不改引用，使用 manual identity、`source_ref=NULL`，并保留旧 POI ID 作为非 authoritative compatibility information。Coordinate trust 独立依据冻结 legacy 状态回填：migration 前坐标成对合法且 review=false 的 row 一律保持 review=false 并标为 `gcj02`，包括无 POI 和被降级 duplicate；migration 前 review=true，或坐标缺失、不成对、非有限、越界的 row 标为 `unknown`、review=true。允许 legacy `manual/null ref/gcj02/review=false`。
- 原因：`manual` 只表示没有 authoritative provider identity，不表示坐标从未核实。把 legacy reviewed coordinates 标为 `gcj02` 不是根据 POI ID 推断，而是保留 M2 已明确接受并用于高德导航的历史行为；同时未复核或非法坐标不会因 POI ID 获得信任。
- 影响：provider/ref 唯一约束只覆盖 `source_provider=amap` 且 ref 非空的 authoritative row；迁移必须测试重复组、稳定 tie-break、被引用行、重复启动、reviewed legacy 导航保留与 unreviewed 导航禁用。被降级行的旧 `amap_poi_id` 不再决定 provider identity。新建 `ManualPlaceDraft` 仍固定 review=true，不得借用本兼容规则。
- 已拒绝方案：按名称合并；删除重复行；重写 ItineraryItem 引用；让多行共享 authoritative AMap ref；只凭 POI identity 信任坐标；把所有 manual identity 坐标都降级为 unknown；把所有旧坐标无条件标记为 GCJ-02。
- 未来重新考虑条件：M7 提供有预览和引用保护的人工 Place merge/review 产品能力。

## D-030：Manual Place 作为 Event mutation 的嵌套原子输入

- 状态：已接受
- 背景：先单独创建 Place、再创建 Event 会在后续 Event 失败时留下用户无意产生的 orphan，也无法让 no-key fallback 与 Event 重放共享一个事务边界。
- 决策：M2.5 使用嵌套 `ManualPlaceDraft`；客户端稳定 Place UUID 是幂等身份。不存在则在 Event transaction 中创建；相同 manual UUID/规范化 payload 复用；不同 payload 返回 `idempotency_mismatch`；UUID 已属于 provider-backed Place 时返回 `place_identity_conflict`。同一地点槽位的 existing Place ID、ProviderPlaceSelection 与 ManualPlaceDraft 三个 tagged branch 互斥。
- 原因：让 Place、Event、projections、positions 和 Day versions 原子提交，并使响应丢失后的重放不会复制 Place。
- 影响：Event 失败回滚新 Place；manual 固定 `source_ref=NULL`、`needs_location_review=true`，不按名称合并。M2.5 不提供独立 public manual Place POST；独立地点库创建/编辑属于 M7。AMap selection 按 D-034 先在事务外完成服务器权威解析，再在同一 Event transaction 中收敛为 provider/ref create-or-reuse；不得先留下孤立 Place。
- 已拒绝方案：前端串行调用两个独立 mutation；以名称作为 manual 幂等键；允许客户端把手工坐标直接标记为已核实；默认把手工坐标当成 GCJ-02。
- 未来重新考虑条件：M7 正式设计独立 Place library mutation，并仍能证明重放、引用和 orphan 语义安全。

## D-031：Event create 使用不可变、带版本的原始请求 fingerprint

- 状态：已接受
- 背景：稳定 UUID 需要让响应丢失后的 create 重试安全收敛；但 Event 之后可以编辑，当前 canonical state 不再等于原始 POST，不能据此判断延迟重放是否相同。
- 决策：`trip_events` 保存不可变的 `create_fingerprint` 和正整数 `create_fingerprint_version`。Fingerprint 对服务端验证和规范化后的原始 create request 计算 SHA-256 或 schema review 批准的等价稳定 digest；排除服务器时间戳、mutable Event version、派生 projection/time mode、server-generated Day version、provider raw payload和响应 metadata。Create-contract 版本链冻结为：v1 支持无 Place/existing Place；v2 新增 AMap ProviderPlaceSelection且只把 stable provider/ref纳入 digest；v3 新增 ManualPlaceDraft stable ID与规范化用户内容；v4 由M3为new UUID加入day_versions/projection_targets。Version表示请求规范化合同，不是migration version；每个Event永远保留创建时的digest/version，普通edit、M4 schedule mutation和M5 status都不得修改。
- 原因：原始请求的不可变证据使 create→edit→延迟原 POST 仍能安全返回当前 Event，同时让同 UUID 的不同原始请求稳定冲突。
- 影响：0003 首次提交必须提供最终通用存储位置，并 review尚无create API的中间nullable/NOT NULL策略；后续版本不得修改0003。Create handler 的 Phase 0 只解析 Event UUID，不执行最新版完整 DTO validation、provider HTTP 或 SQLite write transaction。Existing UUID 先读取 stored version，再以对应历史 decoder/canonicalizer 比较 fingerprint：相同则返回当前 canonical Event，不同则返回 `idempotency_mismatch`；两条路径均为零 provider HTTP、零 DB write，即使 v2 incoming `source_ref` 不同也不得先查询 AMap。只有 new UUID 才使用当前 contract 完整校验，并在需要时完成 provider resolution 后开启写事务。Provider Place update 是独立 mutation，仍须在写事务外解析 provider。每个新版本只能新增此前非法的输入 branch 或字段合同，历史合法 canonical bytes、stored digest 与 decoder 永久保留。
- 已拒绝方案：从当前 Event details 重建原始 POST；Event edit或版本升级时重算 fingerprint；只按 UUID 无条件接受；用最新版DTO先拒绝old UUID；让服务器抓取的AMap详情进入v2 digest；在07C后改写已提交0003。
- 未来重新考虑条件：需要v5或更高create contract，并能先冻结历史decoder、canonical byte fixtures及现有UUID dispatch兼容方案。

## D-032：Persisted Event 的 category/subtype 不可变

- 状态：已接受；“Update DTO 可携带相同 category/subtype”的可选 transport 已由 D-037 supersede，persisted type immutability 与 zero-write rejection 继续有效。
- 背景：不同 Event 类型拥有不同 details schema、business semantics 和 projection role set；即使当前都生成 single，未来 projection-level 状态也可能不同。通用类型转换会迫使 reconciliation 猜测 identity 或静默丢失数据。
- 决策：Event 创建成功后 category/subtype 在 M2.5 和 Iteration 1 中不可变。Create wizard 可在提交前切换类型；Edit wizard 固定 persisted 类型并只编辑对应 subtype 字段。需要改变类型时，用户创建新的正确 Event，再明确确认删除旧 Event；update 不自动 delete+create。
- 原因：保持 schema、canonical identity、projection reconciliation 和未来状态安全边界可验证。
- 影响：08A 只处理同一 subtype 内因日期变化产生的 role reconciliation：同一 transport subtype 的 single↔pair、lodging 固定 pair、activity/dining/other 固定 single。Update DTO 不接受类型字段，或要求与 persisted value 完全一致；变化返回 08A 冻结的结构化 immutable error 且零写入。
- 已拒绝方案：跨 category 转换；flight→train、attraction→experience 等 subtype 转换；因 role 相同而允许转换；把类型转换隐式实现为 delete+create。
- 未来重新考虑条件：独立产品需求定义了有预览、显式身份/状态映射、事务与备份保护的 Event conversion workflow。

## D-033：Projection reconciliation 使用相对保序压缩与确定性尾部追加

- 状态：已接受
- 背景：Event schedule 编辑可能保留 projection role、把 role 移到另一 Day、产生新 role，或让 lodging 两个 roles 汇合到同一 Day。只冻结 ID mapping 而不冻结 position 会复用错误的 numeric position、扰乱无关项目或反转 check-in/check-out。
- 决策：Projection identity 与 Day 都不变时保留 ID 及其相对于该 Day 其他 surviving items 的顺序，而非原 numeric position。每个受影响 Day 先取得 mutation 前权威序列，移除 leaving projections，再按 surviving items 原相对顺序稳定压缩为 `0..n-1`；因此前方项目离开时 retained projection 的数值 position 可以确定性减小。Retained ID 改 Day 与 new ID/role 均追加目标 Day 尾部；同一 mutation 有多个 projections 进入同一 Day 时形成 semantic-order 连续 tail block。Lodging 固定 `check_in→check_out`；若一个 role 原地保留、另一个进入且简单尾部插入会反转，则保留两个 ID、从 survivors 中取出原 role，并把两者一起按该顺序移为尾部 block。若两者原已在同 Day 且 membership 不变，则在稳定压缩后保留其原有合法相对顺序，不要求相邻。最终 positions 严格连续，其他 survivors 的相对顺序不变。
- 原因：在M2.5 tail-only范围内提供唯一、可重放、不会借机插入中部的结果，同时保护lodging语义顺序。
- 影响：只有实际成员或顺序变化的 Day 递增 `order_version`，每 Day 每 mutation 至多一次；expected Event 或任一 Day version 冲突逐表零写入。“position preservation”统一表示 deterministic compaction 后的 stable relative ordering，不表示保留原数值。M3 full-sequence reorder同样不得反转同日lodging role order。M4 只继承本决策的稳定 identity/role/state 映射，不继承 M2.5 的 tail placement；M4 最终位置只由验证后的 `projection_targets` 决定。
- 已拒绝方案：复用旧Day numeric position；所有retained role都尾部重排；删光重建；以planned time自动排序；静默纠正非法M3 reorder。
- 未来重新考虑条件：M2.5 需要改变 tail-only 默认 placement，或未来 schedule contract 需要替代已经在 M4 冻结的 target-driven placement。

## D-034：AMap provider-backed Place 必须由服务器按 ref 重建权威详情

- 状态：已接受
- 背景：Frontend从AMap search/details API看到的名称、地址和坐标仍属于可篡改客户端输入；仅做shape validation不能证明持久化数据来自AMap，也可能把伪造坐标升级为可导航地点。
- 决策：客户端稳定业务输入只有`ProviderPlaceSelection {provider=amap, source_ref}`。Backend必须在SQLite write transaction之外使用server-held Key调用AMap官方详情能力，验证returned ref、必需字段和坐标后生成authoritative normalized candidate；网络结束后才开启事务，原子create/reuse Place、Event、projections、positions和Day versions。客户端hint、坐标、地址、provider metadata和review状态均不构成权威来源。
- 原因：在不持有数据库写锁联网的同时，重建可审计的provider信任链，阻止客户端伪造可导航AMap Place。
- 影响：只有完整验证的POI可保存为amap/ref/gcj02/review=false；timeout、auth/quota、missing/malformed response、ref mismatch或非法坐标返回脱敏provider error且零写入，用户可改用ManualPlaceDraft。Fingerprint v2只使用稳定provider/ref，不使用可能随时间变化的服务器详情。Existing UUID 的 create replay 必须先按 D-031 比较 stored v2 fingerprint：匹配时直接返回当前 Event，不匹配时直接 409；两者都不得调用 AMap 或开启写事务。只有 new Event create、preview 或独立 Event update 中的新 provider selection 才执行服务器权威解析。
- 已拒绝方案：信任frontend回传detail；在SQLite write lock内查询AMap；以客户端`review=false`作为权威；先独立创建Place再创建Event；把raw provider response持久化。
- 未来重新考虑条件：引入另一Place provider时，为该provider独立冻结等价的服务器信任与坐标合同。

## D-035：M4 后 schedule 变化只能通过并发安全的 Event schedule mutation

- 状态：已接受；DTO ownership 与 generic `PATCH` transport wording 已由 D-037 supersede，本文的 schedule-mutation boundary、versions、targets 与 zero-write conflict 语义继续有效。
- 背景：M2.5 generic Event update允许同subtype日期变化并采用tail reconciliation；M3/M4支持任意position后，若继续只凭Event version修改日期，会绕过affected Day order versions并使用陈旧位置。
- 决策：M4上线后generic Event update只处理不改变projection Day mapping或role set的字段；schedule-changing请求返回`event_schedule_mutation_required`且零写入。专用schedule mutation携带expected Event version、old/new union的exact Day versions、updated schedule和所需projection targets，计算old/new plans后原子验证及reconcile。M4 只沿用 M2.5 的 stable projection identity/role/state mapping，不沿用 retained/new projection 自动尾部追加的 placement；验证后的 `projection_targets` 是 resulting positions 的唯一事实源，服务端据此构造最终 Day sequences 并校验 semantic ordering。Simple move只适用于activity/dining/other和same-day transport；same-day transport整体把departure/arrival date都改为target Day并保持times/timezones/places及single role。Cross-day transport、lodging和same-day→cross-day只能使用完整canonical schedule edit，不能单独移动projection。
- 原因：让所有会改变Day membership或role set的路径经过同一并发和顺序保护，关闭generic PATCH旁路。
- 影响：任一Event/Day/membership/Trip/role/position冲突返回结构化409且Event、fingerprint、projections、positions和Day versions零变化；成功时每个实际变化Day只增版一次。Retained ID 跨 Day 不得被强制尾部追加；用户提交中部 target 时必须落在规范化后的准确 target position，尾部也必须作为显式 target 提交。M4实现必须包含direct generic PATCH bypass与“M2.5 tail policy 不覆盖 target”回归。
- 已拒绝方案：继续让generic PATCH暗中tail reconcile；只校验Event version；same-day transport只改一端日期；允许multi-role projection独立move。
- 未来重新考虑条件：出现已冻结的新schedule operation，并能证明仍覆盖所有affected Day versions和positions。

## D-036：AMap live acceptance 的 scope reduction 必须先修改正式需求源

- 状态：已接受
- 背景：`PRODUCT_SPEC.md` 是正式 requirements source，当前 M2.5 范围要求 configured AMap 在合法 Key 与目标 VM 上完成独立 live acceptance。仅在 STATUS 或 ROADMAP 标记 deferred 不能改变产品合同，也不能满足 M3 的 “M2.5 complete” prerequisite。
- 决策：正常完成路径要求 12F 通过。若合法 Key、目标 VM 网络/权限或其他明确外部验收条件不可用，12F 必须标记 `BLOCKED / NOT PASSED`，M2.5 保持未完成且不得进入 M3。只有用户明确批准一个独立 requirements change session，并按实际影响修改 `PRODUCT_SPEC.md`、`PLAN_ITERATION_1.md`、`PLAN_M2_5.md`、`DECISIONS.md`、`TEST_PLAN.md`、`ROADMAP.md` 与 `STATUS.md`，通过定向 review 且由用户提交该需求变更后，才可按新合同判断缩减范围完成；其中 PRODUCT_SPEC 与 Iteration 1 plan 必须实质重定义 acceptance/completion scope，不能只改状态文本。
- 原因：保证范围缩减经过唯一需求源和依赖计划的正式变更，而不是由外部环境或 Codex 自行降低验收标准。
- 影响：12A—12E manual/no-key 核心可以独立完成和提交，但在当前合同下 12F skipped、deferred 或 unavailable 均不等于通过。Codex 不得自动修改要求；没有正式 scope revision 时，M2.5 和 M3 gate 继续保持 open/blocked。
- 已拒绝方案：只更新 STATUS/ROADMAP；把 skipped live test 记作通过；环境缺失时自动降低范围；先进入 M3 再补 12F。
- 未来重新考虑条件：用户发起并批准独立 requirements change，且上述正式需求、测试、路线和状态文档完成一致修改、review 与提交。

## D-037：Common Event DTO 与 details composition boundary

- 状态：已接受；其中仍未唯一指定 05C exact schema 与完整 union public name/mechanics 的 wording 由 D-039 narrow-supersede，05A ownership、primitives 与后续 composition boundary 继续有效。
- 背景：Immutable 0003 已冻结 common relational columns、physical `details_json`、positive `details_schema_version`、version、fingerprint 与 timestamps，但 05A planning 尚未精确定义 Common Create/Update/Persisted ownership。若 05A 先用 arbitrary JSON 或过早建立 concrete union，会把未验证 payload 暴露成 client-writable truth；若 title、price 或 version 在多层重复可写，也会产生漂移。
- 决策：05A 只建立 reusable common/base domain DTO 与 shared primitives，不建立最终 FastAPI wire DTO。Common Create 的 writable relational fields 精确为 `id`、`trip_id`、`category`、`subtype`、`notes`、`price_amount`、`currency`、`primary_place_id`、`origin_place_id`、`destination_place_id`；前四项 required，其余 optional nullable，price/currency 必须成对。Common Update 使用 full replacement common state，精确包含并要求显式表示 nullable `notes`、`price_amount`、`currency`、`primary_place_id`、`origin_place_id`、`destination_place_id`；omitted 不与 clear-to-NULL 混用。独立 concurrency precondition 名为 `expected_version`，不是可写 persisted `version`，也不属于 05A common state object。Common Persisted/Read 是 explicit internal relational projection，精确包含 `id`、`trip_id`、`category`、`subtype`、`title`、`notes`、`price_amount`、`currency`、三个 Place IDs、`details_schema_version`、`version`、`create_fingerprint`、`create_fingerprint_version`、`created_at`、`updated_at`。
- Details boundary：05A 的三个 common models 均不包含 `details` 或 `details_json`，不以 `dict[str, Any]`、raw payload、permissive envelope 或 fake union 占位。05B 定义 transport/lodging concrete details，05C 定义 activity/dining/other concrete details；后续 composition 才把 validated model 通过 `model_dump(mode="json")` 接到 physical `details_json`。`details_json` 不是 client-writable arbitrary JSON。Common notes、price/currency 和 Place relations 不得在 concrete details 中复制。
- Schema version：`trip_events.details_schema_version` 是唯一 canonical version truth；Create/Update client 不提供。未来 schema-v1 concrete details 由 Event service 写入 `1`；Persisted/Read 接受任意 positive integer，不限制为 `Literal[1]`。Unknown future version decode 属于 concrete details version-dispatch boundary，`details_json` 内不重复保存 version。
- Title/notes：canonical `title` 只在 Persisted/Read 中出现，Create/Update 不接受。未来 Event service 从 validated identifying facts 派生：transport 使用 origin/destination/service facts；lodging/activity/dining 使用 `name`/business identity；other 的 05C model 必须提供用户 identifying fact。05A 不实现 derivation。`notes` 是 Event-level mutable common field，不 silent strip/lower/blank-to-NULL，也不自创 max length。
- Price/currency：二者是 Event-level common truth，只能同时 NULL 或同时 non-NULL。`price_amount` 的 domain type 是 finite、non-negative `Decimal`，JSON input 必须是 decimal string，zero 合法，拒绝 float、NaN、Infinity 与 negative，不自创货币小数位上限。`currency` 只接受三个 ASCII uppercase letters，不 trim、不 case-fold，05A 不维护完整 ISO 4217 registry。Physical 0003 representation 不变，05A 不实现 persistence formatting。
- Place/UUID：三个 nullable Place relationship fields 在 common Create/Update 可写、Persisted 可读；05A 只验证 UUID，不查 FK、不创建 Place、不调用 provider、不做 category-specific requiredness。所有 Event/Trip/Place IDs 使用项目既有 Pydantic `UUID` convention：接受标准 parser 可解析的 textual UUID，输出 canonical UUID string，不要求 caller 输入预先为 lowercase canonical spelling，拒绝 malformed UUID。
- Shared primitives：Local Date 使用 Python `date` 与 ISO calendar date，拒绝以 `datetime` 代替。Local Time 使用 second-precision naive `datetime.time`，必须 `tzinfo is None` 且 `microsecond == 0`；JSON input/output 唯一 canonical lexical form 为精确 8 字符 `HH:MM:SS`，seconds 必填，拒绝 `HH:MM`、fractional seconds、tzinfo/offset、whitespace 与非 canonical/range-invalid 字符串，不 trim、round、truncate、silent add/remove seconds、timezone-convert 或 offset-normalize，也不依赖 Pydantic 默认 `time` coercion。Accepted value 的 `model_dump(mode="json")` 始终输出 `HH:MM:SS`；这只冻结 Local Time field 表示，不冻结整个 fingerprint payload 的 byte encoding。该秒精度与已冻结的 M2 `ItineraryItem` 及 immutable 0001 projection persistence 一致，避免未来 Event-to-projection 出现 rounding、truncation、precision loss 或第二套 canonical time representation，不修改 legacy M2 contract。Timezone 使用 stdlib `zoneinfo.ZoneInfo` 验证 IANA name，拒绝 fixed offset，不猜测且不 fallback UTC。05A 只定义 primitives；具体字段的 requiredness/nullability/business meaning 及 chronology、timezone pairing、projection semantics 仍属于 05B/05C/05D 和后续 integration。
- Strictness/read-only metadata：所有 05A DTO 使用 `extra="forbid"`，但不机械对整个 model 使用 `strict=True`；UUID/date/decimal-string 按字段合同解析。Common Create/Update 还拒绝 `title`、`details`/`details_json`、`details_schema_version`、persisted `version`、fingerprint metadata、timestamps、`time_mode`、subtype-specific fields、provider raw fields 与 typo fields。Persisted `version`、`create_fingerprint_version` 为 positive integer，fingerprint 为 exact lowercase 64-char SHA-256 hex，timestamps 复用现有 timezone-aware UTC contract；05A 不生成或比较 fingerprint。
- Time mode 与 decomposition：新 Event input 不含 `time_mode`；其 projection derivation 仍只属于 05D。顺序继续严格为 `05A → 05B → 05C → 05D`；05A 不实现 concrete details、title derivation、chronology、reservation、projection engine、DB writer 或 API。
- Supersession：本决策在 DTO ownership 与 update transport semantics 上替代 D-032 中“Update DTO 可携带与 persisted 完全相同 category/subtype”的可选方案，以及 D-035 中 generic `PATCH` 的旧 transport wording。D-032 的 persisted type immutability 与 D-035 的 M4 schedule-mutation boundary、versions、targets 和 zero-write conflict 语义继续有效；M4 已冻结的 `expected_event_version` 名称不变。
- 原因：让 05A 只冻结可复用的 common relational contract，在 concrete details 存在前不制造假 payload，同时为 title、price、details version、concurrency 和 fingerprint 保持单一 ownership。
- 影响：05A tests 必须逐项证明 exact fields、forbidden fields、category/subtype matrix、full replacement、UUID、price/currency、shared primitives、positive versions、fingerprint representation、no details 和 no time mode。05B/05C 必须复用 common truth，后续 service/domain integration 才负责 details serialization、title derivation、FK existence、fingerprint 和 persistence。
- 已拒绝方案：05A 暴露 arbitrary `details_json`；用 `dict[str, Any]` 等待 subtype models；让 client 独立编辑 canonical title；把 price 或 schema version复制进 details；PATCH-style omitted-field mutation；把 persisted `version` 作为普通 writable field；用 regex 伪验证 timezone；全 model strict mode破坏正常 JSON parsing。
- 未来重新考虑条件：新的 Event transport/API version 或 details-version dispatch 有正式需求，并先证明不会改写 0003、历史 fingerprint canonical bytes、persisted type immutability 或现有 projection contract。

## D-038：05B transport/lodging details canonical semantics

- 状态：已接受；D-039 将本决策的 details-v1 lexical、optional/null 与 canonical serialization semantics 明确扩展到 05C，但不 supersede 或修改任何 05B 内容。
- 背景：05A 已提交并冻结 shared primitives 与 common/details ownership，但首次 05B Frozen Contract Audit 发现五个实现阻断：DST ambiguous/nonexistent policy、optional omitted/null/canonical serialization、business-string lexical/length、auxiliary operational times 与 partial-union publication boundary 均未唯一。若直接实施，不同实现会产生不兼容的 `details_json`、chronology 或 public type surface。
- 决策 — exact concrete matrices：05B 只发布四个 `extra="forbid"` concrete models。Flight required non-null 为 `kind`、`flight_number`、`origin_name`、`destination_name`、`departure_date`、`departure_time`、`arrival_date`、`arrival_time`，optional nullable 为 `origin_timezone`、`destination_timezone`、`origin_terminal`、`destination_terminal`、`gate`、`seat`、`cabin`、`booking_reference`。Train required non-null 为 `kind`、`train_number`、`origin_name`、`destination_name`、`departure_date`、`departure_time`、`arrival_date`、`arrival_time`，optional nullable 为 `origin_timezone`、`destination_timezone`、`carriage`、`seat`、`ticket_gate`、`booking_reference`。Ferry required non-null 为 `kind`、`service_or_route`、`origin_name`、`destination_name`、`departure_date`、`departure_time`、`arrival_date`、`arrival_time`，optional nullable 为 `origin_timezone`、`destination_timezone`、`seat_or_cabin`、`booking_reference`。Lodging required non-null 为 `kind`、`name`、`check_in_date`、`check_in_time`、`check_out_date`、`check_out_time`，optional nullable 为 `room_type`、`booking_reference`、`phone`、`check_in_instructions`；lodging 无 timezone。
- 决策 — `kind` 与 version：每个 `kind` 都 required、non-null、无 default，并分别精确为 `Literal["flight"]`、`Literal["train"]`、`Literal["ferry"]` 或 `Literal["lodging"]`；不 strip、case-fold 或 alias。Concrete JSON 不含 `schema_version`/`details_schema_version`，关系型 `trip_events.details_schema_version` 是唯一 version truth。
- 决策 — optional/null/canonical dump：所有 optional fields 可 omitted 或显式 JSON `null`，二者在 business、validation、persistence、details semantic 与 chronology 层完全等价并验证为 `None`；调用方是否显式提供 key 不是 schema v1 business distinction。Pydantic 可以自然保留不同的 `model_fields_set` 或等价 framework-internal provenance；本决策不要求删除、归一化、伪造或覆盖该 non-normative metadata，也不要求两种输入的 internal field set 相等。Canonical details serialization 是不带 `exclude_none=True`/`exclude_unset=True` 的 `model_dump(mode="json")`，包含完整 model field surface并把 `None` 写成 JSON `null`；omitted 与 explicit-null input 的 canonical dump 必须相同，dump/validate round-trip 后保持相同 domain semantics。05B 不实现 persistence 或 fingerprint；未来层不得只因 internal provenance 不同而形成两种 05B business states，并仍须遵守当时冻结的 fingerprint-version contract。本决策不修改任何历史 fingerprint version、canonical bytes、stored digest 或 decoder。
- 决策 — strict strings：所有 05B business strings 拒绝 int、float、bool、bytes、collection/object coercion。Required identifying strings non-null；optional strings omitted/null 可用，non-null 时执行同一规则。合法 non-null value 至少包含一个 non-whitespace Unicode code point；Unicode whitespace 只判断 blank，validation 不 trim、case-normalize、collapse whitespace或改写原值。普通 short business strings 按未修改原值计数、最多 256 Unicode code points，覆盖 flight/train/service number、origin/destination、terminal/gate/seat/cabin/carriage/ticket gate、seat-or-cabin、booking reference、lodging name/room type/phone 及其他保留短字段；`check_in_instructions` 最多 2000。`phone` 不做格式解析；不做 carrier、flight/train-number 或 booking-reference normalization。
- 决策 — 05A primitives/timezones：05B 原样复用 committed `LocalDate`、exact-second `LocalTime` 与 `IanaTimezone`，不得修改 05A。Transport 两个 timezone independently optional；both/none/only-one 都允许，non-null 必须是有效 IANA name。Lodging 不增加 timezone。
- 决策 — transport chronology/DST：flight/train/ferry 共用三层规则。第一层，`arrival_date < departure_date` 永远拒绝。第二层，任一 timezone 缺失时不比较 absolute instant，也不按 date/time tuple 或 wall-clock 猜测；第一层通过后，同日 arrival clock equal/earlier 可保存。第三层，两 timezone 都存在时，两 endpoint 均须 unique-resolve；能 round-trip 回相同 local fields 的 distinct instant 为零表示 nonexistent、多于一个表示 ambiguous，任一情况都拒绝。不得 normalize gap、silent shift、选 offset、默认 fold 或新增 `fold`/explicit offset；direct Python `time.fold` hint 也不能绕过 ambiguous rejection。两端 unique 后要求 `arrival_instant > departure_instant`，equal/earlier 拒绝；允许 same-date、overnight、cross-date、multi-day。05B 不生成 duration、warning、projection 或 `time_mode`。
- 决策 — lodging chronology：只比较 local wall-clock fields。Checkout date earlier 拒绝；later 直接通过且不额外比较 times；same date 仅 `check_out_time > check_in_time` 通过，equal/earlier 拒绝。因此次日相同 clock time通过。Lodging 不做 IANA、ZoneInfo instant、DST 或 duration。
- 决策 — auxiliary operational times：`check_in_deadline`、`suggested_airport_arrival`、`suggested_terminal_arrival` 不属于 05B schema-v1 canonical schedule facts，延后到独立 operational/reminder metadata contract。仅 LocalTime 无法表达前一日/跨午夜提醒；当前使用 Event `notes`，不得在 05B 发明 LocalDateTime、duration、offset 或 relative-minutes schema。
- 决策 — union publication：05B 不发布 `EventDetails`、`TripEventDetails`、`ManualDetails` 或任何公共 four-branch partial union；tests 如需 discriminator adapter 只能 test-local。05C 完成另外九个 concrete models 后，才发布完整 13-branch strict discriminated union。
- 决策 — ownership/boundaries：Concrete details 不复制 category/subtype/title、notes、price/currency、三个 Place relations、details version、Event version/fingerprint/timestamps 或 `time_mode`。`origin_name`、`destination_name` 与 lodging `name` 是 identifying facts，不是 Place UUID duplication；05B 不查/建 Place、不调用 provider。Reservation/booking surface 只保留 matrices 中的 `booking_reference` 与 seat/cabin/terminal/gate/carriage/ticket-gate/room-type/phone/instructions fields，不新增 reservation status、confirmation number、carrier/operator、address、URL、room number、provider/raw payload 或 duration。
- Supersession：本决策只 narrow-supersede D-023 中没有定义 DST gap/overlap 与 missing-timezone 05B validation layer 的 chronology wording，以及 D-037 中可能被读成 05B 即可发布 partial union 的 details-composition wording。D-023 的 projection shape与后续 missing-timezone preview warning继续有效；D-037 的 05A ownership、primitives与完整 composition boundary继续有效。
- 原因：让新 05B implementation session 能从 exact fields、values、serialization、chronology 与 public exports 得到唯一结果，同时不提前实现 05C/05D、projection、provider 或 operational reminder schema。
- 影响：05B tests 必须覆盖四个 exact matrices、required/optional/null、canonical null dump、strict string与长度边界、exact kind、DST unique/nonexistent/ambiguous、transport/lodging chronology、common/deferred field拒绝、无 partial production union及 JSON round-trip。DST fixtures 固定 date 与 IANA zone，不依赖机器当前 timezone/date。
- 已拒绝方案：Pydantic string coercion；trim 后保存；canonical dump省略 `None`；accept/normalize nonexistent time；默认任一 ambiguous fold；缺 timezone时比较 wall clock；以 LocalTime 表示前一日提醒；05B 暴露四分支公共 union；在 details 复制 common 或 provider facts。
- 未来重新考虑条件：需要表示 DST overlap、结构化 operational reminder、改变 string limits/null distinction 或新增 details schema version时，必须先冻结新的 schema evolution、serialization/fingerprint compatibility 与完整 13-branch union影响，不能回改 schema v1。

## D-039：05C activity/dining/other details 与完整 EventDetails union semantics

- 状态：已接受
- 背景：05B 已提交并冻结。首次 05C Frozen Contract Audit 发现七个 implementation blocker：05C business-string lexical semantics、short/long type与length、omitted/null/canonical serialization、`duration_minutes`/`reservation_status` scalar strictness、reservation cross-field semantics、完整 union 的 exact public name/mechanics，以及 durable TEST_PLAN 均不唯一。现有 05B focused test 还把“exact public model surface”和“任何含四个 05B models 的 public union”当作 05B milestone invariant；05C 合法新增九个 models 与完整 union 时必须最小演化这些 publication assertions，而不能削弱 05B semantic regression。
- 决策 — exact nine models/matrices：05C 恰好发布 `AttractionDetails`、`CheckInSpotDetails`、`ExperienceDetails`、`BreakfastDetails`、`LunchDetails`、`DinnerDetails`、`CafeDetails`、`OtherDiningDetails`、`OtherDetails` 九个 `extra="forbid"` concrete models。三个 activity models required non-null 为 `kind/name/date`，optional nullable 为 `arrival_time/duration_minutes/reservation_status/reservation_details`。五个 dining models required non-null 为 `kind/name/date`，optional nullable 为 `arrival_time/reservation_status/reservation_details/recommended_dishes`。Other required non-null 为 `kind/name/date`，optional nullable 为 `time/duration_minutes`。这些 surfaces 完整且排他；dining 不另存 `meal_type`。
- 决策 — exact `kind`：九个 `kind` 都 required、non-null、无 default，分别是 strict exact `Literal` token `attraction`、`check_in_spot`、`experience`、`breakfast`、`lunch`、`dinner`、`cafe`、`other_dining`、`other`；missing/null/unknown/其他 subtype/大小写或 whitespace 变体/non-string 全部失败，不 trim、case-fold、alias、derive 或 coerce。`other` 是 exact subtype，不是 fallback。
- 决策 — details-v1 strings：D-038 的 strict/nonblank/preserve-original Unicode lexical semantics 扩展到 05C。所有 non-null strings 拒绝 scalar、binary、collection/object coercion；empty/Unicode-whitespace-only 失败，含至少一个 non-whitespace code point 才通过；不 trim、case/whitespace/Unicode normalize。九个 `name` 都是最多 256 Unicode code points 的 short business string。`reservation_details` 与 `recommended_dishes` 都是最多 2000 code points 的 long free-form string，不是 list/object/structured booking/menu payload。Length 按未修改原值 code points，不按 bytes、graphemes、trimmed length 或 display width。05C 实现复用现有 private short/2000 primitives，不复制语义或改变 05B。
- 决策 — optional/null/canonical：D-038 的 details-v1 optional/null semantics 扩展到 05C。所有 optional fields omitted 与 explicit JSON null/Python `None` 均合法并得到 `None`，在 validation/domain/canonical/future persistence business semantics 上等价。Pydantic `model_fields_set` 或等价 internal provenance 可自然不同且 non-normative；validator 不得据此改变业务行为，也不删除、归一化或伪造 provenance。Canonical representation 是不带 `exclude_none`/`exclude_unset` 的 `model_dump(mode="json")`，输出完整 field surface与 null keys；omitted/null input canonical dump相同。05C 不冻结 key order/bytes，不实现或修改 fingerprint。
- 决策 — duration：`duration_minutes` optional nullable；non-null 是 strict integer且 `>0`。`1` 合法；0、negative、bool、float（含整数值 float）、numeric string、`Decimal`、bytes与其他 coercible scalar失败。JSON integer合法，不设置 arbitrary max，不推导 end/cross-midnight/warning/projection/time mode。
- 决策 — reservation：`reservation_status` optional nullable exact token domain 只有 `not_required`、`recommended`、`required`、`reserved`，拒绝 case/whitespace/alias/arbitrary string以及int/float/bool/bytes/bytearray/collection/object coercion。唯一 dependency 是 `reservation_details is not None` 时 status 必须 non-null；反向不要求，四个 status 都允许 details null，且 `not_required + non-null details` 合法。Details 只是 free-form state note，不是 confirmation object；不得增加 booking reference、confirmation、reservation ID/date/time、party size、ticket、opening hours、phone/address/URL、provider或结构化 booking fields。
- 决策 — date/time/no chronology：九个 `date` 复用 05A `LocalDate`；activity/dining `arrival_time` 与 other `time` 复用 05A `LocalTime`。05C 没有 timezone/IANA/ZoneInfo/DST、absolute instant、ordering、duration-derived end 或 cross-midnight inference；这些值只是 canonical business facts。05C 不生成 warning、projection、schedule endpoint 或 `time_mode`。
- 决策 — bases/ownership/title/version：activity 与 dining exact matrices 各可使用 private shared base，但 concrete classes 自己声明 exact kind；不发布 generic Activity/Dining catch-all或 permissive superset。Details 不含 ID/Trip/category/subtype/title/common notes/price/currency/Place relations/details version/Event version/fingerprint/timestamps/time mode/order/position/projection state，不查询或创建 Place、验证 FK、调用 provider或保存 raw payload。九个 `details.name` 都是未来 title derivation 的 identifying fact；05C 只验证/保存原值，不 derive/mutate title。`trip_events.details_schema_version` 仍是唯一 version truth，details JSON 不含 version，05C 不持久化。
- 决策 — complete public union：唯一 public complete details alias exact name 为 `EventDetails`。它恰好由现有 `FlightDetails/TrainDetails/FerryDetails/LodgingDetails` 与上述九个新 models组成，05B classes 直接复用且语义不变。Union 必须语义等价于 `Annotated[<exact 13-model union>, Field(discriminator="kind")]`；valid kind解析为 exact concrete class，missing/null/unknown/wrong kind和branch-only extra失败。没有 duplicate、fallback、`Any`、`dict[str, Any]`、raw/permissive/unknown branch；`other`不兜底。
- 决策 — publication boundary：除九个 concrete models 与 `EventDetails` 外，不发布第二个 Event-details-related alias，例如 `TripEventDetails`、`ManualDetails`、complete/partial/wrapped alias；也不发布 public TypeAdapter、validator singleton、registry或kind→model map。Test 可以使用 test-local `TypeAdapter(EventDetails)`。`EventDetails` 只是 details domain，不是 common+details envelope；05C 不发布 final EventCreate/Update/Read DTO，未来 composition才验证 `details.kind == Event.subtype`。
- 决策 — 05B test evolution：05C implementation 只允许最小修改 05B focused test 中旧 exact global public Pydantic surface与no-public-partial-union scanner。Scanner只豁免 exact complete `EventDetails`，继续拒绝 four-branch 05B alias、nine-branch 05C alias、第二 complete alias、其他 alias与wrapped graph；不得删除、skip或disable。Flight/Train/Ferry/Lodging 的 matrices、required/null、kind、strings/Unicode/length、chronology/DST/fold/boundaries、serialization与scope tests不得修改或削弱，真实 regression修production。
- 决策 — 05C test ownership：05C focused suite接管最终 complete public module-defined Pydantic model surface、唯一 public details alias、exact 13 branches/discriminator/no fallback。Expected model/field/branch mapping全部由test侧独立hard-code，不从production union/base/registry生成。Durable gate还覆盖九个 required/optional/null、strict strings 256/257与2000/2001（含multibyte、combining、trim-before-count）、strict duration（含bool/float/string/Decimal）、四status与dependency、cross-group/common/timezone extras、canonical null dump、concrete与all-branch union round-trip及JSON Schema sanity。
- 决策 — 05D exclusion：05C 不实现 `time_mode`、projection、schedule mutation、persistence/API、title derivation、fingerprint或provider。05D 仍是 05C review/verify/commit 后的独立 Time derivation单元；其 hard-reservation token 使用 `reserved`，不是历史 `confirmed`。
- Supersession：本决策不 supersede D-038；它只把 D-038 的 details-v1 lexical、optional/null 与 canonical serialization semantics扩展到05C，D-038全部05B内容继续有效。本决策 narrow-supersede D-037 中关于05C/full-union仍未唯一的旧措辞，以及 D-019 中 `reservation_status=confirmed` 的旧 token wording；D-037 的05A ownership/primitives/composition boundary与D-019的time-mode ownership/其余推导规则继续有效。
- 原因：让下一全新 05C implementation session 只依赖 committed plan、D-039、TEST_PLAN和实际代码即可唯一实现，不需要旅行常识、Pydantic习惯或公共API命名猜测，同时允许 roadmap 预期的完整 union 出现而保留全部05B业务回归。
- 影响：05C implementation原则上只改 Event model、新 focused test与旧05B test的两个publication-sensitive assertions；不得修改migration、DB/API/frontend/dependency/data或开始05D。Review必须攻击 permissive shared base、coercion/null drift、reservation规则扩张、公共alias漏检、fallback和05B test weakening。
- 已拒绝方案：generic optional activity/dining superset；arbitrary reservation string/object；structured dish list；duration coercion/max/end推导；timezone/chronology；把common title/Place/version复制进details；`other` catch-all；多个union aliases；public adapter/registry；Event envelope；删除旧05B scanner或放宽05B semantic tests。
- 未来重新考虑条件：需要新增 subtype、结构化 reservation/menu、timezone/chronology、duration limit、不同 null distinction或details schema v2时，必须先冻结独立 schema evolution、backward decode、canonical serialization/fingerprint与public union compatibility，不得回改schema v1。

## D-040：05D TimeMode derivation callable and composition boundary

- 状态：已接受；本决策是 05D engineering contract authority。它继承 D-019 的 `fixed`/`suggested`/`flexible` 产品语义，只精确冻结 05D callable、composition、error 与 test boundary；不 supersede D-038 或 D-039，也不改变 05A/05B/05C 已冻结的 model surface、validation、chronology、serialization 或 ownership。
- 背景：首次 05D Frozen Contract Audit 已确认 13-subtype 业务真值表、no duration-derived end、no timezone/DST work、no projection generation 与 no persistence/mutation 基本冻结，但 callable module/publication、exact semantic signature、input/output domain、subtype/details mismatch ownership、runtime misuse behavior 与 durable TEST_PLAN 仍不唯一。若直接实现，至少可以合理产生 `derive_time_mode(details)`、`derive_time_mode(subtype, details)`、result object 或 composition-level mismatch validator 等互不兼容 surface。
- 决策 — 唯一 public callable：05D 恰好在 `backend/app/models/events.py` 新增一个 public callable `derive_time_mode`，public import location 为 `app.models.events.derive_time_mode`。在 05D implementation diff 中，允许新增的 module-defined public top-level API definition 恰好只有该函数；05D 不新增独立 production module，也不发布 `derive_event_time_mode`、`get_time_mode`、`calculate_time_mode`、`TimeModeDeriver`、public result/registry/dispatch object 或第二个等价 derivation callable。该约束是 05D milestone-scoped diff/review gate，不是永久冻结 `events.py` 此后所有 public symbol 的 runtime snapshot。
- 决策 — exact semantic signature：public contract 唯一为 `derive_time_mode(details: EventDetails) -> TimeMode`。整个 signature 恰好一个参数，名称为 `details`、kind 为普通 positional-or-keyword、无 default；不得改成 positional-only、keyword-only、`*args`、`**kwargs` 或增加 subtype/category/common/context 等第二参数。合法 exact-domain object 既可 positional 调用，也可用 `details=` keyword 调用。Input annotation 的 resolved semantic type 恰为 `EventDetails`，return annotation 恰为 existing `app.models.core.TimeMode`；不冻结 annotation quoting、source whitespace 或 AST spelling。
- 决策 — exact validated input domain：调用方必须先完成 05A primitives 以及 D-038/D-039 concrete validation，再传入由正常 validation/construction path 产生的 object；`type(details)` 必须精确等于 `FlightDetails`、`TrainDetails`、`FerryDetails`、`LodgingDetails`、`AttractionDetails`、`CheckInSpotDetails`、`ExperienceDetails`、`BreakfastDetails`、`LunchDetails`、`DinnerDetails`、`CafeDetails`、`OtherDiningDetails`、`OtherDetails` 之一。Python subclass 不属于 05D normative domain，即使继承其中一类并使用合法字段构造也必须 `TypeError`；封闭 exact-13 policy 不允许 subclass 新 validator、字段或语义静默成为 canonical branch。通过 `model_construct`、事后 mutation 或 monkeypatch 人为制造的不合法 exact-class object也不属于 valid-domain no-error guarantee，05D 不负责重新 validation，且本决策不为其冻结新异常合同。05D 不做 raw dict/JSON decode、`TypeAdapter(EventDetails)` parsing、kind coercion、string normalization、LocalDate/LocalTime parse 或 validation。
- 决策 — no common Event/composition input：`derive_time_mode` 不接受 category、subtype、`CommonEventCreate`、`CommonEventUpdate`、`CommonEventPersisted`、数据库 row 或尚不存在的 common+details envelope。完整 05D 真值表只在上一条 closed exact-13 domain 内依赖 exact runtime class及下述相关 fields；`kind` 已是 concrete model validation后的 invariant，不是让 foreign model或raw mapping进入的 duck-dispatch入口。
- 决策 — mismatch ownership：由于 05D 只有 `EventDetails` input，05D 没有 Event subtype 与 `details.kind` mismatch 概念，不验证 category/subtype matrix，也不增加 subtype/category 参数或 mismatch exception。D-039 的“future composition enforces `details.kind == Event.subtype`”继续有效；该 invariant 属于后续 composition/service，不属于 05D。旧 05D 文档中的“非法组合”不得再解释为 subtype/details、category/details 或 projection mismatch。
- 决策 — output domain 与 enum reuse：返回值恰好是 `backend/app/models/core.py` 已有 public `TimeMode` 的 enum member，serialized/domain values 继续只有 `fixed`、`suggested`、`flexible`。不得返回裸 `str`、dict、tuple、dataclass、Pydantic result、projection descriptor 或 mutated Event，也不得创建第二个 enum、Literal duplicate、`TimeModeResult`、`EventTimeMode` 或 `TimeDerivationResult`。
- 决策 — transport：任一 validated `FlightDetails`、`TrainDetails` 或 `FerryDetails` 始终返回 `TimeMode("fixed")`。05D 不按 same-day/cross-day、departure/arrival clocks、timezone absent/one-sided/both-present、DST、duration 或 Place 分支；同日与跨日 transport 的 mode 相同。
- 决策 — lodging：任一 validated `LodgingDetails` 始终返回 `TimeMode("fixed")`，不按 same-day/cross-day、check-in/out clock、room/booking facts 分支，也不生成 `check_in`/`check_out` roles。
- 决策 — activity：`AttractionDetails`、`CheckInSpotDetails`、`ExperienceDetails` 使用同一完整规则。`arrival_time` 的 validated domain value 为 `None` 当且仅当时间语义上 absent；absent 时无论 `reservation_status`（包括 `reserved`）都返回 `TimeMode("flexible")`。除此以外的任一 valid `LocalTime` 都语义上 present：present 且 status 是 `reserved` 时返回 `TimeMode("fixed")`；present 且 status 是 `None`、`not_required`、`recommended` 或 `required` 时返回 `TimeMode("suggested")`。
- 决策 — dining：`BreakfastDetails`、`LunchDetails`、`DinnerDetails`、`CafeDetails`、`OtherDiningDetails` 使用与 activity 完全相同的 time-presence-first 规则：无 `arrival_time` 始终 `flexible`；有 `arrival_time` 且 `reserved` 为 `fixed`；有 `arrival_time` 且 status 是 `None`、`not_required`、`recommended` 或 `required` 为 `suggested`。
- 决策 — other：`OtherDetails.time` 的 validated domain value 为 `None` 当且仅当时间语义上 absent，此时返回 `TimeMode("flexible")`；任一 valid `LocalTime` 都语义上 present，此时返回 `TimeMode("suggested")`。Other 在 05D 永不返回 `fixed`。
- 决策 — time presence 与 precedence：05D 冻结可观察的 domain predicate，不冻结某种 Python source syntax。Activity/dining 的 `arrival_time`、other 的 `time` 都仅在 validated value 为 `None` 时 absent，任一 valid `LocalTime`（包括 `00:00:00`）均 present；实现可以使用任何行为完全等价的表达，不要求源码出现 `is not None`，也不以 AST/source scan检查具体布尔写法。Midnight activity/dining 按 reservation status 得到 `fixed` 或 `suggested`，other 得到 `suggested`。Activity/dining 必须在业务语义上先区分 absence/presence，所以 no-time + `reserved` 仍为 `flexible`。
- 决策 — irrelevant fields：`reservation_details` 与 dining `recommended_dishes` 永不影响 mode；只有 `arrival_time` present 时 `reservation_status` 才影响 activity/dining。`duration_minutes` 永不影响 05D：activity/other 无时间 + duration 仍 `flexible`，有时间 + duration 仍按上述规则。相同 time/status 仅改变这些 irrelevant fields 时结果必须相同。
- 决策 — duration/cross-midnight exclusion：05D 不计算 end、overflow、next-day date、warning 或额外 projection，不修改 date/time。`23:30:00 + 180 minutes` 或任意已由 D-039 接受的更大 positive duration 都只按 time presence/status 得到 mode；不存在 duration overflow error。
- 决策 — timezone/DST 与 primitive ownership：05D 不调用 `ZoneInfo`、不做 UTC/local conversion、不猜 timezone、不补默认 timezone，也不重复 05B chronology/DST validation。D-038 仍唯一拥有 transport validation 的 unique/nonexistent/ambiguous local-time 与 absolute-instant semantics。05D 不 parse、validate、normalize 或 serialize LocalDate/LocalTime，只消费 activity/dining `arrival_time` 或 other `time` 的上述 semantic absence/presence；transport/lodging 的具体 clocks 无需读取即可决定 mode。
- 决策 — pure total function：对由正常 validation path 产生、runtime class 精确属于 closed 13-class set 的合法 input，`derive_time_mode` deterministic、side-effect free，始终返回 `TimeMode`；不得 mutate `details` 或 nested values，也不得读写 common Event、database、Day、Place、ItineraryItem、global registry、network、provider 或 timezone source。相同 validated input 返回相同 member；该合法 domain 不得抛出 `ValidationError`、`ValueError`、`AssertionError`、`NotImplementedError` 或 `TypeError`。
- 决策 — defensive runtime misuse：若 `type(details)` 不精确属于上述 closed 13-class set，必须 raise `TypeError`。这包括 `None`、`{}`、`"flight"`、`object()`、带 valid-looking `kind="flight"` 的 unrelated Pydantic `BaseModel`、完整且本可由 `FlightDetails` 成功验证但尚未转换的 raw mapping，以及任一 concrete details subclass。不得 coerce、调用 TypeAdapter、从 mapping/foreign model读取 kind 或接受 raw payload。Exception message non-normative，不冻结 wording、repr 或 class-list 顺序，也不引入 custom domain error。
- 决策 — projection/06 handoff：05D 不输出或计算 `planned_start`、`planned_end`、`single`、`departure`、`arrival`、`check_in`、`check_out`、projection descriptor/UUID/`event_id`/`event_role`、Day mapping、Place mapping、position、`order_version`、identity reuse、reconciliation、tail append、compaction、conflict 或 zero-write behavior。M2.5-06 只按随后接受的 D-041 独占 pure desired role、Day、planned-time、Place relation 与 descriptor-shape推导；其防御性 gate 仅是 D-041 的 missing-Day 与 lodging chronology checks，不拥有 transport chronology resolver 或 preview warning。05D 只提供 `TimeMode` value。
- 决策 — writable/persistence boundary：`time_mode` 继续是 backend-derived，不加入 Common Create/Update/Persisted、concrete details 或 `EventDetails` JSON，不成为 client-writable state。05D 不持久化、不开 API、也不决定后续 service 何时消费该 value。
- 决策 — public/private implementation boundary：05D 不发布 public dispatch registry、kind→mode map、result model、deriver class、adapter、第二 derivation callable或其他 public helper。必要 private `_...` helper/constant或小型 private exact-class tuple允许；具体 exact-type guard、if/elif、match、branch order与private names不冻结，只要求可观察结果遵守 closed exact-13 contract。05D formal review以 production diff确认本 milestone只新增一个 module-defined public top-level definition `derive_time_mode`；不建立永久 runtime/AST scanner锁死 `events.py` 未来经新合同允许的 surface。05D 前已有 symbols不在本 gate内；为annotation/return导入 canonical `app.models.core.TimeMode` 所形成的 imported binding不是第二个 05D-defined domain type或result model，但 canonical owner仍仅为 `app.models.core.TimeMode`，05D不得重新定义第二个 `TimeMode`。
- 决策 — implementation/closeout file lifecycle：从 05D code implementation 开始，经过 targeted verification、formal adversarial review、finding closure、narrow re-review，直到 full `./scripts/verify.sh` PASS 为止，implementation-phase file scope 恰好是修改 `backend/app/models/events.py` 与新增 `backend/tests/unit/test_event_time_derivation.py`；此阶段 `docs/STATUS.md` 也必须保持未修改，并且不得修改 `core.py`、05A/05B/05C focused tests、migrations、其他 docs、API/DB、provider/frontend 或 dependencies。只有 final review 已确认 P0/P1/P2 = 0 且 full verify PASS 后，才进入 post-full-verify closeout：此时允许且依照 `AGENTS.md` 必须只更新 `docs/STATUS.md`，记录 milestone、验证、状态与下一动作；最终 05D commit expected scope 因而恰好是上述两个 implementation/test files 加 `docs/STATUS.md`。Closeout 不得顺手修改 `PRODUCT_SPEC.md`、`PLAN_M2_5.md`、`PLAN_ITERATION_1.md`、`DECISIONS.md` 或 `TEST_PLAN.md`；若 review 发现合同本身必须改变，应先 STOP 并开启新的 docs checkpoint，而不是扩大 closeout scope。
- 决策 — durable test ownership：新 focused file 独占 callable existence与exact reflected signature、positional/keyword calls、existing `TimeMode` return、test-owned exact-13 branch mapping、transport/lodging date/timezone irrelevance、activity `3×10`/dining `5×10` complete time-presence×reservation-status matrices、other midnight/duration matrix、reservation text/dishes irrelevance、pure/input-unchanged，以及全部13个concrete base各自的test-local subclass、foreign typed model、valid-looking raw mapping与基础 raw objects 的 `TypeError` boundary。Activity/dining 的10-case矩阵是ABSENT/PRESENT与`None/not_required/recommended/required/reserved`的完整笛卡尔积：无时间时五种status全部`flexible`；有时间时`reserved`为`fixed`、其余四种为`suggested`。Expected kinds、exact classes、status/time cases和modes由test侧独立hard-code，不从 production mapping、private constants、`EventDetails` reflection 或 callable output 生成。第二 public callable/result/registry等 publication exclusions由上一条 milestone-scoped production-diff review gate负责，不由永久 module-surface unit-test snapshot负责。
- Supersession：本决策不 supersede 整个 D-019；它继承 D-019 的三值产品含义并精化 05D engineering surface。它只 narrow-supersede 05D 相关旧文档中允许不同 input shape、result shape、composition ownership或把“非法组合”归给 05D 的不唯一措辞。D-038 与 D-039 完整继续有效；D-039 的 future composition mismatch ownership 明确保留。
- 原因：使新的 05D implementation session 可以只依赖 committed docs 和既有 validated models，唯一实现 `EventDetails → TimeMode`，无需设计 API、Event envelope、error hierarchy 或 projection boundary。
- 影响：05D implementation 不改变 05A/05B/05C DTO/details semantics，不需要 migration、DB/API 或 frontend。Review 必须攻击 exact-type/subclass boundary、signature default/kind、第二 public callable/result type、foreign/raw coercion、midnight两条status路径、no-time + reserved priority、duration/timezone leakage、input mutation与 projection scope creep；不以具体 source boolean syntax作为合规条件。
- 已拒绝方案：`derive_time_mode(subtype, details)`；传入 common Event/envelope；从 raw dict/JSON 解析；返回 result object/dict/string；公开 registry/deriver；在 05D 验证 subtype/details mismatch；从 duration 推导 end；按 timezone/DST 或 same-day/cross-day 改 mode；同时生成 projection descriptors。
- 未来重新考虑条件：产品新增 TimeMode token、details schema version 或 composition API，且先通过独立 contract repair 冻结 backward compatibility、callable versioning、serialization、tests 与 06/service impact；不得在 05D implementation 中临时扩张本 surface。

## D-041：Pure Event projection plan contract

- 状态：已接受；本决策是 M2.5-06 engineering/domain boundary authority。它继承 D-038 已验证的 transport/lodging semantics、D-039 已验证的 activity/dining/other semantics 与 D-040 的唯一 `derive_time_mode(details)` source，不整体 supersede 或修改三者。
- 背景：首次 M2.5-06 Frozen Contract Audit 确认 pure deterministic projection planning 的高层职责已经存在，但 production module/public callable/signature、exact input/output、descriptor shape、Day/Place mapping、planned fields、duration/cross-midnight、composition、IDs/order/reconciliation、errors、warnings、output ordering、durable tests、exact files 与 closeout lifecycle 仍可产生多个合理而不兼容的实现。06 在这些选择冻结前不得开始。
- 决策 — exact responsibility：06 只把 validated exact canonical `EventDetails`、already-resolved optional Place relation UUIDs 与 already-resolved local-date→Day-UUID mapping，纯推导为 ordered immutable desired projection descriptors。06 不创建 `ItineraryItem`、不读写数据库、不查询 Trip/Day/Place、不生成 item/projection UUID、不携带 `event_id`、不分配 `position`、不修改 `order_version`、不做 tail append/stable compaction/reconciliation、不接收 existing projections、不处理 legacy `event_id=NULL` items，也不承担 HTTP/API/service orchestration。
- 决策 — exact production module/publication：唯一 production file 是 `backend/app/event_projections.py`，public import location 是 `app.event_projections`；不得使用 `backend/app/events/projections.py`、`backend/app/models/projections.py`、`backend/app/services/...` 或“equivalent module”，也不得为 06 创建 package hierarchy。06 新定义的 public production API 恰好是 `ProjectionDescriptor` 与 `derive_projection_plan`；为annotations/implementation导入的 canonical `UUID`、`date`、`Mapping`、`Literal`、`LocalTime`、`TimeMode`或details classes不是06新定义的domain API，其canonical owner不变。必要 helper 只能是 private `_...`，不得发布第二 callable、deriver/registry、public role alias、result/error/warning wrapper 或 DTO。
- 决策 — exact immutable output type：`ProjectionDescriptor` 必须精确使用 `@dataclass(frozen=True, slots=True)`，不是 Pydantic/client/API/DB DTO。Dataclass fields 的定义顺序与完整 surface 恰好为：`role: Literal["single", "departure", "arrival", "check_in", "check_out"]`、`day_id: UUID`、`planned_start: LocalTime | None`、`planned_end: LocalTime | None`、`place_id: UUID | None`、`time_mode: app.models.core.TimeMode`；六个字段全部required且无default。不得增加 `id`、`event_id`、`trip_id`、`position`、`order_version`、`title`、`category`、`subtype`、`details`、`duration`、warnings、errors 或 database metadata。它是trusted internal typed value object：这些hints与五个role tokens冻结06 engine的static/semantic output contract，但direct dataclass constructor不是runtime validation boundary，不得增加`__post_init__`、Pydantic、Literal、UUID、LocalTime或TimeMode runtime validator。`derive_projection_plan`自身必须只构造满足上述semantic types与role vocabulary的descriptors；手工以错误typed values直接调用constructor不承诺runtime rejection。
- 决策 — exact output container：成功结果恰好为 `tuple[ProjectionDescriptor, ...]`，不是 list、`ItineraryItem`、Pydantic response、DB rows、mutation plan 或 `ProjectionPlan` wrapper。每次成功调用返回一个新 tuple 和新 immutable descriptors；值相等的重复调用不得共享 mutable state。Tuple order 是 normative：single category 只有唯一元素；cross-day transport 为 `departure, arrival`；lodging 为 `check_in, check_out`。
- 决策 — exact callable/signature：唯一 callable 合同为：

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

  `details` 与 `day_ids_by_date` 都是无 default 的 normal positional-or-keyword parameters；三个 Place parameters 都是 required、无 default 的 keyword-only parameters。合法调用不得省略任何 Place slot，即使值为 `None`。Callable 不接收 `event_id`、subtype、category、Trip/Day/Place objects、common Event、TripEvent row/envelope、existing itinerary、`TimeMode` argument、position/version 或 persistence context。
- 决策 — exact details domain/error gate：`details` 继承 D-040 的 closed exact-13 runtime domain：`FlightDetails`、`TrainDetails`、`FerryDetails`、`LodgingDetails`、`AttractionDetails`、`CheckInSpotDetails`、`ExperienceDetails`、`BreakfastDetails`、`LunchDetails`、`DinnerDetails`、`CafeDetails`、`OtherDiningDetails`、`OtherDetails`。任一 subclass、foreign `BaseModel`、raw mapping/dict/JSON/kind token 或其他 runtime object必须先于任何 branch-field access以 `TypeError` 拒绝；不得让它退化为 `AttributeError`、`KeyError`、coercion 或 duck-dispatch。通过 `model_construct`、事后 mutation或 monkeypatch 形成的 malformed exact-class object仍不属于 normally validated input guarantee；本决策只另行冻结下述 lodging defensive chronology path。
- 决策 — composition/title ownership：06 不接收 `EventCategory`、`EventSubtype`、`CommonEventCreate`、`CommonEventPersisted`、TripEvent row 或 common+details envelope，因此不验证 `details.kind == Event.subtype`、category/subtype compatibility或derive/consume/persist title。Canonical title derivation属于composition/service layer，不属于projection engine、repository/persistence或reconciliation。07B composition/service是create path唯一title derivation owner，并严格按以下顺序完成：验证category/subtype/details composition；resolve并验证Trip/required Days/non-null Place references；使用既有server-side canonical title rule派生并finalize title；把validated pure arguments交给06；返回或handoff title已finalized的fully composed canonical create result。07C只消费该result并逐值持久化其中already-derived title，不得derive、rederive、normalize、guess或modify title。Future update composition/service复用同一canonical title rule；future persistence/reconciliation仍不得成为derivation owner，但本决策不提前冻结update callable或module。Current Place是全局可复用资源且schema没有`trip_id` ownership，因此现行Trip-applicability check除存在性与relation适用性外没有第二个Place-belongs-to-Trip predicate；06和07B都不得发明该规则。未来若active schema/product增加Trip-scope Place policy，其验证仍只由07B拥有。
- 决策 — Day boundary：`day_ids_by_date` 是调用方已经验证的目标 Trip local `date → Day UUID` mapping。06 不查询、创建或修改 Day。每个将生成 descriptor 的 anchor date 都必须存在；single missing Day、cross-day transport 的 departure 或 arrival missing、lodging 的 check-in 或 check-out missing 均立即 `ValueError`，且不返回 partial tuple。Mapping可以包含该Trip的其他非anchor Days，06忽略它们，不要求key set恰好等于本Event anchors。Error message non-normative。07B 正常应在调用前保证完整 mapping，06 保留此 pure defensive gate。
- 决策 — Place boundary：三个 relation input 只接受 already-resolved `UUID | None` domain values，不接收 Place object、collection、provider metadata 或 draft。Non-null UUID 的存在性与适用 service relation由07B调用前验证；`None` 永远不是06 error，descriptor `place_id` 保持 `None`。每个branch只读取本文指定slot，其他已传入但不适用于该descriptor的slot不改变结果；不得在 primary/origin/destination 之间 fallback、互换、按名称猜测或查询替代 Place。
- 决策 — TimeMode ownership：06 对 input Event 使用 `app.models.events.derive_time_mode(details)` 作为唯一 `TimeMode` source；所有由同一 Event 产生的 descriptors携带同一个 derived value。不得复制 D-040 truth table、接收 caller mode或发布等价 derivation；不冻结内部调用次数，只冻结 single source of truth。
- 决策 — transport same-day：适用于 exact Flight/Train/Ferry，criterion 只比较 endpoint local calendar dates `departure_date == arrival_date`，不做 UTC 或 timezone-normalized date比较。输出恰好一个 `single`：Day 使用 `day_ids_by_date[departure_date]`，`planned_start=departure_time`，`planned_end=None`，`place_id=origin_place_id`，`time_mode` 为 derived mode。Arrival time不进入 projection planned fields。
- 决策 — transport cross-day：对 D-038 validated input 的 `arrival_date > departure_date` 输出恰好两个 descriptors，顺序为 departure、arrival。Departure 使用 departure Day、`departure_time`、`planned_end=None`、`origin_place_id`；arrival 使用 arrival Day、`arrival_time`、`planned_end=None`、`destination_place_id`；两者使用相同 derived mode。不得使用 UTC dates、swap places或派生 end。
- 决策 — transport chronology boundary：D-038/05B validation 继续唯一拥有 date ordering、IANA validation、DST gap/overlap与 absolute-instant chronology。06不实现第二套 `ZoneInfo` resolver，也不重复 timezone/instant validation；normally validated transport只可能进入上述 same-day或cross-day分支。旧06计划中把 details validation failures与preview warning混入engine的措辞由本决策 narrow-supersede；07B必须通过正常 EventDetails validation阻止非法 transport进入06。
- 决策 — lodging：任何 validated Lodging 始终输出两个 descriptors，顺序 `check_in, check_out`，同日也不合并。Check-in 使用 check-in Day、`check_in_time`、`planned_end=None`、`primary_place_id`；check-out 使用 check-out Day、`check_out_time`、`planned_end=None`、同一个 `primary_place_id`；两者使用相同 derived mode。
- 决策 — lodging defensive chronology：即使正常 D-038 validation 已保证合法，06 仍再次以同一 local wall-clock规则防御性确认 check-out严格晚于check-in：checkout date earlier、same-day equal或same-day earlier都 `ValueError`，cross-date later合法。不得引入 timezone/DST/instant/duration逻辑；message non-normative。Focused test可以用明确标注的 malformed-domain construction仅攻击此 defensive contract。
- 决策 — activity/dining/other：Attraction/CheckInSpot/Experience 各输出一个 `single`，Day=`details.date`、`planned_start=details.arrival_time`、place=`primary_place_id`；Breakfast/Lunch/Dinner/Cafe/OtherDining 使用相同 mapping；Other 输出一个 `single`，Day=`details.date`、`planned_start=details.time`、place=`primary_place_id`。这些 descriptors 全部 `planned_end=None`并携带 derived mode；对应 time 为 `None`时 `planned_start=None`。
- 决策 — global planned-end/duration/cross-midnight：M2.5-06 产生的所有 Event-backed descriptors 的 `planned_end` 无条件为 `None`。`duration_minutes` 不进入 descriptor，不计算 end、不改变 Day、不增加 projection、不产生 warning/error。`23:30:00 + 180`或任意 D-039合法的大正数都不 rollover、reject、truncate或wrap；输出仍是原 local `planned_start`与空end。Canonical duration、arrival与check-out facts只留在Event details。
- 决策 — local wall-clock：所有 `planned_start` 原样使用对应 details 的 validated local `LocalTime`；06不UTC normalize、timezone convert或猜timezone。
- 决策 — warning ownership/no result wrapper：06只返回 descriptor tuple，不返回 structured warning。D-023/Product Spec要求的“任一 endpoint timezone缺失时，projection preview显示时间顺序未验证”保持有效，并明确由07B preview/service在validated details上生成与返回；它不是 `ProjectionDescriptor` 字段。两timezone都存在时的 chronology accept/reject继续来自D-038 validation。M5 reconciliation warning/conflict也不属于06。不得为warning新增 `ProjectionPlan` wrapper、Either/result object或partial plan。
- 决策 — normative error model：unsupported/noncanonical details为 `TypeError`；任一required anchor Day缺失为 `ValueError`；mandated lodging defensive chronology failure为 `ValueError`；messages均non-normative。Success只返回complete tuple，failure只抛exception，不返回error object或partial descriptors。Subtype/details mismatch、dangling Place、Trip existence、provider failure、DB/position/version conflict分别由07B、07C或08A拥有，不属于06。
- 决策 — identity/order/reconciliation ownership：06 descriptor不含`id`或`event_id`。Initial create由07C为新的`ItineraryItem`分配item/projection UUID、关联event_id并完成initial persistence/position/order assignment；08A拥有existing same-role ID reuse、single↔departure mapping、pair→single、lodging identity retention、新role ID分配、reconciliation、stable compaction与version/conflict行为。06不做tail append、position、`order_version`、zero-write或legacy inference/backfill/rewrite/delete。
- 决策 — purity/mutation boundary：`derive_projection_plan` deterministic且side-effect-free；不得修改`details`、`day_ids_by_date`、Place UUID inputs或global state，不得访问DB、filesystem、network、provider、timezone source或repository。Populated details调用前后canonical dump相同，mapping调用前后相等；重复调用得到equal output。Tuple和descriptor都immutable。
- 决策 — exact implementation/test files：06 implementation/review phase只允许新增`backend/app/event_projections.py`与`backend/tests/unit/test_event_projection_plan.py`，不得修改其他production/tests/docs/migrations/frontend/dependencies/locks或创建0005。Focused suite必须锁public import、exact signature、dataclass fields/types/frozen+slots、tuple output/order、test-owned 13-class mapping、Day/Place/TimeMode/duration/closed-domain/purity/error gates；expected mapping不得从production registry、private helper或reflection生成。
- 决策 — review exclusions：formal review/static gate必须确认06 diff不含SQLite/repository、`ItineraryItem` creation、UUID allocation、`event_id`、position、`order_version`、reconciliation、provider、HTTP/API、composition/title或duplicated TimeMode rules。Review可以允许private implementation detail，但不得放宽observable contract。
- 决策 — implementation/closeout lifecycle：从06 implementation、targeted tests、formal adversarial review、finding fixes、narrow re-review直到full `./scripts/verify.sh` PASS，working-tree milestone scope恰好只有上述production/test两文件，`docs/STATUS.md`保持未修改。只有formal review P0/P1/P2=0且full verify PASS后，才进入mandatory STATUS-only closeout并只新增`docs/STATUS.md`变更。Final successful06 commit expected scope恰好为`backend/app/event_projections.py`、`backend/tests/unit/test_event_projection_plan.py`与`docs/STATUS.md`；其他docs不得在closeout修改。若contract需要改变，STOP并另开docs checkpoint。
- Supersession：本决策只 narrow-supersede此前06材料中允许 equivalent module、Event/common envelope input、warning/error result、duplicated transport resolver、ItineraryItem/ID/order/reconciliation ownership或不唯一output shape的措辞，并把D-037“future Event service derives title”的generic wording在create path进一步唯一分层为07B composition derive、07C persistence consume-and-persist。D-015/D-016/D-023/D-024/D-025/D-033与D-038/D-039/D-040的canonical Event、legacy、product projection、placement、reconciliation和validated details/TimeMode contracts继续有效，并按本文明确的06/07B/07C/08A ownership分层解释。
- 原因：让新的06 implementation session只需实现一个closed-domain纯函数与immutable descriptors，不需要再选择module、DTO、warning wrapper、composition层、DB模型、identity或ordering架构。
- 已拒绝方案：`backend/app/events/projections.py`或“equivalent module”；接收Common Event/TripEvent row/subtype/category/objects；返回list、ItineraryItem、DB rows、warning/error wrapper；把duration变成planned end；missing Place fallback或error；由06查Day/Place、分配UUID/position、修改order version或执行reconciliation；复制D-040 mode表或D-038 timezone resolver。
- 未来重新考虑条件：projection descriptor需要新增业务字段/role、preview必须把pure warnings与descriptors作为不可分割的domain result、或details schema发生明确versioned evolution时，必须先独立修订Product Spec、D-041、M2.5 plan与durable tests；不得在06 implementation中临时扩大surface。
