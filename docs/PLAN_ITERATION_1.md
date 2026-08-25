# TripTrack Iteration 1 实施计划

## 文档信息

- 状态：执行中；M0、M1、M2 与 M2.5 planning/review gate 已冻结，M2.5-02、03、04A、04B、05A、pre-05B contract repair、05B、pre-05C contract repair、05C、pre-05D contract repair 与05D均已完成并提交；05D冻结于`29daccbf76f6297d23cc219e8cbf0ff09a9b6bc2 feat: derive event time mode`。首次06 audit已正确STOP，当前为pre-06 docs-only contract repair，06 implementation与07均未开始
- 对应需求源：`docs/PRODUCT_SPEC.md` 1.1
- 日期：2026-08-25
- 当前阶段：M2.5 authoritative Git baseline为`29daccbf76f6297d23cc219e8cbf0ff09a9b6bc2`，local HEAD与`origin/iteration-1`一致、divergence`0/0`；05D COMPLETE/committed/pushed。首次06 Frozen Contract Audit因module/callable/input/output/mapping/ownership/error/test/lifecycle ambiguity得到`Ready to implement — NO`并零文件变化，当前只进行pre-06 docs-only contract repair；06 implementation **NOT STARTED**，07 **NOT STARTED**，M3尚未开始
- 适用范围：Iteration 1

## 范围摘要

Iteration 1 交付一个部署在 Google Cloud VM、仅经 Tailscale 私网访问的单用户手机端旅行行程执行器。核心闭环是：

打开今日行程 → 通过 category-first 手工表单创建结构化 TripEvent → 在每日时间线查看单日或多日 projection → 使用 AMap 选择地点或手工兜底 → 插入、排序或按业务规则跨日期调整 → 标记完成或跳过 → 从备选池加入地点 → 添加每日备注 → 查看简单计划地图 → 刷新页面或重启后端后数据仍然存在。

技术边界固定为 React + TypeScript + Vite、FastAPI、SQLite、npm、uv、单个 Uvicorn worker及 FastAPI 同源提供 production build。不设计账号系统，不使用 Docker。

## 成功定义

- P0 现场流程在 360px、390px、430px 手机宽度均可操作，下一站、固定交通时间和导航入口清楚可见。
- 所有成功写入均持久化；刷新页面和重启后端后，行程、顺序、状态及适用的备注不回退。
- 写入失败显示明确错误和重试入口，并保留尚未成功保存的输入。
- 插入、删除、排序、跨日期移动及备选转换为事务性操作，不产生部分写入、重复项目或不连续顺序。
- 删除 `ItineraryItem` 不删除其引用的 `Place`。
- 地图只是文本行程的增强层；高德地图不可用时，文本查看和编辑仍然可用。
- 完整 JSON 可以导出，并能导入空的隔离数据库后恢复一致数据；非空数据库拒绝导入。
- 完整 Iteration 1 的自动验证、真实手机检查、production smoke、后端重启和备份恢复均有实际记录，且没有 P0/P1 Bug。

## P0 最小发布路径

`M0 → M1 → M2 → M2.5 → M3 → M4 → M5 → M6 → M11（P0 种子子集）→ M12（P0 发布检查）`

这条路径是可提前部署的 P0 检查点，不代表完整 Iteration 1 已完成。M7—M10 完成后，必须重新执行 M11 的完整种子验收和 M12 的完整发布验收，才可声明 Iteration 1 Done。

M11 的 P0 种子子集只包含当时已有模型可表达的 Trip、Day、Place 和主行程项。大理古城等备选内容必须保留在原始输入中，待 M9 完成后由同一幂等导入流程补入；不得为了满足 P0 路径而提前创建 `AlternativeItem` 基础设施。

## 完整 Iteration 1 定义

完整 Iteration 1 必须完成 M0、M1、M2、M2.5 及 M3—M12 的全部范围，包括 M2.5 TripEvent/Place provider 基础、M7 地点库与复制、M8 每日备注、M9 备选池、M10 简单地图、M11 完整云南数据以及 M12 完整发布门槛。P1 功能不得削弱 P0 稳定性，也不得用未完成的 P1 功能冒充 Iteration 1 Done。

## 全局实施约束

### 数据与事务不变量

- `Place` 与 `ItineraryItem` 分离；`ItineraryItem.place_id` 可为空，删除行程实例不得级联删除 `Place`。
- M2.5 起 `TripEvent` 是结构化事项的 canonical entity，Event-backed `ItineraryItem` 只是 daily projection；legacy item 保持 `event_id=NULL`，不自动转换。
- Event-backed projection 的业务详情只能通过 Event API 修改；legacy item API 不得单独编辑或删除 projection。
- 每日主行程位置使用从 0 开始的连续整数；界面编号从 1 开始派生。数据库对 `(day_id, position)` 建唯一约束。
- `Day` 保存 `order_version`。创建、删除、插入、排序和移动成功后，在同一事务中规范化受影响日期的位置并递增版本。
- 排序写入提交完整项目 ID 序列和客户端看到的 `order_version`。服务器验证成员集合完全一致；旧版本或缺失、重复、额外 ID 返回结构化 `409`，不写入任何内容。
- 重排时先使用不会碰撞的临时位置，再写入 `0..n-1`；任何步骤失败均回滚。
- M2.5 的同 subtype日期变化由08A full-replacement Event update按survivor相对顺序稳定压缩、incoming/new projection尾部追加的reconciliation处理；replacement state 使用独立 `expected_version` concurrency precondition，不把 persisted `version` 当作可写字段。M4上线后，任何改变projection Day mapping或role set的修改统一走专用Event schedule mutation。M4只继承M2.5的stable identity/role/state-safety，不继承tail placement，最终位置只能来自经验证的`projection_targets`。Legacy item及符合资格的single Event simple move也由M4业务API处理；任何路径都不得用 generic non-schedule update request 旁路版本校验，也不得先删后异步创建。
- Event 创建成功后 category/subtype 不可变；编辑只修改同一 subtype 的业务字段。需要改变类型时创建新 Event，并在明确确认后删除旧 Event，不得由 update 隐式 delete+create。
- 新建实体使用客户端一次生成并在重试时复用的 UUID。Event create 还保存不可变、带版本的原始规范化请求 fingerprint；相同 UUID、相同历史版本原始请求即使在 Event 后续编辑后也返回当前 canonical Event，不同请求返回冲突。Create-contract v1/v2/v3/v4 的稳定边界以 `PRODUCT_SPEC.md` 为事实源；每个 Event 永远保留创建时的版本和 digest，后续 edit、move、status 或升级不得重算。Existing UUID 必须先 minimal parse/lookup，再按 stored version 使用历史 decoder，不能先用当前 DTO 拒绝旧重放。
- SQLite 启用 `foreign_keys`、WAL 和有限 `busy_timeout`；数据库忙超过有限等待后返回可重试错误，不做无限重试。
- 自动测试必须使用临时目录中的文件型 SQLite 数据库。测试启动时若解析出的路径等于仓库生产路径 `data/travel.db`，立即失败。
- 地图标记和折线从单日 API 返回的最新有序行程及其 canonical Event 的显式 Place relations 派生，不保存路线 Segment 表，也不维护第二份路线顺序或从 `details_json` 猜地点。AMap geometry 只接受合法 `gcj02` 坐标；unknown、wgs84、缺失体系或非法坐标不得静默渲染或转换。

### API 与错误不变量

- 所有后端接口使用 `/api` 前缀，输入由 Pydantic 验证。
- 统一错误格式为包含稳定错误码、用户可读消息、可选字段详情和 `retryable` 标记的对象；具体 HTTP 状态码保持语义正确。
- mutation 响应返回服务器最终保存的资源；涉及顺序时同时返回受影响日期的权威顺序和新 `order_version`。
- 前端仅在服务器确认后显示保存成功；pending 时禁用同一操作，但后端仍独立处理重放、冲突和事务失败。
- API 或地图失败不得清空未保存的表单状态。冲突响应要求重新加载最新顺序后由用户重试，不静默覆盖。

### 简化原则

- 后端优先使用 Python 标准库 `sqlite3` 和少量直接数据访问函数；不引入 ORM、repository/service 通用分层、依赖注入容器或事件总线。
- 最小迁移机制使用按版本排序的前向 SQL 迁移和一张迁移版本表；不建设通用迁移平台，不承诺自动向下迁移。
- 前端只使用当前页面需要的组件状态和轻量请求封装；不引入全局状态管理框架、通用表单引擎或设计系统。
- 不引入 Redis、任务队列、后台 worker、监控平台、微服务、Docker 或多用户基础设施。
- 所有里程碑以单个 Codex 执行循环可实现和验证为约束；一旦当前里程碑验证失败，停止扩展并修复。

## M0：最小脚手架与验证基线

**状态**：已完成并冻结于 `f3fa5e7`。

1. **目标**：建立无业务功能的最小前后端运行、测试和 production 同源服务基线，使后续里程碑有统一验证入口。
2. **P0 / P1**：P0。
3. **前置依赖**：已评审的本计划、Python 3.13、uv、Node.js 与 npm；如环境缺少工具，先汇报并取得安装授权。
4. **范围内功能**：创建 React + TypeScript + Vite 和 FastAPI 最小项目；`GET /api/health`；独立测试数据库配置入口；前端 lint、typecheck、非 watch test、build；后端 pytest 和 API 测试；根级验证脚本；`.gitignore`、`.env.example`；FastAPI 提供前端构建及前端路由回退的 smoke test。
5. **明确不做**：任何业务模型、业务 API、业务页面、真实高德 Key、部署配置变更、Docker、ORM、repository/service 分层、全局状态框架、任务队列、Redis、监控和多用户设施。
6. **预计修改模块或目录**：`frontend/`、`backend/`、`scripts/verify.sh`、根目录 `.gitignore` 和 `.env.example`；不写生产 `data/` 内容。
7. **数据库变化**：不创建业务表；测试配置只能解析到临时数据库，健康检查不得创建或暴露生产数据。
8. **API 变化**：新增 `GET /api/health`，只返回最小健康状态和非敏感版本信息；未知 `/api/*` 不得被前端路由回退吞掉。
9. **前端变化**：仅有最小应用壳和非业务占位页；production 构建可由 FastAPI 同源返回，客户端路由刷新返回入口 HTML。
10. **自动测试**：健康检查 200 与无敏感字段；API 404 边界；前端最小渲染；production 静态资源返回；客户端路由回退；测试数据库路径防误用。
11. **手工测试**：分别启动前后端开发服务；打开占位页；请求健康检查；构建后仅启动 FastAPI，打开根路径和一个客户端子路径；确认 `/api/not-found` 仍为 API 404。
12. **验证命令**：M0 必须建立并实际运行 `cd frontend && npm run lint`、`npm run typecheck`、`npm run test`、`npm run build`、`cd backend && uv run pytest` 和仓库根目录 `./scripts/verify.sh`。后续里程碑统一引用这些命令。
13. **验收标准**：上述六个命令均以退出码 0 结束；健康检查和静态 smoke 自动断言通过；production 模式刷新客户端子路径不是 404；`git diff` 不含业务实体或页面。
14. **风险**：一次引入过多测试或 UI 工具导致依赖膨胀；开发与 production 路由行为不一致；测试默认落到生产数据库。
15. **时间不足时的降级方案**：只保留 Vite/TypeScript、FastAPI、必要 lint/test/build 和单一验证脚本；不增加覆盖率平台、端到端浏览器框架或样式库。健康检查、测试隔离和同源 smoke 不可降级。
16. **回滚方式**：撤销 M0 单独提交；删除可再生成的构建与缓存目录，不触碰 `data/`；恢复前确认无用户文件。
17. **推荐 Git commit 边界**：一个提交，仅包含脚手架、最小测试、验证脚本和环境示例；建议消息 `chore: establish minimal application and verification baseline`。

## M1：核心持久化与基础读取 API

**状态**：已完成并冻结于 `1a53328`。

1. **目标**：以最小数据层建立 Trip、Day、Place、ItineraryItem 的可靠持久化、迁移和只读 API，为 M2 纵向页面提供真实数据。
2. **P0 / P1**：P0。
3. **前置依赖**：M0 完成且全部统一验证命令通过。
4. **范围内功能**：核心四实体；最小前向迁移执行器；连接初始化；Pydantic 输入输出模型；统一错误对象；当前旅行、日期列表和单日行程读取。
5. **明确不做**：DayNote、AlternativeItem、路线 Segment、状态操作 UI、写入 CRUD、通用 repository/service、ORM、多旅行管理页面和多用户字段。
6. **预计修改模块或目录**：`backend/app/db/`、`backend/app/models/`、`backend/app/api/`、`backend/migrations/`、`backend/tests/`，以及前端共享 API 类型的最小定义。
7. **数据库变化**：新增迁移版本表及 `trips`、`days`、`places`、`itinerary_items`。同一 Trip 日期唯一；`places` 与项目为受保护外键关系；项目允许空 `place_id`；`(day_id, position)` 唯一；Day 含 `order_version`。迁移在事务中前向执行，重复启动不重复应用。
8. **API 变化**：新增当前旅行读取、旅行日期列表、单日详情和行程项详情读取接口；单日响应按 position 排序并携带 `order_version`。错误统一为结构化 404/422/500。
9. **前端变化**：只增加与读取 API 一一对应的 TypeScript 类型和请求函数，不增加业务页面。
10. **自动测试**：从空临时数据库迁移到最新版本；重复迁移无变化；外键开启；WAL 和 busy timeout 配置；日期唯一、位置唯一、Place 删除受引用保护；无地点任务可读取；测试路径指向临时目录；读取 API 排序及错误格式。
11. **手工测试**：在临时数据库运行迁移两次；使用测试夹具请求日期列表和单日详情；关闭并重启后端后再次读取相同数据；检查生产数据库未被创建或修改。
12. **验证命令**：`cd backend && uv run pytest tests/unit/test_migrations.py tests/unit/test_database.py tests/api/test_days_read.py`，随后运行 `./scripts/verify.sh`。
13. **验收标准**：目标测试命令和统一验证退出码均为 0；重启前后 API JSON 相同；外键违规与重复 position 被数据库拒绝；仓库生产数据库路径没有测试写入。
14. **风险**：先建立全部未来模型会推迟页面；SQLite 连接初始化不一致；迁移失败留下半套表。
15. **时间不足时的降级方案**：仅保留四个核心实体和读取接口；不增加查询抽象、分页框架或通用筛选。迁移、外键、WAL、busy timeout 和测试隔离不可降级。
16. **回滚方式**：开发和测试库可删除后由旧迁移重建；对任何已有用户库只允许恢复执行前备份，不编写破坏性 down migration。
17. **推荐 Git commit 边界**：一个提交，仅包含核心 schema、迁移、读取 API 和对应测试；建议消息 `feat: add core itinerary persistence and read APIs`。

## M2：今日时间线 CRUD 纵向闭环

**状态**：已完成并冻结于 `e6d2107`。

1. **目标**：交付第一个可在手机上创建、读取、编辑、确认删除并持久化的今日行程闭环。
2. **P0 / P1**：P0。
3. **前置依赖**：M1 完成；测试夹具至少有一个 Trip、Day 和经核实或明确待复核的 Place。
4. **范围内功能**：今日页面、最小日期切换、完成进度占位计算、第一条 `planned` 项作为下一站、固定时间突出、单日时间线、末尾创建、编辑、二次确认删除、有地点和无地点任务、基础高德外部导航、保存状态与手机基础布局。
5. **明确不做**：任意位置插入、拖动、跨日期移动、复制、每日备注、备选池、地图、软删除、回收站和完整地点库。
6. **预计修改模块或目录**：行程项写入 API 与数据库函数、`frontend/src/features/today/`、共享表单和保存状态组件、对应前后端测试。
7. **数据库变化**：不新增表；创建和删除在事务中重排当天 position 并递增 `order_version`。删除项目的 SQL 只作用于 `itinerary_items`，Place 外键采用限制删除而非从子项级联父项。
8. **API 变化**：新增单日末尾创建、项目编辑、项目删除接口。创建请求使用可重试 UUID；mutation 返回权威单日顺序和版本。无精确或未经核实坐标时，API 明确返回不可导航状态。
9. **前端变化**：默认选择日历当天；旅行范围外则显示明确空态并提供第一个旅行日入口。表单显示 pending/success/failure；失败保留字段并提供重试。删除必须二次确认。导航按钮仅对人工核实坐标启用。
10. **自动测试**：CRUD 与重启持久化；删除项目后 Place 仍存在；无地点任务；非法时间和必填字段；重复创建 UUID；重复点击状态；保存 500/断网时保留表单；无坐标隐藏或禁用导航；固定交通时间和下一站渲染。
11. **手工测试**：在 390px 创建有地点项目和退房任务；编辑标题与固定时间；模拟保存失败后重试；确认删除并检查 Place；刷新页面和重启后端；点击已核实地点的高德导航。
12. **验证命令**：`cd backend && uv run pytest tests/api/test_itinerary_crud.py tests/integration/test_persistence.py`；`cd frontend && npm run test -- today`；随后运行 `./scripts/verify.sh`。
13. **验收标准**：目标测试与统一验证退出码为 0；手工步骤逐项记录实际结果；失败请求后数据库无部分记录、表单值仍在；删除后按 Place ID 查询仍返回原地点；刷新和后端重启后数据一致。
14. **风险**：把全部页面导航或设计系统塞入首个闭环；高德链接依赖未经核实坐标；乐观 UI 假装保存成功。
15. **时间不足时的降级方案**：页面只做今日和最小日期切换，不建设完整“全部行程”视觉；样式保持基础。关键 CRUD、固定时间、下一站、导航、持久化和保存失败重试不可降级。
16. **回滚方式**：撤销 M2 提交；M1 schema 保持可用。若 M2 写入测试数据，只从隔离测试库清理，不操作生产库。
17. **推荐 Git commit 边界**：实际已提交为 `e6d2107 feat: complete and harden M2 Today itinerary CRUD`。

## M2.5：Manual-first TripEvent 与 AMap Place

1. **目标**：在不开始 M3 排序能力的前提下，引入 manual-first `TripEvent`、daily projections、category/subtype wizard、后端推导的兼容 `time_mode`，以及 AMap 地点搜索、选择、Place 创建或复用和 manual fallback。
2. **状态**：planning/review gate已通过并冻结；唯一详细可执行计划为`docs/PLAN_M2_5.md`。M2.5-01已冻结于`81abb9f`，02、03、04A、04B、05A、pre-05B contract repair、05B、pre-05C contract repair、05C、pre-05D contract repair与05D均已完成并分别提交；05D冻结于`29daccbf76f6297d23cc219e8cbf0ff09a9b6bc2`。首次06 audit已STOP且零文件变化，当前只进行pre-06 docs-only contract repair；D-041、detailed plan与TEST_PLAN将冻结pure plan boundary。该repair通过formal adversarial review、由用户提交且新session回到clean baseline后，下一代码单元只能是06；不得合并或提前开始07。
3. **前置依赖**：M2 冻结；`0001_core_schema.sql`、M1/M2 API 和 legacy item 合同保持兼容。
4. **范围内功能**：全部 category/subtype 的手工创建、编辑和删除；Event 原子管理一个或多个 projection；同日/跨日 transport 与 lodging 投影；Place provider metadata；AMap 与 manual；legacy/Event 共存；移动端投影 review 和 Today 集成。
5. **明确不做**：Flight/Train/Ferry 自动识别、transport provider adapter 或 lookup API、fake provider infrastructure、管理员 Dashboard、Google 请求、任意位置插入、排序、拖动、手工跨日期移动、地图、每日备注和备选池。
6. **顺序边界**：M2.5 新 projection 只追加到受影响 Day 尾部。每个受影响 Day 在同一 Event mutation 中至多递增一次 `order_version`；任意插入与完整排序从 M3 开始。
7. **执行规则**：只执行 `PLAN_M2_5.md` 中一个最小微里程碑或带字母子里程碑；定向测试、同 session review 修复和完整 verify 通过后，由用户提交，再在新 session 开始下一单元。

## M3：同日插入与排序

1. **目标**：对同一 Day 时间线中的 legacy item 与 Event projection 实现任意插入、可靠重排和删除后连续顺序，并提供触摸拖动的无障碍备用操作。
2. **P0 / P1**：P0。
3. **前置依赖**：M2.5 按当前需求源完整完成，legacy/Event 混合时间线、Day `order_version` 和 Event mutation 已稳定。Configured AMap 12F 若因外部条件 blocked/not passed，不能只凭 STATUS/ROADMAP 的 deferred 记录满足本前置条件；只有另行批准并提交正式 requirements-source revision 后，才可按新范围重新判断 M2.5 completion。
4. **范围内功能**：在任意相邻项之间插入；同时重排 legacy item 与 Event projection；为 legacy、single Event、lodging check-in/check-out 和跨日 transport departure/arrival 的新建提供目标位置；Event create-contract/fingerprint v4；历史 v1/v2/v3 create replay；触摸拖动；始终可见或可聚焦的上移/下移按钮；完整顺序提交；刷新持久化；删除中间项后规范化。
5. **明确不做**：通过排序修改 canonical Event details、单独修改 projection role/day、跨日期移动、路线 Segment、局部道路路线重算、自动最优排序、仅 hover 出现的操作。
6. **预计修改模块或目录**：排序事务函数、插入与 reorder API、时间线排序控件、拖动适配层、前后端排序测试。
7. **数据库变化**：不新增业务表；排序只修改 `itinerary_items.position`，不得写 `trip_events` 详情。所有受影响位置在同一事务内使用碰撞安全的两阶段更新后归一为 `0..n-1`，成功后每个受影响 Day 至多递增一次 `order_version`。Multi-role Event create 的 Event、全部 projections、所有 Day versions 和 positions 必须原子验证及写入。
8. **API 变化**：legacy 创建接受目标 position。对于不存在的 Event UUID，Event create/insert 使用 create-contract/fingerprint v4，并强制接受 `day_versions` 和 `projection_targets`：每个受影响 day_id 恰有一个 expected order version；服务端先由 canonical Event 重新计算 projections，每个生成的 `event_role` 必须恰有一个 `{day_id, target_position}`，不得缺失、额外或指向错误 Day。同日 lodging 的 check-in 必须在 check-out 前。同一 Day 的位置必须合法且无歧义；任一版本、role 或 position 冲突返回 409 且零写入；targets 是 v4 fingerprint payload 的一部分。对于已存在 Event UUID，handler 必须先做 minimal UUID parse、lookup stored fingerprint version，再按历史 v1/v2/v3/v4 decoder 校验；不得先运行 v4 required-field validation，旧 Event 的 fingerprint/version 永不迁移。新增 reorder 接口仍输入完整 projection/item ID 序列和 expected `order_version`；Event 内容只通过 Event API 编辑。完整序列还必须验证：同一 Day 同一 lodging Event 的 `check_in` index 小于 `check_out` index；中间可有无关 item，反转返回 `semantic_order_conflict` 且不得自动交换。
9. **前端变化**：每个可排序项提供插入入口、拖动手柄、上移和下移；移动到边界时禁用对应按钮；pending 期间锁定本日排序；失败恢复服务器顺序并保留可重试提示。
10. **自动测试**：`A→B→C` 插入 X 得到 `A→X→B→C`；删除 B 得到 `A→C`；将 C 调到 A 与 B 之间得到 `A→C→B`；混合 legacy/Event projection 排序；跨日 transport 在两个 Day 使用不同目标位置；跨日 lodging 目标位置；同日 lodging 两个 role 的合法创建顺序。Full-sequence reorder 中合法 `check_in < check_out` 接受，二者间可有无关 item；反转返回 `semantic_order_conflict`，positions/order_version 零变化；member set仍须完全一致，stale version 按既有版本冲突优先级处理。任一 Day version 冲突时全部回滚；缺失/额外 role、错误 Day 和非法位置零写入；新 UUID v4 相同 targets 重放、不同 targets 冲突，缺少 day_versions 或 projection_targets 拒绝。升级回归分别创建 M2.5 v1/v2/v3 Event，再在 M3 延迟提交原始历史 body：正确请求均返回当前 Event，修改后的历史 payload 均 mismatch；历史 stored fingerprint/version 不变。排序后 Event details 与 role 不变；空日、首尾插入、单项、重复 ID、缺失 ID、旧版本、事务失败、刷新持久化。
11. **手工测试**：在 360px、390px、430px 分别用拖动和按钮重排三个项目；在理想邦和文笔村之间插入测试咖啡店；刷新；确认删除测试项并核对原地点仍存在。
12. **验证命令**：`cd backend && uv run pytest tests/unit/test_ordering.py tests/api/test_itinerary_ordering.py`；`cd frontend && npm run test -- ordering`；随后运行 `./scripts/verify.sh`。
13. **验收标准**：每个自动场景明确断言 UI/API/数据库序列及连续 position；v4 new-create 与 v1/v2/v3 historical replay 都通过；同日 lodging 非法反转逐字段零写入；命令退出码为 0；手工拖动和按钮路径均有记录；刷新后顺序不回退；地图相关断言明确留到 M10。
14. **风险**：SQLite 唯一约束在中间更新时碰撞；同日 multi-role targets 含糊或漏 role；跨 Day 版本只校验一部分；触摸拖动在 Safari 不可靠；旧页面覆盖新顺序。
15. **时间不足时的降级方案**：可降低拖动动画和视觉优化，但上移/下移必须保留。插入、连续排序、持久化和冲突拒绝不可降级。
16. **回滚方式**：撤销 M3 提交；M2 的末尾创建和 CRUD 仍可用。发生失败时从事务回滚，不用手工修补 position。
17. **推荐 Git commit 边界**：一个提交，仅包含同日插入、排序控件、事务和测试；建议消息 `feat: add deterministic itinerary insertion and reordering`。

## M4：跨日期移动与写入冲突保护

1. **目标**：可靠处理 legacy item 与 Event schedule 的跨日期业务操作，关闭 generic Event update 的顺序并发旁路，并集中明确 Day `order_version` 与 Event `version` 的冲突边界。
2. **P0 / P1**：P0。
3. **前置依赖**：M3 完成，单日顺序版本和完整序列校验已验证。
4. **范围内功能**：legacy item 的目标日期和位置选择；activity/dining/other 与 same-day transport 的 simple move；transport single↔pair、lodging 日期变化及其他 Day mapping 变化的 canonical Event schedule mutation；generic Event update 的 non-schedule 边界；源/目标及 old/new Day union 的单事务版本、成员、位置与 role 校验；重复请求、SQLite busy 和明确重试。
5. **明确不做**：单独移动 departure、arrival、check-in 或 check-out projection；让 full-replacement generic non-schedule update 隐式改变 Day mapping/role set；复制 Place、批量移动、自动类型转换、多用户实时协作、自动冲突合并、后台重试队列和分布式锁。
6. **预计修改模块或目录**：generic Event update guard、Event schedule mutation service/API、legacy/simple move API、日期/位置选择 UI、冲突提示和重试流程、并发及故障测试。
7. **数据库变化**：不新增业务实体。Legacy move 与 Event schedule mutation 都在单事务中验证 current membership、expected versions、目标 position、同 Trip 与日期语义。Event schedule mutation 先计算 old/new projection plans及 affected Day exact set，按 M2.5 冻结的 stable identity mapping确定retained/new projection IDs，但不继承M2.5 tail placement。经验证的`projection_targets`是resulting positions的唯一事实源；服务端按targets构造最终Day sequences并连续化。每个实际发生成员或顺序变化的 Day 各递增一次 `order_version`，未变化 Day 不增版。Event create fingerprint/version 与 Place 关系不得被 move/edit 重算或复制。
8. **API 变化**：legacy move 输入 item ID、目标 Day/position 及受影响 Day versions。M4 上线后，full-replacement generic Event update 只接受不会改变 projection Day mapping 或 role set 的 subtype identifying facts、notes、booking、price、reservation、same-Day time 等字段；client 不直接写 canonical title。任何 schedule-changing generic update request 返回 `event_schedule_mutation_required` 且零写入。专用 Event schedule mutation 输入 `expected_event_version`、old/new union 中每个受影响 Day 恰好一份 `expected_day_versions`、更新 schedule 字段及服务端计算要求的 `projection_targets`。服务端计算old/new plans和stable IDs，验证exact Day/version set、current membership、Trip，以及targets恰好覆盖全部resulting projections且每个Day/role/position合法，再按targets构造最终序列并验证semantic ordering；任一 conflict 返回结构化409且Event、projections、positions、Day versions全部不变。Retained ID跨Day不得被强制tail append；若用户选择目标非空Day的position 2，成功结果必须位于规范化后的position 2。尾部也必须显式提交相应target，不存在隐式fallback。任何 multi-role projection 的单独 move 仍返回 `event_managed`。
9. **前端变化**：simple move 只向 activity、dining、other 和 same-day transport 提供目标日期/位置选择，并把选定位置作为明确 target 提交；希望尾部时同样显式提交 tail target。Activity/dining/other 将 canonical date 设为目标 Day，时间和其他字段保持；same-day flight/train/ferry 必须把 departure_date 与 arrival_date 一起设为目标 Day，保留两端 local time、timezone、地点和其他字段，role 继续为 `single`。Cross-day transport、lodging 或 same-day→cross-day 使用完整 canonical Event schedule edit及全部 role targets，不显示单 projection move。提交期间禁用相同操作；409 时加载全部 affected Days 后重试。
10. **自动测试**：legacy move；single activity移动到非空Day中间并精确落在requested position，retained projection ID保持而position按target改变；activity、dining、other 各自 Day1→Day2；same-day flight/train/ferry Day1→Day2 时两端日期同时变为 Day2、local times和其他字段不变、role仍single，并可在目标非空Day中间保留stable ID后落在requested target；只改一端日期拒绝；same-day→cross-day 必须走完整 schedule mutation；cross-day transport/lodging simple move 与任一 multi-role projection 单独 move 均拒绝。完整lodging/transport schedule edit为每个resulting role提供明确target并逐项采用；M2.5 tail policy不得覆盖任何M4 target。Direct full-replacement generic update 把 activity date 从 Day1 改 Day2 返回 `event_schedule_mutation_required`，即使 Event version 当前也逐表零写入。覆盖Place数量不变、连续排序、重复请求、事务故障；Event version stale、source Day stale、target Day stale、另一 tab只重排任一 affected Day、stale/invalid numeric target position、source==target、缺失/额外 Day version或 role target均零写入；刷新和重启持久化。
11. **手工测试**：移动一个有 Place 的项目和一个无地点任务；刷新两天；模拟快速双击；打开两个浏览器页制造旧版本；模拟后端失败后重试。
12. **验证命令**：`cd backend && uv run pytest tests/unit/test_cross_day_move.py tests/api/test_move_conflicts.py tests/integration/test_move_atomicity.py`；`cd frontend && npm run test -- cross-day-move`；随后运行 `./scripts/verify.sh`。
13. **验收标准**：目标命令和统一验证退出码为 0；full-replacement generic update 不可绕过 schedule contract；故障注入或任一 Event/Day version conflict 后 Event、projection、源日和目标日均保持原值；成功移动后每个projection精确采用validated target，M2.5 tail placement不参与M4结果，Place ID、create fingerprint 与 Place 总数不变，每个实际变化 Day只增版一次；same-day transport simple move 始终整体平移两端日期并保持 single；手工结果有实际记录。
14. **风险**：generic update 与 schedule mutation 路由边界泄漏；跨多天重排产生中间碰撞；重试语义把已成功移动误当成新移动；SQLite 锁等待影响手机体验。
15. **时间不足时的降级方案**：目标位置 UI 可先用下拉列表，不做复杂拖入另一日期；跨日事务、冲突拒绝、重复请求防护和可重试错误不可降级。
16. **回滚方式**：撤销 M4 提交；数据 schema 不变，M3 同日能力继续可用。失败操作依赖事务自动回滚，不执行人工反向移动。
17. **推荐 Git commit 边界**：一个提交，包含跨日事务、冲突处理、UI 和测试；建议消息 `feat: add atomic cross-day itinerary moves`。

## M5：状态、评分与体验记录

1. **目标**：让用户在现场可靠记录 projection-level 的未开始、完成和跳过状态，以及受验证的评分与体验信息。
2. **P0 / P1**：P0。
3. **前置依赖**：M4 完成，行程项编辑、持久化和冲突错误模式已稳定。
4. **范围内功能**：legacy item 与 Event projection 的 `planned`、`completed`、`skipped`；1—5 整数评分；体验备注；可选实际停留时间；规定的跳过原因及“其他”说明；刷新和重启持久化。Booking reference、price、reservation 和结构化业务详情继续属于 `TripEvent`。在启用这些 projection-level 用户状态前，冻结 reconciliation 删除非默认状态时的结构化 warning/conflict 与显式重置确认 UX。
5. **明确不做**：更多状态、自动状态流转、位置触发、天气触发、图片体验记录、旅行总结或统计分析。
6. **预计修改模块或目录**：行程项状态模型与校验、状态 mutation API、今日页状态操作和表单、前后端状态测试。
7. **数据库变化**：使用或补充 ItineraryItem projection 的 status、rating、experience_note、actual_duration、skip_reason、skip_reason_detail 字段；不把这些现场执行状态复制进 Event details。增加枚举和评分约束的应用校验，适合数据库表达的约束同时落库。
8. **API 变化**：项目编辑或专用 status mutation 接受完整状态相关字段并返回保存后的项目；非法状态、评分、跳过原因返回结构化 422；重放相同状态写入不产生额外记录。任何 Event reconciliation 将删除带非默认 projection 状态的 projection 时默认拒绝，只有携带经用户显式确认的重置意图才可继续，且不得静默丢失数据。
9. **前端变化**：时间线提供完成、跳过和恢复未开始操作；根据状态显示对应输入；保存中锁定同一操作，失败保留填写内容并允许重试。
10. **自动测试**：三种状态；评分边界 1 和 5；0、6、非整数非法；所有跳过原因；“其他”说明；刷新和重启；API 500 后保留前端输入；重复提交；状态更改不影响顺序或 Place；role-set transition 将删除非默认状态时默认 conflict、显式确认时按冻结合同重置且无其他数据丢失。
11. **手工测试**：将测试景点一标记完成并评分、记录体验；将景点二标记跳过并填写原因；刷新并重启后端；制造一次保存失败后重试；恢复 planned。
12. **验证命令**：`cd backend && uv run pytest tests/unit/test_item_status.py tests/api/test_item_status.py tests/integration/test_status_persistence.py`；`cd frontend && npm run test -- item-status`；随后运行 `./scripts/verify.sh`。
13. **验收标准**：目标命令和统一验证退出码为 0；非法评分不改变原记录；手工场景刷新与重启后字段逐项一致；失败时没有虚假成功提示。
14. **风险**：状态切换时意外清空用户已经填写的体验内容；前后端枚举不一致；快速点击覆盖刚保存的值。
15. **时间不足时的降级方案**：体验表单保持普通字段，不做动画、统计或快捷评分。三种状态、评分校验、跳过原因、持久化和失败重试不可降级。
16. **回滚方式**：撤销 M5 提交；保留数据库列不会破坏 M4 读取，旧代码忽略新增字段。不得通过清空用户状态数据回滚。
17. **推荐 Git commit 边界**：一个提交，仅包含状态领域行为、UI 与测试；建议消息 `feat: record itinerary status and experience`。

## M6：安全 JSON 导出与恢复

1. **目标**：提供不会覆盖现有生产数据的完整 JSON 导出和空库恢复能力，形成 P0 数据逃生通道。
2. **P0 / P1**：P0。
3. **前置依赖**：M5 完成，核心 P0 schema 与状态字段稳定。
4. **范围内功能**：包含格式版本和导出元数据的 JSON；Trip、Day、provider-aware Place、TripEvent、projection、legacy item 及当时全部业务实体的 ID、引用、来源 metadata、顺序和状态导出；导入前全量结构与引用验证；空库单事务导入；源库与目标空测试库一致性比较；设置页最小入口。
5. **明确不做**：导入非空数据库、覆盖或合并生产数据、AI draft 导入、自动定时备份、云同步、增量备份、冲突合并和数据编辑器。任何 AMap API Key 或未来 credential 都不得进入旅行 JSON。
6. **预计修改模块或目录**：备份序列化与验证模块、导入导出 API、设置页最小备份区域、临时数据库集成测试。
7. **数据库变化**：不新增业务表；“空库”定义为迁移表存在但 Trip、Day、Place、TripEvent、ItineraryItem 及后续业务表均无记录。导入在一个事务内按引用顺序写入，任何校验或写入失败全部回滚。
8. **API 变化**：新增完整 JSON 导出和导入端点。导入非空库返回结构化冲突；格式版本未知、引用缺失、重复 ID 或不连续顺序返回可定位验证错误；不得接受目标数据库路径作为用户输入。
9. **前端变化**：设置页可下载 JSON、选择 JSON 文件并显示导入规则；导入前明确提示只接受空库；显示校验中、导入中、成功、失败及错误位置。
10. **自动测试**：JSON 可解析和格式版本；核心实体全量往返；ID/引用/顺序/状态一致；无效 JSON、未知版本、缺失引用、重复位置、部分写入故障；第一次空目标 restore 成功，第二次对同一目标 restore 返回结构化 conflict 且数据库完全不变；测试路径生产保护；后续 milestone 每新增持久字段或实体必须同步扩展格式和回归。相同输入第二次 restore 不得被当作幂等成功。
11. **手工测试**：从隔离源库导出；在另一个空隔离库导入；逐项比较日期、地点、顺序和状态；尝试导入非空库并确认无变化；不得使用生产库演练。
12. **验证命令**：`cd backend && uv run pytest tests/unit/test_backup_format.py tests/api/test_backup.py tests/integration/test_backup_restore.py`；`cd frontend && npm run test -- backup`；随后运行 `./scripts/verify.sh`。
13. **验收标准**：命令退出码为 0；往返比较对每类实体数量、ID、引用和字段逐项断言相等；首次空目标 restore 成功；第二次 restore 明确冲突且目标逐表逐字段不变；所有失败夹具导入后目标库仍为空或保持原样；生产路径保护测试明确触发。M11 seed 幂等性不得用于放宽本合同。
14. **风险**：导入校验不完整导致孤儿引用；“恢复”被误解为覆盖当前数据；后续实体加入后忘记更新备份格式。
15. **时间不足时的降级方案**：导入 UI 可保持最小文件选择和结果展示，不做历史列表。JSON 导出、格式版本、空库恢复、非空库拒绝和隔离测试不可降级。
16. **回滚方式**：撤销 M6 提交不会改变现有数据库；失败导入由事务回滚。恢复用户数据时保留原数据库文件，只能将导出导入一个新建空库。
17. **推荐 Git commit 边界**：一个提交，包含版本化格式、空库导入、设置入口和恢复测试；建议消息 `feat: add safe full JSON backup and restore`。

## M7：地点库与行程项复制

1. **目标**：完善 provider-aware Place 的人工复核、维护、来源与引用可见性，补齐推荐上下车点与攻略/参考链接，并安全复制可复制的行程业务对象。
2. **P0 / P1**：P1；M2 已提供 P0 的已核实地点导航。
3. **前置依赖**：M6 完成；M2.5 的 AMap/manual Place 创建、provider/ref 复用和备份格式已经验证。
4. **范围内功能**：Place 浏览、人工复核、编辑、名称与类型本地筛选、provider 来源展示、provider/ref 去重检查、行程引用查看、地址复制、精确经纬度、稳定的推荐上下车点文本、结构化攻略/参考链接、从 Place 创建事项，以及明确业务语义下的复制。链接的单值/多值、URL 校验、显示顺序和编辑语义在 M7 schema session 冻结，但这些能力不得从 M7 删除。
5. **明确不做**：重复实现 M2.5 的 AMap 搜索创建、全文搜索基础设施、模糊地理编码、自动抓取 POI、自动核实坐标、批量编辑、按名称自动合并或无提示删除被引用 Place。
6. **预计修改模块或目录**：Place schema migration、写入与查询 API、地点库页面、Place 表单与引用列表、复制 mutation、坐标与导航测试，以及同一里程碑内的 backup format、export/import 与对应测试。
7. **数据库变化**：M7 必须增加 `recommended_dropoff_text` 或 schema review 批准的等价稳定字段，以及攻略/参考链接的结构化持久表示。由于 M6 先冻结 backup，M7 必须在同一 milestone 升级 backup format version、同步 export/import、增加全部新字段逐字段 round-trip，并提供旧 backup compatibility 或明确的结构化版本拒绝策略。不得出现导出成功但 restore 丢字段。复制不新增 Place，也不得把 Event projections 当作互相独立的 canonical 记录复制。
8. **API 变化**：新增 Place 列表、名称/类型筛选、编辑和引用读取，并读写推荐上下车点和攻略/参考链接；从 Place 启动 category-first Event 创建。复制 API 必须复制明确的 legacy item 或 canonical Event，禁止复制单个 Event projection。Iteration 1 不提供 Place 删除接口，避免引入未明确的恢复策略。
9. **前端变化**：新增地点库页面及最小导航入口；展示 provider 来源、推荐上下车点和有序攻略/参考链接，并清楚标记坐标是否已人工核实；无精确位置时禁用导航并解释；复制操作按资源类型进入 legacy 或 Event 流程。
10. **自动测试**：名称与类型筛选；provider 来源和 provider/ref 去重；非法/单边/越界坐标；待复核导航禁用；引用列表；推荐上下车点和攻略/参考链接的校验、编辑、顺序及逐字段 backup round-trip；旧 backup compatibility 或结构化版本拒绝；编辑 Place 反映到引用资源；复制复用同一 Place、创建新 canonical ID、重置适用 projection 状态并清空评分、跳过原因、实际体验、实际停留和实例用户备注；单 projection 复制被拒绝；重复复制请求不重复。
11. **手工测试**：创建待复核地点并确认导航禁用；补入人工核实坐标后测试地址复制和导航；检查多日引用；复制一个已有体验记录的项目并核对新实例字段。
12. **验证命令**：`cd backend && uv run pytest tests/api/test_places.py tests/api/test_item_copy.py`；`cd frontend && npm run test -- places item-copy`；随后运行 `./scripts/verify.sh`。
13. **验收标准**：命令退出码为 0；筛选结果可由固定夹具精确断言；复制前后 Place ID 相同、item ID 不同且状态/体验字段独立；待复核地点没有可点击导航；推荐上下车点和攻略/参考链接均可无损 export/restore，旧 backup 按冻结策略兼容或结构化拒绝。
14. **风险**：误把搜索扩展成全文基础设施；用户误认为未经核实坐标可导航；复制共享实例状态或增加重复 Place。
15. **时间不足时的降级方案**：先延后复制，再把地点筛选保持为名称和类型；不增加全文搜索。Place 精确定位、复核标记、引用检查和 P0 导航安全不可降级。
16. **回滚方式**：撤销 M7 提交；已有 Place 表核心字段仍由 M1 支持。任何已创建地点不通过回滚脚本删除，用户数据保留。
17. **推荐 Git commit 边界**：优先一个提交；若单循环验证压力过大，可在同一里程碑内形成“地点库”和“复制”两个连续提交，但完成状态必须等待两部分验证；建议最终消息 `feat: add place library and safe itinerary copying`。

## M8：每日备注

1. **目标**：为每天提供轻量、可排序且可可靠保存的文字、清单和链接备注。
2. **P0 / P1**：P1。
3. **前置依赖**：M6 完成；如 M7 已执行，先确认统一验证仍为绿色。M8 不依赖地点库业务。
4. **范围内功能**：文字备注；清单及勾选；外部链接、标题和摘要；备注块创建、编辑、确认删除和排序；保存失败反馈。
5. **明确不做**：图片、文件、富文本、Markdown 编辑器、网页内容抓取、链接预览服务、协作评论。
6. **预计修改模块或目录**：DayNote 迁移、备注 API、今日页备注区域、三类最小编辑组件、备份格式扩展和测试。
7. **数据库变化**：新增 `day_notes`，包含 UUID、day_id、kind、position 及按 kind 验证的内容；同日 position 唯一连续。Day 增加独立 `notes_version`，避免备注重排与主行程顺序互相覆盖。
8. **API 变化**：新增单日备注读取、创建、编辑、确认删除和完整 reorder 接口；合法 HTTP(S) URL 校验；旧 notes_version 返回 409。M6 JSON 格式升版并向后兼容读取核心旧版本。
9. **前端变化**：今日页新增备注块；清单项可勾选；链接只显示用户提供内容；保存中、成功、失败和重试明确；备注删除二次确认。
10. **自动测试**：三类备注 CRUD；清单勾选；合法/非法 URL；三块排序及刷新；旧版本冲突；重复创建 UUID；保存失败保留内容；删除不影响其他块；JSON 往返包含备注。
11. **手工测试**：新增文字、含多项清单和链接；勾选清单项；调整三类块顺序；制造保存失败后重试；刷新；确认删除测试备注。
12. **验证命令**：`cd backend && uv run pytest tests/api/test_day_notes.py tests/integration/test_notes_backup.py`；`cd frontend && npm run test -- day-notes`；随后运行 `./scripts/verify.sh`。
13. **验收标准**：命令退出码为 0；手工操作刷新后内容、勾选状态和顺序一致；非法 URL 无写入；失败表单仍保留；旧版核心备份仍可导入空库。
14. **风险**：用多态内容引入复杂通用编辑器；勾选频繁保存造成覆盖；新增实体后备份遗漏。
15. **时间不足时的降级方案**：三类分别使用简单表单，不做拖动动画；排序可用上移/下移。文字、清单、链接、持久化和失败提示属于完整 Iteration 1，不得用图片或富文本替代。
16. **回滚方式**：撤销 M8 应保留新增表和数据，旧代码忽略；不得通过 drop table 回滚用户备注。恢复旧版本前先 JSON 导出。
17. **推荐 Git commit 边界**：一个提交，包含备注 schema/API/UI、备份升版和测试；建议消息 `feat: add persistent daily notes`。

## M9：每日备选池

1. **目标**：实现 legacy itinerary item 与每日简单备选池之间无数据损失、无重复、顺序确定的双向转换，并提供独立 alternative draft CRUD。
2. **P0 / P1**：P1。
3. **前置依赖**：M6 完成；完整执行顺序中建议 M8 已完成，以便备份格式一次包含当前全部实体。
4. **范围内功能**：AlternativeItem 承载独立 draft，或与 legacy itinerary item 双向转换；每日独立备选顺序；指定位置加入主行程；legacy 主行程移回同日备选；事务转换；保留 Place、内容和适用 legacy 字段；重复请求防护。
5. **明确不做**：任何 `event_id` 非空的 projection 进入 alternatives，包括 activity、dining、other、同日 transport、lodging 和跨日 transport；不得复制 Event `details_json`、删除 canonical Event 或临时建设 Event alternative reference。也不做条件引擎、天气自动切换、智能推荐、自动路线优化、跨日备选转换、回收站和候选评分算法。
6. **预计修改模块或目录**：AlternativeItem 迁移、备选 API、转换事务、今日页备选区域、插入位置选择、备份格式扩展和测试。
7. **数据库变化**：新增 `alternative_items`，使用独立连续 position，并保存 legacy 转换或独立草稿所需的显式字段，不保存 `event_id` 或 Event details 副本。转换时在同一事务内维护 legacy identity、Place 引用、顺序和版本；提交后同一 legacy 业务对象不能同时位于主行程与备选池。Event 与其 projections 不受任何拒绝操作影响。
8. **API 变化**：新增每日备选读取/CRUD、legacy 加入主行程和移回备选接口；请求包含目标位置及相关 expected version；重放时若同一 UUID 已在目标侧则返回当前权威结果，冲突时返回 409。任何 Event-backed projection 请求返回结构化 `event_alternative_unsupported` 且零写入。M6 JSON 格式再次升版并支持旧版本。
9. **前端变化**：今日页显示简单备选池；选择“加入主行程”时必须选位置；legacy 主行程提供“移回备选”；Event-backed projection 隐藏或禁用该操作并显示清楚原因；pending 禁用重复操作；失败保留选择并重载权威两侧列表。
10. **自动测试**：legacy 大理古城从备选加入才村之后再移回；Place ID 和数量不变；标题、描述、用户备注、时间与状态/体验字段往返不丢失；Event-backed single 和 multi-role 分别返回 unsupported，Event、全部 projections、Day versions 和 alternatives 完全不变；alternative 表不含 Event details 副本；两侧顺序连续；转换中故障全回滚；重复请求无双份；旧版本冲突；JSON 往返包含备选。
11. **手工测试**：执行备选加入、刷新、移回、再次刷新；快速双击；断开后端制造失败；核对 Place、内容和备注；检查同一 UUID 没有同时出现在两侧。
12. **验证命令**：`cd backend && uv run pytest tests/unit/test_alternative_conversion.py tests/api/test_alternatives.py tests/integration/test_alternative_atomicity.py tests/integration/test_alternative_backup.py`；`cd frontend && npm run test -- alternatives`；随后运行 `./scripts/verify.sh`。
13. **验收标准**：命令退出码为 0；每次 legacy 转换后数据库查询断言源侧 0、目标侧 1；Place 数量不变；所有 Event-backed 请求稳定拒绝且 canonical 数据逐字段不变；故障注入后两侧与原状态完全一致；刷新后顺序和内容不回退。
14. **风险**：legacy 转换通过“复制再删”留下双份或丢字段；把 single Event 误当普通 single item；两个独立顺序版本混用；备选模型膨胀成规则引擎。
15. **时间不足时的降级方案**：备选列表使用按钮和下拉位置，不做拖动或智能建议。Legacy 双向转换、Event-backed 全量 guard、Place/内容/备注保留、事务和重复防护是 M9 不可降级项。
16. **回滚方式**：撤销 UI 和 API 时保留 AlternativeItem 数据表；不得 drop table。转换失败依赖事务回滚；已成功转换的数据不自动反向迁移。
17. **推荐 Git commit 边界**：一个提交，包含备选 schema、双向事务、UI、备份升版和测试；建议消息 `feat: add atomic daily alternative pool`。

## M10：Iteration 1 简单地图

1. **目标**：把当日主行程和备选地点以简单计划地图表达，同时保证地图故障不影响文本行程。
2. **P0 / P1**：P1。
3. **前置依赖**：M3、M4、M7、M9 完成；单日 API 已能返回权威顺序、核实坐标和备选数据。
4. **范围内功能**：高德底图；日期切换；role-aware logical map-node derivation；主行程地点按 logical timeline occurrence 编号；相邻、合法且 AMap-supported 的坐标节点使用简单直线或折线；备选点半透明且不编号、不接主路线；无地点任务不显示；标记摘要和导航；全部顺序/转换操作后的同步更新；地图失败降级。Legacy item 只从 `projection.place_id` 产生节点。Event-backed item 优先使用 canonical Place relations：transport 使用 origin/destination semantic endpoints且不再把兼容 projection Place 另算节点；activity/dining/other 使用 primary Place；lodging 使用 primary Place与当天 role。Same-day transport 恰有一个 origin 和一个 destination occurrence；cross-day transport 按当天 role 使用当前 endpoint，同时可展示完整起终点关系。
5. **明确不做**：真实道路路线、路线 API、路线缓存、局部路线失效表、当前位置、GPS、实时路况、交通时间估算和自动路线优化。
6. **预计修改模块或目录**：`frontend/src/features/map/`、高德加载适配器、单日数据派生选择器、地图错误边界、环境变量示例和地图组件测试；后端不新增路线服务。
7. **数据库变化**：无。地图完全由 projection 与 canonical Event 的显式 Place relations、semantic role、Day、主行程顺序和备选数据派生；不得从 `details_json` 重复猜测地点，不因 provider 切换复制 Place，不增加 Segment 或缓存表。只消除同一 Event、同一 Day、同一 semantic endpoint 因 compatibility relation 与 canonical relation 重复表达造成的 representation duplicate；不得按全局 Place ID 去重。Logical occurrence identity 至少包含 itinerary occurrence/Event、semantic endpoint role 与 Day，因此两个不同 Event 形成的 `A → B → A` 必须保留两个真实 A stops。Place relation 存在、具有数值坐标和可安全用于当前 provider 是三个独立判断。
8. **API 变化**：优先复用现有单日和备选读取接口；仅在缺字段时扩展响应，不新增路线计算接口。高德 Key 不由 API 返回，不写日志。
9. **前端变化**：地图页面与文本时间线使用同一权威单日数据；加载脚本失败由局部错误边界接管；保留文本行程、地址复制和可用的外部导航入口。AMap marker、polyline、route-ordering geometry 和 camera bounds 只接受合法 `gcj02`；unknown、wgs84、缺失体系或非法坐标显示“该地点坐标无法用于当前地图”而不生成 geometry，不得只因 review=false 绕过坐标系检查。未来坐标转换不属于默认范围，除非另行批准显式 conversion contract。
10. **自动测试**：编号与主行程序列；same-day transport origin恰出现一次、destination恰出现一次，绝不产生 `origin→origin→destination`；marker numbering 稳定；activity projection compatibility Place与 canonical primary Place不重复；legacy item行为不变；两个独立 Event访问同一 Place时保留两个 occurrences。合法 gcj02 marker接受，unknown、wgs84、缺失体系和非法坐标排除且不发生静默转换；same-day transport 两端分别过滤，destination unsupported时只渲染 supported origin、route geometry标记 incomplete且不构造假完整线；cross-day transport各日期endpoint同样过滤并保留完整Event relation；跳过无坐标任务；简单折线只连接相邻 supported occurrences；备选半透明且不入线；插入、删除、重排、跨日移动和双向备选转换后派生结果；所有 unsupported 场景中文本 itinerary不受影响；地图脚本拒绝或超时后文本 CRUD仍可操作。自动测试使用 mock，不调用真实高德服务。
11. **手工测试**：使用经核实测试坐标按日期查看；点击标记和导航；执行 M3/M4/M9 操作后刷新地图；阻断高德脚本后查看、编辑和保存文本行程。
12. **验证命令**：`cd frontend && npm run test -- map map-fallback`；`cd backend && uv run pytest tests/api/test_day_map_data.py`；随后运行 `./scripts/verify.sh`。真实高德加载只记录为手工测试，不作为离线自动测试依赖。
13. **验收标准**：自动命令退出码为 0；role-aware logical occurrences 精确匹配 expected arrays，representation duplicate为零而真实重复停靠保留；夹具派生出的标记编号和折线端点精确匹配过滤后结果；任何 unsupported coordinate system不进入 AMap geometry；混合端点不生成假完整路线；备选 ID不出现在主路线；地图加载失败或坐标不受支持时文本 CRUD仍能保存；手工结果记录实际浏览器。
14. **风险**：高德 Key、配额和域名限制未确认；地图 SDK 故障扩散到整个页面；简单线被误解为真实道路。
15. **时间不足时的降级方案**：先取消视觉优化，再降为最小标记或有坐标地点列表。降级可支持 P0 发布，但未实现所需标记和简单折线时不得声明完整 Iteration 1 Done。
16. **回滚方式**：关闭地图入口并回到 M9 文本界面；移除前端地图组件不影响数据库或 API 数据。不得删除 Place 坐标。
17. **推荐 Git commit 边界**：一个提交，仅包含简单地图、错误隔离和测试；建议消息 `feat: add resilient simple itinerary map`。

## M11：云南旅行种子数据

1. **目标**：将用户提供的 2026-08-01 至 2026-08-06 正式云南行程转换为可重复导入、不会重复或编造坐标的结构化种子数据。
2. **P0 / P1**：混合。主行程、固定动车/航班和已核实导航数据为 P0；备选内容随 M9 属于 P1。
3. **前置依赖**：P0 种子子集依赖 M6；完整 M11 依赖 M7、M8、M9。实施前必须取得正式行程原始资料和人工核实坐标清单；当前仓库尚无该来源，缺失时必须停止 M11，不得推断。
4. **范围内功能**：六天 Trip、Day、provider-aware Place、TripEvent 与 projections；相同 provider/ref Place 复用；固定动车和航班作为 manual-first Event 原样保存，不依赖自动识别；大理古城等弹性内容在 M9 可用后进入安全可表达的 AlternativeItem；未知坐标留空并设 `needs_location_review=true`；幂等导入。
5. **明确不做**：编造坐标、自动地理编码、自动抓取攻略、自动调整时间、自动最优排序、天气条件引擎或把备选强行放入 P0 主行程。
6. **预计修改模块或目录**：版本化种子数据文件、种子导入命令或受控 API、测试夹具、幂等与完整备份回归；不修改正式产品规格。
7. **数据库变化**：不新增 schema；按稳定 UUID 或明确 provider/reference 识别同一 Trip、Day、Place 和 TripEvent。重复运行只补齐或更新同一受管种子记录，不重复插入 legacy item；不得覆盖用户后续编辑，具体更新边界在实施前由测试夹具锁定。
8. **API 变化**：可增加仅用于受控初始化的种子导入入口或 CLI，两者只选最简单的一种；不得暴露无确认的生产覆盖接口。导入返回新增、复用、跳过和需复核数量。
9. **前端变化**：不新增业务功能；现有页面展示导入数据。待复核地点显示明确标记并禁用导航。
10. **自动测试**：六个日期唯一；固定交通时间逐值断言；Place 复用；空坐标和复核标记；相同种子执行两次实体数量不增加；用户修改不被重复种子静默覆盖；M6 完整 JSON 导出并恢复；M9 可用时断言备选内容位置。
11. **手工测试**：由用户逐日对照正式行程原文；人工核对固定时间、标题、顺序、备选归属、地点复用和每个可导航坐标；不得以地图看似正确代替坐标来源核实。
12. **验证命令**：`cd backend && uv run pytest tests/integration/test_yunnan_seed.py tests/integration/test_backup_restore.py`；随后运行 `./scripts/verify.sh`。正式数据逐日核对使用编号手工清单记录。
13. **验收标准**：目标命令退出码为 0；8 月 1—6 日六天和固定交通字段与输入源逐项相等；连续执行两次后的表计数和 ID 集合相同；所有非空坐标均有人工核实记录；完整恢复逐实体一致。
14. **风险**：正式行程原始资料当前缺失；真实坐标和上下车点未核实；幂等更新可能覆盖现场编辑；P0 路径早于 M9，与完整备选种子存在依赖差异。
15. **时间不足时的降级方案**：P0 检查点只导入主行程和固定交通，弹性内容保留在来源清单并待 M9 后补入；未知坐标保持空。不得降级为猜测坐标、丢失固定交通或非幂等导入。
16. **回滚方式**：仅在空隔离库演练；生产初始化前先保留数据库文件备份。已导入生产数据不以批量删除回滚，使用保留的旧数据库文件恢复。
17. **推荐 Git commit 边界**：P0 主行程种子和 M9 后的备选扩展可形成两个明确提交，但 M11 只有在完整核对后才标记完成；建议最终消息 `data: add verified idempotent Yunnan itinerary seed`。

## M12：手机、生产与私网发布验收

1. **目标**：在真实手机和目标生产形态验证 P0 检查点及完整 Iteration 1，并建立可恢复的私网运行方式。
2. **P0 / P1**：P0 发布检查和完整 Iteration 1 发布门槛；必须在 M7—M10 后再次完整执行。
3. **前置依赖**：P0 检查依赖 M0—M6（含 M2.5）及 M11 P0 子集；完整验收依赖 M0—M11 全部完成。目标 VM、Tailscale 访问、Mac Chrome、真实 iPhone/Android 设备和人工核实高德配置需可用。
4. **范围内功能**：360/390/430px；Mac Chrome、Android Chrome 和 iOS Safari；竖屏；触摸拖动及上/下移动；category wizard 与软键盘；底部导航；长文本；AMap Key 环境变量；provider unconfigured 与 manual fallback；production build；FastAPI 同源静态服务与路由回退；localhost 单 worker；目标 VM 与 Tailscale Serve；安全基础备份；发布 smoke 和结果记录。
5. **明确不做**：PWA、Service Worker、离线缓存、Tailscale 自动配置、Funnel、公网端口、自动备份计划/轮换、Docker、多 worker 和完善监控。
6. **预计修改模块或目录**：响应式样式与必要 UI 修复、production 静态配置、部署与人工验收文档、只使用 SQLite 安全备份机制的基础脚本、发布报告；不修改系统防火墙。
7. **数据库变化**：无 schema 变化。备份脚本通过 SQLite 在线备份能力生成时间戳文件到 `data/backups/`，不直接复制活跃 WAL 数据库，不自动删除旧备份。
8. **API 变化**：健康检查保持最小且无敏感信息；production `/api` 与客户端路由边界最终确认。除修复已发现问题外不新增产品 API。
9. **前端变化**：修复目标宽度、触摸、键盘、底部导航和长文本问题；关键固定时间、下一站与导航按钮可快速识别；不以新视觉功能扩大范围。
10. **自动测试**：完整 `./scripts/verify.sh`；production build 同源 smoke；客户端路由刷新；单 worker 启动；无 AMap Key 时 `provider_unconfigured` 且 manual CRUD 可用；后端重启持久化；地图失败降级；JSON 空库恢复；备份脚本对临时数据库的恢复验证；秘密与生产数据路径检查。
11. **手工测试**：在 Mac Chrome、真实 Android Chrome 和 iPhone Safari 记录设备/系统/浏览器版本；执行 legacy/Event 查看、manual wizard、AMap 候选、manual fallback、导航、状态、CRUD、排序备用按钮、触摸拖动、跨日、备注、备选和地图流程；测试软键盘、长文本、缺 Key 状态、后端重启、目标 VM 及 Tailscale 私网 HTTPS。
12. **验证命令**：运行 `./scripts/verify.sh`；运行 M0 建立的 production smoke；在临时数据库运行备份和恢复命令；按 `docs/TEST_PLAN.md` 的记录格式执行并记录全部手机和发布场景。具体命令必须以 M0/M12 实际创建的脚本为准写入发布报告。
13. **验收标准**：所有自动命令退出码为 0；三个宽度无横向滚动；真实 Chrome/Safari 核心流程有逐项结果；前端子路由刷新不是 404；服务只监听 localhost 且由 Tailscale Serve 私网访问；备份可恢复；所有发布阻断条件均为否。
14. **风险**：真实设备或 Tailscale 环境不可用；地图配额/域名限制仅在生产暴露；4GB VM 上同时构建和运行资源紧张；手工检查被简写为笼统“通过”。
15. **时间不足时的降级方案**：Tailscale 只保留经实测的人工命令文档，地图按 M10 降级。手机 P0 流程、同源服务、路由刷新、持久化、备份恢复和私网监听不可降级。
16. **回滚方式**：保留上一个可运行构建和数据库备份；停止新进程并恢复旧构建/旧数据库文件；Tailscale Serve 恢复上一条已记录配置。不得启用 Funnel 作为临时绕过。
17. **推荐 Git commit 边界**：生产与手机修复、部署文档和发布报告作为一个发布候选提交；建议消息 `release: validate iteration 1 private mobile deployment`。

## 核心验收场景分配

| 场景 | 首次完成里程碑 | 后续回归 |
| --- | --- | --- |
| 手工创建跨日交通并生成两日投影 | M2.5：Event、projection、原子保存 | M4：Event version；M10：地图；M12：手机 |
| 高德选择地点并复用同一 provider/ref | M2.5：Place provider 与 manual fallback | M7：地点库；M11：种子；M12：目标 VM |
| 在理想邦和文笔村之间插入测试咖啡店 | M3：时间线、数据库顺序、刷新 | M10：编号和折线；M12：真实手机 |
| 删除测试咖啡店且不删除 Place | M2/M3：确认删除、重新相邻、Place 保留 | M10：折线重连；M12：完整回归 |
| 三个地点拖动为新顺序 | M3：拖动、按钮、持久化 | M10：地图同步；M12：真实触摸 |
| 8 月 3 日移动到 8 月 4 日 | M4：双日单事务、Place 不重复 | M10：双日地图；M12：重启回归 |
| 完成、评分、跳过和原因 | M5 | M11 数据回归；M12 手机回归 |
| JSON 导出并恢复空库 | M6：当前 schema | M8/M9 扩展格式；M11/M12 完整恢复 |
| 地点库和复制 | M7 | M11 实际数据；M12 手机回归 |
| 文字、清单、勾选、链接及排序 | M8 | M11/M12 完整备份和手机回归 |
| Legacy/独立草稿“大理古城”在才村后加入再移回备选 | M9：数据与文本 UI；Event-backed 全量拒绝 | M10：路线接入/移除；M12 手机回归 |
| 云南正式行程与固定交通 | M11 | M12 production smoke |

## 里程碑依赖图

```text
M0
└── M1
    └── M2
        └── M2.5
            └── M3
                └── M4
                    └── M5
                        └── M6
                            ├── M7
                            ├── M8
                            ├── M9
                            └── M11-P0

M3 + M4 + M7 + M9 ──> M10
M7 + M8 + M9 ───────> M11-完整
M0—M6（含 M2.5）+ M11-P0 ──> M12-P0 检查
M0—M11（含 M2.5）全部完成 ─> M12-完整发布验收
```

## 推荐执行顺序

1. M0、M1、M2 已完成；下一阶段严格按 M2.5 → M3 → M4 → M5 → M6 形成并加固 P0 闭环。
2. 若旅行日期迫近，可在取得正式行程资料后执行 M11-P0，再执行 M12-P0 检查；这不等于完整 Iteration 1。
3. 完整 Iteration 1 继续按 M7 → M8 → M9 → M10 → M11-完整 → M12-完整执行。
4. M2.5 按 `PLAN_M2_5.md` 一次只执行一个最小微里程碑或带字母子里程碑；后续每次只执行一个里程碑，不得跨入下一里程碑。
5. 任一验证失败时停止扩展，修复并重新运行该里程碑全部目标验证及 `./scripts/verify.sh`。

## P1 降级顺序

1. 延后地图视觉优化，保留功能正确性。
2. 高德底图不可用时降为地点列表或最小标记；该状态可支持 P0 发布，但不满足完整 M10。
3. 延后行程项复制。
4. M7 的本地地点筛选可保持名称和类型；M2.5 的 AMap 搜索、候选选择和 manual fallback 不可降级为仅本地筛选。
5. Tailscale 自动化只保留人工命令文档；本计划不建设自动配置。

不可通过加入图片、PWA、真实道路路线或其他 Iteration 2 功能补偿被降级的 P1 功能。

## 不可降级项

- SQLite 持久化、外键、迁移和测试数据库隔离。
- TripEvent canonical 数据与 projections 的原子一致性，以及 legacy item 兼容。
- AMap Place 搜索失败时可完整使用的 manual-first 创建路径。
- 关键 CRUD、同日插入、稳定排序和跨日期移动的事务一致性。
- 固定交通时间、下一站和经核实地点的高德导航。
- 保存失败提示、输入保留和重试。
- 刷新及后端重启后数据保持。
- 删除 ItineraryItem 不误删 Place。
- 完整 JSON 导出、非空库导入拒绝和空库恢复。

## 全局风险

- **正式数据输入缺失**：仓库当前没有 2026-08-01 至 2026-08-06 的正式逐日行程来源，M11 在取得原文前被阻塞。
- **坐标核实**：云南实际坐标、推荐上下车点及其来源尚未人工确认；不得用搜索猜测值填补。
- **高德配置**：Web Service Key、配额、目标 VM 网络、代表性 POI、目标浏览器和 App 跳转行为尚未实测；缺 Key 时必须保留 manual fallback。
- **排序与重放**：SQLite 单 worker 降低并发但不能替代事务、版本和幂等测试。
- **备份演进**：M7 新增持久 Place 字段或 M8/M9 新增实体时必须同步评估并升版 JSON；遗漏会造成“导出成功但恢复不完整”。
- **真实设备**：Safari 触摸拖动、软键盘和页面后台回收只能在真实设备最终确认。
- **资源限制**：约 4GB VM 不运行 Redis、任务队列或多 worker；production build 可在部署前完成，运行期只服务静态文件和单 Uvicorn 进程。

## Iteration 1 发布门槛

以下任一情况存在时不得发布对应版本：

- 插入、排序或删除后出现数据丢失、不连续 position 或刷新回退。
- Event 与 departure/arrival/check-in/check-out projections 发生部分写入、数据漂移或可被 legacy API 单独修改。
- 跨日期移动或备选转换发生部分写入。
- 删除 ItineraryItem 导致 Place 被删除。
- 后端重启后已确认保存的数据丢失。
- 保存失败没有明确显示、表单被清空或没有重试入口。
- 重复点击或重复请求产生重复数据。
- 旧排序提交能够静默覆盖新顺序。
- 非空数据库可被 JSON 导入覆盖或合并。
- 空库恢复后的实体、ID、引用、顺序、状态、备注或备选不一致。
- JSON 导出包含 AMap API Key、未来 credential 或遗漏 TripEvent/Place provider provenance。
- 地图失败导致文本时间线、编辑或可用的导航降级不可用。
- 自动测试读取或写入 `data/travel.db`。
- 任一仓库实际配置的 lint、typecheck、test、API test 或 production build 命令退出码非 0。
- P0 或 P1 Bug 未清零，或目标手机/浏览器、私网部署和备份恢复没有实际测试记录。
- 仓库包含真实密钥、`.env` 或生产数据库/用户数据。

P0 最小版本只需完成 P0 检查点范围，但不能声称完整 Iteration 1。完整 Iteration 1 发布必须满足 M0、M1、M2、M2.5 及 M3—M12 全部验收。

## 明确延后到 Iteration 2

- 高德真实驾车或步行路线、路线缓存及局部路线重算。
- 图片、图片说明、图片排序、压缩和缩略图。
- PWA、Service Worker 和基础离线只读查看。
- 当前手机位置、GPS 轨迹、实际轨迹记录或回放。
- 完整软删除、回收站及恢复界面。
- 自动备份计划、轮换和完善诊断信息。
- 任何自动天气切换、自动路线优化、多人协作或账号权限。

未来产品化能力及 Iteration 1.5 的非实施性方向统一见 `docs/ROADMAP.md`，不得从本节推断其已经进入执行计划。

## 对抗式审查记录

### 阻塞性问题

- 初始计划建立时原计划文件不存在，该历史问题已解决；M2.5 planning/review gate已于`81abb9f`通过并冻结。02—05D均已提交，05D冻结于`29daccb`。首次05C与05D Frozen Contract Audit的历史blockers已分别通过D-039/D-040、durable tests及对应implementation关闭。首次06 Frozen Contract Audit随后因production module/publication、exact signature/input/output、descriptor/Day/Place/planned-time mapping、composition/ID/order/reconciliation ownership、warning/error、durable tests、exact files与closeout lifecycle不唯一而正确STOP，结论`Ready to implement — NO`、`Ready for docs repair — YES`且零文件变化。当前只修复06 docs contract；formal adversarial docs review与用户提交完成前不得开始06 implementation，07保持NOT STARTED。
- P0 路径包含 M11，但完整 M11 的备选数据依赖 P1 的 M9。已拆成 M11-P0 种子检查点和 M11 完整验收，且明确前者不能宣告里程碑或 Iteration 1 完成。
- 正式云南行程及人工核实坐标不在仓库中。M11 明确以取得输入为前置条件，禁止推断和编造。
- 非空库导入若允许替换或合并会直接威胁生产数据。M6 锁定为空库导入，拒绝非空库。

### 中等风险

- TripEvent 与多日 projections 若被多个 item mutation 分别更新会产生漂移；M2.5 要求 canonical Event、原子 reconciliation 和 legacy mutation guard。
- 同日排序、跨日移动和备选转换若分别更新会产生不连续或双份数据；已要求版本校验、单事务、碰撞安全重排和故障注入。
- 触摸拖动可能在 Safari 失效；M3 和 M12 均要求上移/下移备用入口及真实设备记录。
- 地图 SDK 故障可能阻断整个今日页；M10 将地图设为独立增强层并测试错误隔离。
- 后续持久 Place 字段、DayNote、AlternativeItem 可能漏出 JSON；M7/M8/M9 必须分别执行 backup evolution gate，M11/M12 再做全量恢复。
- M0 同时涉及两个技术栈，仍有执行量风险；已限制为最小占位、健康检查和验证入口，不含任何业务能力。

### 过度设计

- 删除了先建齐全部实体、路线 Segment、repository/service、ORM、全局状态框架、任务队列和监控平台的倾向。
- 不建设通用幂等平台或事件日志；创建使用稳定 UUID，排序使用版本，转换使用稳定实体 ID 和事务实现局部幂等。
- 不建设全文搜索、地理编码、规则引擎、通用富文本或地图路线后端。
- M2.5 不建设 Flight/Train/Ferry provider、fake transport provider、管理员 Dashboard 或通用 provider 管理平台。
- M12 的备份仅为安全手工脚本，不包含自动调度、保留策略和云同步。

### 遗漏内容

- 补入迁移重复执行、迁移事务和生产数据库路径防护。
- 补入保存中、成功、失败、输入保留和重试的跨里程碑标准。
- 补入旧排序提交、重复点击、重复请求、SQLite busy 和事务中途失败测试。
- 补入删除 Place 保护、备选字段无损往返、地图错误边界及后端重启验证。
- 补入 P0 检查点与完整 Iteration 1 的不同发布声明。

### 已采取的拆分或收缩

- M1 只建核心四实体；DayNote 和 AlternativeItem 分别延至 M8/M9。
- M2 即提供可操作页面，不等待地点库、备注、备选或地图。
- M2.5 在 M3 前只引入 manual-first Event/projection 和 AMap/manual Place；新投影仍只追加到尾部。
- 同日排序和跨日期移动拆为 M3/M4，避免一个里程碑同时处理全部顺序风险。
- 状态、备份、地点、备注、备选和地图各自独立，均有自己的数据、API、UI 和测试闭环。
- M10 不保存路线数据，只消费已有权威顺序。

### 可接受取舍

- Iteration 1 行程项采用二次确认后的直接删除，不做软删除或回收站；Place 始终保留。
- M2.5 提供 AMap 搜索创建和 manual fallback；M7 的本地筛选仍只做名称和类型，Iteration 1 不提供 Place 删除入口。
- 使用 SQLite 单 worker、直接小型数据访问函数和最小前向迁移，换取 4GB VM 上的简单性。
- P0 检查点允许地图降级和延后复制，但完整 Iteration 1 仍需完成 M7—M10。
- JSON 导入仅支持空库，牺牲便捷合并以换取生产数据安全。

### 剩余风险

- 高德 Web Service Key、配额、目标 VM 网络、代表性 POI 和 App 跳转尚未验证。
- 正式云南行程、坐标和上下车点仍需用户提供及人工确认。
- iOS Safari、Android Chrome、慢网络、页面后台回收和目标 VM 资源尚无实际结果。
- 硬删除不提供应用内恢复；操作前确认和 JSON 导出是 Iteration 1 的保护边界。

## 计划审查清单

- [x] 已对应 PRODUCT_SPEC 1.1，并把跨版本归属下沉到 ROADMAP。
- [x] 未把真实路线、图片、PWA、离线、当前位置或回收站混入 Iteration 1。
- [x] M0—M12 保留原计划结构；`PRODUCT_SPEC.md` 负责产品级 business facts 与 product behavior，`PLAN_M2_5.md` 负责当前 milestone 的 exact implementation/storage-facing contract（包括 exact matrices、requiredness/nullability、lexical/length、chronology/DST、canonical details shape 与 publication boundary），`DECISIONS.md` 记录 frozen decisions/supersession，`TEST_PLAN.md` 提供 durable verification；session 级执行步骤仍只在 `PLAN_M2_5.md` 维护。
- [x] M2 提供首个可运行、可持久化手机纵向闭环。
- [x] M2.5 与 M3 的尾部追加/任意排序边界清楚，M4 不允许单独移动 multi-role projection。
- [x] Flight/Train/Ferry 自动识别和管理员 Dashboard 未进入 M2.5 gate。
- [x] M0 未包含业务模型或业务页面，也未引入重型基础设施。
- [x] 数据库迁移、外键、WAL、busy timeout 和测试隔离已分配。
- [x] 插入、删除、排序和跨日期移动有事务、连续位置和冲突策略。
- [x] 删除 ItineraryItem 不级联删除 Place。
- [x] Legacy 备选双向转换保留 Place、内容、备注、字段和确定顺序；全部 Event-backed projection 结构化拒绝且不复制 canonical details。
- [x] 地图失败不阻断文本时间线、编辑和导航降级。
- [x] 触摸拖动始终有上移/下移备用入口。
- [x] 保存中、成功、失败、输入保留和重试已覆盖。
- [x] 重复点击、重复请求、旧排序和 SQLite busy 已覆盖。
- [x] JSON 导入拒绝非空库，自动测试保护生产数据库路径。
- [x] 单 worker 和轻量依赖适合约 4GB VM。
- [x] 验收标准均为可运行命令、精确断言或编号手工步骤。
- [x] 发布门槛包含全部已知数据丢失阻断条件。
