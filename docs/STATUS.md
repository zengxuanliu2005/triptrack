# TripTrack 项目状态

- 当前日期：2026-08-04
- 当前阶段：Iteration 1 — M1 已完成 review 加固并通过自动验证
- 当前迭代：Iteration 1
- 当前分支：`iteration-1`
- 基线提交：`f3fa5e7 chore: establish minimal application and verification baseline`
- Git 状态摘要：M1 开始时工作区干净；当前只有本里程碑预期的未提交修改，没有发现任务外修改。
- 当前技术基线：M0 production 路由和 frontend readiness 合同保持不变；核心 SQLite 持久化、首版 migration 和只读业务 API 已建立，并完成 6 条数据安全 review finding 及后续 hour=24 定向 finding 的修复。

## M1 完成状态

`docs/PLAN_ITERATION_1.md` 的 M1“核心持久化与基础读取 API”已完成：

- 使用 Python 标准库 `sqlite3`，没有引入 ORM、repository、service 或新的依赖。
- 建立 `Trip`、`Day`、`Place` 和 `ItineraryItem` 四个核心实体。
- 建立 `schema_migrations` 和严格连续编号的前向 SQL migration。
- 应用 lifespan 启动时迁移数据库；仅调用 `create_app()` 或导入模块不会创建 `data/travel.db`。
- migration runner 独占可创建文件的 SQLite URI `mode=rwc` 连接；业务读取和 migration status 只使用 `mode=rw` 打开已有数据库，文件丢失时不会创建替代空库。
- migration discovery 要求目录存在且为目录、至少一个合法文件、精确包含 `0001_core_schema.sql` 且版本连续；启动结束还会核验四张核心业务表。
- 数据库路径由 `Settings.database_path` 集中管理，默认是 `data/travel.db`。
- 数据库父目录不存在时由启动迁移安全创建。
- 每个读取操作使用一个统一配置的短连接，结束后关闭；单日行程、行程项详情和 trip-days 等多查询响应使用显式 read transaction 和同一 SQLite snapshot。
- 每个连接启用 `foreign_keys=ON`、文件数据库 WAL 和有限 `busy_timeout`。
- 测试环境解析到仓库 `data/travel.db` 时立即拒绝。
- 建立 Pydantic 读取 schema，UUID、date、time 和 UTC-aware datetime 使用稳定 JSON 序列化。
- 建立结构化业务错误：`not_found`、`validation_error`、`database_unavailable`、`data_integrity` 和 `conflict`；持久化坏行不会绕过错误合同。
- 新增九个 GET 读取路由，没有新增 POST、PATCH、PUT 或 DELETE。
- 前端代码、页面、依赖和锁文件均未修改。

## M1 review finding 处理

| Finding | 处理结果 |
| --- | --- |
| 读取操作可在数据库文件丢失后创建空数据库 | 读取和 status 改用 SQLite URI `mode=rw`；只有 migration runner 使用 `mode=rwc`。删除临时数据库后的 GET 返回脱敏结构化 500，路径保持不存在。 |
| migrations 目录缺失或为空时应用仍可启动 | discovery 拒绝缺失、非目录、空目录、非法文件名、缺少指定 0001 或不连续编号；lifespan 传播失败，`/api/health` 不会进入可服务状态。 |
| 日期和时间 CHECK 接受 parser `NULL` | `0001` 对日期和时间同时要求 parser 非 `NULL`，并用规范化结果严格等于原值。 |
| 单日行程由不同 SQLite snapshot 拼装 | 对实际多查询读取显式 `BEGIN DEFERRED`，成功 `COMMIT`、异常 `ROLLBACK`；WAL 并发测试证明旧 snapshot 不与新顺序或 Place 混合。 |
| 持久化坏行的 Pydantic 错误返回非结构化 500 | 在 row-to-model 边界集中捕获 `ValidationError`，映射为脱敏 `500 data_integrity`，`retryable=false`。 |
| 四表时间戳未在数据库层强制 UTC aware canonical 格式 | 四表 `created_at`、`updated_at` 均要求严格 UTC `Z` 格式、SQLite parser 非 `NULL`、`strftime` 回写一致，并要求 `updated_at >= created_at`。 |
| SQLite 可接受 hour=24，timestamp CHECK 未显式限定小时域 | parser 和 canonical 回写不能代替明确的小时域约束；四表的 `created_at`、`updated_at` 均增加严格文本 GLOB，小时只允许 `00`—`23`，不会把非数字转换为 0。 |

## 数据模型

### Trip

- 字段：`id`、`name`、`summary`、`start_date`、`end_date`、`timezone`、`created_at`、`updated_at`。
- 约束：非空名称、严格 `YYYY-MM-DD` 日历日期、开始日期不晚于结束日期、非空 timezone。

### Day

- 字段：`id`、`trip_id`、`date`、`title`、`summary`、`position`、`order_version`、`created_at`、`updated_at`。
- 约束：Trip 外键；date 为严格 `YYYY-MM-DD` 日历日期；同一 Trip 的 date 和 position 分别唯一；position 和 order_version 非负。
- 删除行为：删除 Trip 会级联删除其 Day。

### Place

- 字段：`id`、`name`、`type`、`address`、`longitude`、`latitude`、`amap_poi_id`、`navigation_note`、`description`、`needs_location_review`、`created_at`、`updated_at`。
- 约束：名称和类型非空；经纬度同时为空或同时存在；经度范围 `-180..180`，纬度范围 `-90..90`；`needs_location_review` 默认 true。

### ItineraryItem

- 字段：`id`、`day_id`、可空 `place_id`、`title`、`item_type`、`position`、`planned_start`、`planned_end`、`duration_minutes`、`time_mode`、`priority`、`status`、`description`、`user_note`、`rating`、`skip_reason`、`actual_duration_minutes`、`created_at`、`updated_at`。
- 受限值：
  - `time_mode`：`fixed`、`suggested`、`flexible`
  - `priority`：`core`、`optional`
  - `status`：`planned`、`completed`、`skipped`
- 约束：标题和 item_type 非空；同一 Day 的 position 唯一且非负；时长非负；rating 为空或 1—5；计划时间严格使用 `HH:MM:SS` 且结束不早于开始，parser `NULL` 不能通过 CHECK。
- 删除行为：删除 Day 会级联删除其项目；删除项目不删除 Place；仍被项目引用的 Place 受 `ON DELETE RESTRICT` 保护。

所有四张业务表的 `created_at`、`updated_at` 严格使用 `YYYY-MM-DDTHH:MM:SS.sssZ`；默认值、数据库 CHECK 与 API schema 使用同一 UTC 合同，非 UTC offset、naive 或任意文本均拒绝。SQLite 会接受部分 hour=24 写法，因此 CHECK 还以严格 GLOB 显式限制小时为 `00`—`23`，并继续保证 `updated_at` 不早于 `created_at`。

## Migration

- migration 表：`schema_migrations`
- 当前版本：`0001`
- 文件：`backend/migrations/0001_core_schema.sql`
- migration runner：
  - discovery 要求目录存在且为目录，并精确包含 `0001_core_schema.sql`
  - 文件名必须为 `NNNN_descriptive_name.sql`
  - 版本必须从 0001 开始且连续
  - 已应用版本必须与现有文件名称和连续前缀一致
  - 单个 migration 的 schema 变化和版本登记处于同一事务
  - 失败时回滚当前 migration
  - 重复启动只检查并跳过已应用版本
  - 可通过 `get_migration_status()` 查询 current/latest/applied versions
  - status 只打开已有数据库，不创建文件
  - 完成后核验 `trips`、`days`、`places`、`itinerary_items` 均存在
  - 不自动删除表，不提供 down migration
- M1 只创建 `trips`、`days`、`places`、`itinerary_items`；没有创建 DayNote、AlternativeItem 或路线表。

## API 路径

- `GET /api/trips`
- `GET /api/trips/current`
- `GET /api/trips/{trip_id}`
- `GET /api/trips/{trip_id}/days`
- `GET /api/days/{day_id}`
- `GET /api/days/{day_id}/itinerary`
- `GET /api/places`
- `GET /api/places/{place_id}`
- `GET /api/itinerary-items/{item_id}`

稳定排序：

- Trip：`start_date, end_date, id`
- Day：`position, date, id`
- Place：`name, id`
- ItineraryItem：`position, id`

`GET /api/days/{day_id}/itinerary` 返回权威 `order_version`、Day 和已排序项目；项目内可包含 Place，且无地点任务返回 `place_id=null`、`place=null`。

Iteration 1 当前只有一个旅行的使用边界。`/api/trips/current` 在空库返回结构化 404；数据库意外存在多个 Trip 时返回结构化 409，而不是任意选择。

## 错误响应

M1 业务路由使用：

```json
{
  "error": {
    "code": "not_found",
    "message": "Day not found",
    "retryable": false
  }
}
```

- 无资源：404 `not_found`
- 非法 UUID：422 `validation_error`，保留字段位置、消息和错误类型
- 多 Trip 无法唯一选择 current：409 `conflict`
- SQLite 打开、配置或查询失败：500 `database_unavailable`，`retryable=true`
- 持久化行无法通过公开 schema 解码：500 `data_integrity`，`retryable=false`
- 数据库错误不返回 SQL、文件路径或栈信息

M0 健康响应、默认 API 404/405、frontend unavailable 503、SPA fallback 和静态资源错误结构保持原样。

## 数据库和测试隔离

- 自动测试只使用 pytest `tmp_path` 下的文件型 SQLite，不使用 `:memory:`。
- TestClient lifespan、API fixture 和 production smoke 都显式注入临时数据库路径。
- 测试在 lifespan 后删除临时数据库并再次 GET，确认 existing-file 连接不重建文件；status 查询同样不创建缺失数据库。
- 两个临时数据库互不共享数据。
- 临时目录可在连接关闭后完整清理。
- session 级保护夹具记录 `data/` 树的路径和元数据，并在测试结束断言完全一致。
- 显式测试确认 `require_temporary=True` 拒绝 `data/travel.db`。
- production smoke 使用 `TemporaryDirectory`，完成后检查目录已删除。
- API 重启测试对同一临时数据库创建两次 application lifecycle，前后 JSON 完全一致。
- WAL 并发测试使用确定性 hook 在 Day 首次 SELECT 后提交重排和 Place 更新，确认当前响应保持旧 snapshot，下一请求看到完整新 snapshot。
- 没有自动创建或修改 `data/travel.db`。
- `data/uploads/` 和 `data/backups/` 没有变化。

## 新增和修改文件

### 新增

- `backend/app/api/__init__.py`
- `backend/app/api/errors.py`
- `backend/app/api/read.py`
- `backend/app/db/__init__.py`
- `backend/app/db/connection.py`
- `backend/app/db/migrations.py`
- `backend/app/db/queries.py`
- `backend/app/models/__init__.py`
- `backend/app/models/core.py`
- `backend/migrations/0001_core_schema.sql`
- `backend/tests/api/test_days_read.py`
- `backend/tests/unit/test_database.py`
- `backend/tests/unit/test_migrations.py`

### 修改

- `.env.example`
- `README.md`
- `backend/app/config.py`
- `backend/app/main.py`
- `backend/tests/conftest.py`
- `scripts/smoke_production.py`
- `scripts/verify.sh`
- `docs/DECISIONS.md`
- `docs/STATUS.md`

## 依赖

新增 production dependencies：无。

新增 development dependencies：无。

使用现有 FastAPI/Pydantic、pytest/httpx2/ruff 和 Python 标准库 `sqlite3`。没有运行依赖安装或同步。

锁文件 SHA-256 与 M0 基线一致：

- `backend/uv.lock`：`16588d99d5e7fdace8cbe67b27fefe1bb9da605398b20e665843099363104f58`
- `frontend/package-lock.json`：`1976dc24555fbb79cc091b117de254eda77091214f47d72c24a913ef7e4792fb`

## 自动验证结果

| 命令或场景 | 日期 | 结果 | 实际结果 |
| --- | --- | --- | --- |
| `cd backend && uv run --no-sync pytest tests/unit/test_migrations.py tests/unit/test_database.py tests/api/test_days_read.py` | 2026-07-30 | 通过 | 153 项 M1 migration、约束、existing-file、snapshot、错误脱敏和读取 API 测试通过 |
| `cd backend && uv run --no-sync pytest tests/unit/test_database.py -q` | 2026-08-04 | 通过 | 185 项数据库测试通过；新增 72 个参数化用例覆盖四表两字段的非法/合法小时 INSERT、hour=24 UPDATE、默认值与 schema UTC 解码 |
| `cd frontend && npm run lint` | 2026-08-04 | 通过 | 退出码 0，无 warning |
| `cd frontend && npm run typecheck` | 2026-08-04 | 通过 | 退出码 0，strict TypeScript 无错误 |
| `cd frontend && npm run test` | 2026-08-04 | 通过 | 1 个文件、4 个测试通过 |
| `cd frontend && npm run build` | 2026-08-04 | 通过 | Vite 8.1.5 build 成功，生成根绝对 `/assets/` 资源 |
| `cd backend && uv run --no-sync ruff check app tests ../scripts/smoke_production.py` | 2026-08-04 | 通过 | `All checks passed!` |
| `cd backend && uv run --no-sync pytest` | 2026-08-04 | 通过 | 344 项测试通过 |
| 临时目录空库 `migrate_database` → `get_migration_status` → 重复 `migrate_database` → `sqlite_master` schema 检查 | 2026-07-30 | 通过 | 首次、status 和重复结果均为版本 1；只存在 migration 表与四张核心业务表；临时目录自动清理 |
| `cd backend && uv run --no-sync python ../scripts/smoke_production.py` | 2026-07-30 | 通过 | M0 同源路由/readiness 与 M1 临时数据库启动、读取和错误断言通过，临时目录已清理 |
| `./scripts/verify.sh` | 2026-08-04 | 通过 | 前端 4 项、后端 lint、254 unit、33 API、57 integration 和 production smoke 全部通过；未同步依赖 |
| `git diff --check` | 2026-08-04 | 通过 | 无空白错误 |

### 实施中发现并修复的问题

1. 首次 M1 定向测试中，`sqlite3.Row` 转换错误地迭代了值而非列名，导致 9 个 API 测试失败；改用 `dict(row)` 后定向测试 65/65 通过。
2. 首次后端全量回归中，FastAPI `include_router()` 增加了一个没有 `.path` 的内部路由包装对象，违反冻结的 M0 路由表断言；改为直接注册九个 GET 路由，没有修改或降低 M0 测试，随后 184/184 通过。
3. 定向 review 确认 6 条数据安全 finding；全部修复后新增 88 个参数化或场景测试，M1 定向测试由 65 增至 153，全量测试由 184 增至 272。
4. 后续定向 review 发现 SQLite parser 可接受部分 hour=24 时间戳；四表两字段增加显式 `00`—`23` GLOB，并新增 48 个非法 INSERT、16 个 hour=24 UPDATE 和 8 个合法边界读取用例。数据库定向测试增至 185 项，全量测试增至 344 项。

## M0 回归结果

- `/api/health` 响应和版本合同通过。
- OpenAPI 和 docs 继续只位于 `/api`。
- 未知 `/api/*` GET/POST/PATCH/DELETE 继续返回默认 JSON 404。
- `POST /api/health` 继续返回默认 JSON 405。
- SPA fallback、HEAD、非 GET 客户端路径边界通过。
- `/assets` 命名空间、真实 JS/CSS Content-Type、缺失资源 404 通过。
- frontend readiness 的完整性、安全 URL 分类和 application 生命周期快照测试全部通过。
- production smoke 使用真实 Vite build 并通过。

## 人工验收状态

M1 的 migration 重复运行、文件数据库持久化、API 读取、application lifecycle 重启和生产数据路径保护均有自动化实际结果。没有向开发或生产库写入演示数据。

下一次定向人工检查应：

1. 在一个明确的临时目录设置 `DATABASE_PATH` 并启动后端。
2. 确认 migration 版本为 0001，再次启动不新增版本记录。
3. 只通过测试 fixture 或临时 SQL 准备少量非正式数据。
4. 请求 Trip 日期列表和 Day itinerary，保存 JSON。
5. 停止并重启后端，再次请求并比较 JSON。
6. 确认仓库 `data/travel.db`、`data/uploads/`、`data/backups/` 未改变。

## 已知问题

- 当前没有生产或开发种子数据，首次正常启动只会创建空 schema。
- `/api/trips/current` 只在数据库恰有一个 Trip 时返回结果；多旅行选择规则和管理页面不属于 M1。
- 没有 migration down 操作；已有用户库只能通过执行前备份恢复，这是既定安全边界。
- 真实手机、iOS Safari、Android Chrome、高德配置和目标 VM 尚未测试；M1 没有相关页面。

## 明确尚未实现

- M2 今日时间线页面和任何业务编辑 UI。
- ItineraryItem 创建、编辑、确认删除或其他写入 API。
- 任意位置插入、拖动排序、完整序列提交和顺序冲突写保护。
- 跨日期移动。
- 状态评价业务流程、体验备注和跳过原因校验流程。
- DayNote、AlternativeItem、路线 Segment 和地图。
- 地点库写入、搜索、复制和高德导航。
- JSON 导入导出、云南正式种子和开发演示数据。
- 图片、PWA、离线、GPS、账号、权限、Docker 或云部署配置。

## 下一次会话唯一建议任务

对 M1 进行最终定向 review 和人工检查；不要开始 M2。
