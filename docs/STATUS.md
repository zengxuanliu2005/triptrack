# TripTrack 项目状态

- 当前日期：2026-07-30
- 当前阶段：Iteration 1 — M0 已完成
- 当前迭代：Iteration 1
- 当前分支：`iteration-1`
- Git 状态摘要：M0 开始时工作区干净；本轮开始与结束时均只有预期的 M0
  未提交修改，没有发现任务外修改。
- 当前技术基线：可运行。前后端开发模式、production build、FastAPI 同源提供和统一验证入口均已建立。

## M0 完成状态

`docs/PLAN_ITERATION_1.md` 的 M0“最小脚手架与验证基线”已完成：

- React + TypeScript + Vite 最小应用壳可运行。
- 页面显示 TripTrack、开发基线说明和后端健康状态。
- 前端调用 `GET /api/health`，可显示正在检查、后端正常和后端不可达。
- Vite 将 `/api` 代理到本地 FastAPI。
- Vite production `base` 显式固定为 `/`；M0 只支持部署在站点根路径，
  readiness 会拒绝依赖当前客户端路由深度的 route-relative 资源 URL。
- FastAPI application factory、单 worker 启动入口和最小健康 API 已建立。
- FastAPI 在 application factory 创建时一次性快照 `frontend/dist/`、
  `index.html` 和 `assets/` 的完整性；入口必须包含本地 `/assets/` module
  脚本；资源型 HTML 属性只允许外部 URL 或根绝对 `/assets/...`，所有本地
  资源都必须安全映射到非空、可读普通文件。其他本地 URL 会拒绝整个构建。
  只有完整构建才提供静态资源和 SPA fallback，该状态在应用实例生命周期中
  不动态改变。
- production 必须先 build 再启动 FastAPI；若服务在 build 前已启动，
  build 完成后必须重启服务。
- `/assets` 是保留静态资源命名空间；现有 JS/CSS 使用正确 Content-Type
  返回，缺失资源保持 404，不会被 SPA fallback 掩盖。
- 未知 `/api/*` 的 GET、POST、PATCH 和 DELETE 均保持 API 404，不会被前端入口截获。
- 已禁用未使用的 Swagger OAuth redirect；API 文档和 OpenAPI 均位于 `/api` 下。
- FastAPI application metadata、OpenAPI、健康检查与 `pyproject.toml` 使用
  同一个已验证的 M0 应用版本。
- 启动时前端构建缺失或不完整时，普通前端 GET/HEAD 返回结构化 503，
  明确提示先 build 再重启，不暴露路径或栈信息。
- 测试数据库路径入口只接受临时目录，并显式拒绝 `data/travel.db`。
- 根级 `./scripts/verify.sh` 串行运行全部 M0 验证，所有 uv 命令使用
  `--no-sync`，不安装或同步依赖、不操作 Git、不启动驻留服务。
- 根级 `.gitignore` 忽略任意层级 `.env` 和 `.env.*`，并明确保留任意层级
  `.env.example`。
- 没有创建数据库、业务表、业务模型、业务 API 或业务页面。

## 创建和修改的文件

### 根目录与数据占位

- `.gitignore`
- `.env.example`
- `README.md`
- `data/.gitkeep`
- `data/uploads/.gitkeep`
- `data/backups/.gitkeep`

### 前端

- `frontend/package.json`
- `frontend/package-lock.json`
- `frontend/index.html`
- `frontend/eslint.config.js`
- `frontend/tsconfig.json`
- `frontend/tsconfig.app.json`
- `frontend/tsconfig.node.json`
- `frontend/vite.config.ts`
- `frontend/vitest.config.ts`
- `frontend/src/vite-env.d.ts`
- `frontend/src/main.tsx`
- `frontend/src/App.tsx`
- `frontend/src/App.test.tsx`
- `frontend/src/styles.css`

### 后端

- `backend/.python-version`
- `backend/pyproject.toml`
- `backend/uv.lock`
- `backend/app/__init__.py`
- `backend/app/__main__.py`
- `backend/app/config.py`
- `backend/app/main.py`
- `backend/app/version.py`
- `backend/tests/conftest.py`
- `backend/tests/unit/test_test_database_safety.py`
- `backend/tests/unit/test_version.py`
- `backend/tests/unit/test_frontend_readiness.py`
- `backend/tests/api/test_health.py`
- `backend/tests/integration/test_frontend_serving.py`

### 验证

- `scripts/verify.sh`
- `scripts/smoke_production.py`
- `docs/STATUS.md`

## 实际安装的直接依赖

### Frontend production

- `react==19.2.8`
- `react-dom==19.2.8`

### Frontend development

- `typescript==6.0.3`
- `vite==8.1.5`
- `@vitejs/plugin-react==6.0.4`
- `@types/react==19.2.17`
- `@types/react-dom==19.2.3`
- `@types/node==26.1.2`
- `eslint==10.8.0`
- `@eslint/js==10.0.1`
- `typescript-eslint==8.65.0`
- `eslint-plugin-react-hooks==7.1.1`
- `globals==17.8.0`
- `vitest==4.1.10`
- `jsdom==30.0.1`
- `@testing-library/react==16.3.2`

### Backend production

- `fastapi==0.141.1`
- `uvicorn==0.52.0`

### Backend development

- `pytest==9.1.1`
- `httpx2==2.9.1`
- `ruff==0.16.0`

Starlette 当前测试客户端要求 `httpx2>=2.0.0`；首轮使用 `httpx` 时出现弃用警告，因此在最终基线中改用 `httpx2` 并重新锁定、复测。

## 数据库和 API 变化

- 数据库：无。没有创建 `data/travel.db`、SQLite 业务配置、业务表或迁移。
- 测试安全入口：`validate_test_database_path()` 只接受临时目录中的目标，并拒绝仓库生产路径。
- API：新增 `GET /api/health`。
- 稳定响应：`{"status":"ok","service":"triptrack","version":"0.0.0"}`。
- 应用版本集中定义于 `backend/app/version.py`，并由测试确保与
  `backend/pyproject.toml` 一致。
- 健康响应不包含环境变量、路径、密钥、用户或数据库内容。

## M0 代码审查修复

| Review finding | 是否采纳 | 处理结果 |
| --- | --- | --- |
| 任意层级 mode-specific dotenv 未被忽略 | 是 | 使用 `.env`、`.env.*` 和 `!.env.example`；`git check-ignore --no-index` 覆盖根目录、前后端及未来嵌套目录 |
| 未知非 GET API 路径错误返回 405 | 是 | 移除宽泛 GET catch-all，改为只处理非 API GET/HEAD 404 的 HTTP exception handler；未知 API 各方法保持 404 |
| Swagger 注册非 `/api` OAuth redirect | 是 | 设置 `swagger_ui_oauth2_redirect_url=None`；路由表不再包含 `/docs/oauth2-redirect`，该路径按正常 SPA client route 处理 |
| 健康检查缺少版本 | 是 | 增加集中式 `APP_VERSION`、Pydantic/TypeScript 字段、前后端测试和 production smoke 断言 |
| verify 中 `uv run` 会隐式同步 | 是 | 所有验证调用改为 `uv run --no-sync`；增加前后端依赖预检和明确安装提示；README 区分首次安装与日常验证 |
| SPA fallback 掩盖缺失静态资源 | 是 | 将 Vite 实际使用的 `/assets` 及其子路径排除在 SPA fallback 之外；现有资源仍由 `StaticFiles` 提供，缺失资源保持 404 |
| OpenAPI metadata 未使用集中版本 | 是 | FastAPI 初始化显式传入 `version=APP_VERSION`；application、OpenAPI、health 与 `pyproject.toml` 版本由回归测试锁定一致 |
| FastAPI 启动后才 build 会出现 index/assets 半完成状态 | 是 | application factory 创建时计算一次 `frontend_ready` 快照；完整构建才挂载 `/assets` 和启用 SPA，同一 app 不动态发现 late build，build 后重建 app 才整体恢复 |
| `index.html` 与 `assets/` 目录存在时仍可能缺少入口引用的哈希资源 | 是 | 使用标准库 `HTMLParser` 提取资源型 URL 属性；至少要求一个本地 module 脚本入口，并校验所有本地 `/assets/` 引用存在、非空、可读且解析后仍位于 `dist/assets/` 内 |
| 只检查 `script[src]` 与 `link[href]` 会遗漏其他资源元素 | 是 | 不再使用标签白名单；遍历所有标签的 `src`、`href`、`poster`、`data`、`xlink:href`、`srcset` 和 `imagesrcset`，未知标签也采用相同属性规则 |
| 零字节入口或其他引用资源仍会被判定为 ready | 是 | 所有 index 引用的本地 assets 均必须是非符号链接普通文件、可读取且 `st_size > 0`；本地 module 入口脚本同样执行该检查 |
| 在判断 `/assets` 前未按浏览器路径语义处理点路径 | 是 | 集中 URL 分类先分离 query/fragment、有限重复 percent decode，再拒绝点段、重复斜杠、反斜杠、控制字符和不安全编码；本地 asset 只接受根绝对 `/assets/` |
| route-relative asset 在嵌套客户端路由刷新时解析到错误路径 | 是 | Vite 显式固定 `base="/"`；URL 分类在解码前要求本地引用原始 path 以 `/` 开头，拒绝 `assets/`、`./assets/`、`../assets/` 及其他 route-relative 形式 |
| readiness 忽略 `/styles.css` 等 `/assets/` 外的根本地资源 | 是 | 删除 `LOCAL_NON_ASSET` 忽略状态；资源 URL 只保留 external、已验证的根绝对 `/assets/...` 和 invalid，其他本地引用一律使构建 unavailable |

### 本轮新增或扩展的回归测试

- 健康响应的版本字段非空，并与 `pyproject.toml` 一致。
- `POST /api/health` 保持 405 JSON。
- GET、POST、PATCH、DELETE 未知 `/api/not-found` 均为 404 JSON。
- client route 的 GET/HEAD 返回 SPA，POST 保持 404 且不返回 SPA HTML。
- 缺少 `frontend/dist` 时 GET 前端请求返回结构化 503。
- `/docs/oauth2-redirect` 未注册且不能抢占 SPA；OpenAPI 和 API 文档仍位于 `/api`。
- 前端拒绝缺少版本字段的健康响应。
- production smoke 覆盖版本、API 方法矩阵、client route 方法边界和 OAuth redirect。
- 实际 Vite 构建的 JS 与 CSS 资源返回 200、非空内容和对应
  JavaScript/CSS Content-Type。
- `GET /assets/missing.js` 与 `HEAD /assets/missing.css` 返回 404，
  Content-Type 不是 HTML，响应不含 SPA 入口标记。
- `/assets` 在 `frontend/dist` 缺失时仍保持静态资源 404；普通 client
  route 保持明确 503，`/api/health` 不受影响。
- `application.version`、OpenAPI `info.version`、health `version`、
  `APP_VERSION` 和 `pyproject.toml` 项目版本完全一致且非空。
- 启动时存在完整 build 时，root、client route、HEAD 和真实 assets 均可用，
  缺失 asset 保持 404。
- 启动时完全无 build、只有 index 或只有 assets 时，`frontend_ready` 均为
  false；普通前端 GET/HEAD 返回 503，API health/404/405 保持原行为。
- 完整构建中入口引用的哈希 JS/CSS 均存在时，root、client route 和两个资源
  同时可用；缺失 JS、缺失 CSS、空 assets、仅有陈旧文件或没有本地脚本入口
  时均拒绝构建。
- 资源 URL 的 query 和 fragment 不影响磁盘校验；外部 HTTPS、protocol-relative
  与 data URL 不触发网络访问，也不能代替必需的本地脚本入口。
- 明文 `..`、百分号编码目录段和编码斜杠形式的路径逃逸均拒绝构建，即使
  `assets` 外部的目标文件确实存在也不会读取。
- app 启动时若缺少一个入口引用资源，补齐该文件后同一 app 的 root 与
  client route 仍保持 503，`/assets` 仍未挂载；重新调用 application factory
  后，root、client route 和所有引用资源才整体恢复为 200。
- 无法按 UTF-8 安全读取的 `index.html` 会拒绝构建并返回明确 503。
- 资源属性收集覆盖大小写不敏感的单 URL 与多候选 URL 属性；参数化验证
  `img[src]`、`source[srcset]`、`video[poster]`、`object[data]`、SVG
  `use[href/xlink:href]`、`imagesrcset` 及未知标签的资源属性。
- 小型 `srcset` 解析器验证每个候选 URL，支持 `1x`/`2x`、`400w`/`800w`、
  query、fragment 及 data URL；空候选、多 descriptor、非法 descriptor
  或超出安全边界时保守拒绝构建。
- 本地入口 JS、CSS、SVG 或图片任一为零字节时均拒绝构建且不挂载
  `/assets`；文件补全后同一 app 仍保持 503，重建 app 才恢复。
- URL 分类测试覆盖外部方案、protocol-relative URL、根绝对 `/assets/`、
  `/assets/` 外的根本地 URL 和 route-relative URL 拒绝、单次和双重编码
  点段、点段位于 `/assets` 之前、编码斜杠、反斜杠、控制字符、非法
  percent escape 和长度上限。
- 参数化回归确认 `assets/app.js`、`./assets/app.js` 和
  `../assets/app.js` 不能作为入口，route-relative 图片和样式也会使构建
  unavailable；合法根绝对构建在嵌套客户端路由继续返回 SPA 和根路径资源。
- `/styles.css`、`/logo.svg`、`/favicon.ico` 和
  `/manifest.webmanifest` 即使存在于临时 dist 根目录也会拒绝构建；
  srcset 中任一 `/assets/` 外本地候选同样拒绝。
- 含非法根本地引用的 app 启动后，即使重写 index，同一快照仍保持 503；
  重新 create_app 且 index 只引用合格 `/assets/` 后才恢复 200。
- production smoke 解析真实 Vite `dist/index.html`，断言本地构建资源均为
  根绝对 `/assets/...`、逐项可返回非空 200，且真实构建仍被 readiness
  接受。
- `frontend/index.html` 没有默认 `/vite.svg`、favicon 或 manifest；
  `frontend/public/` 不存在，因此无需删除或迁移默认根资源。源码入口
  `/src/main.tsx` 由 Vite build 转换为 production `/assets/...`。
- M0 明确不解析 `style` 属性、`style` 标签或 JavaScript 字符串中的 URL；
  这些边界由函数注释和回归测试锁定。

## 自动验证结果

| 命令 | 日期 | 最终结果 | 实际结果 |
| --- | --- | --- | --- |
| `cd frontend && npm run lint` | 2026-07-30 | 通过 | 退出码 0，无 warning |
| `cd frontend && npm run typecheck` | 2026-07-30 | 通过 | 退出码 0，strict TypeScript 无错误 |
| `cd frontend && npm run test` | 2026-07-30 | 通过 | 1 个文件、4 个测试通过 |
| `cd frontend && npm run build` | 2026-07-30 | 通过 | Vite 8.1.5 构建成功，生成 `frontend/dist/` |
| `cd backend && uv run --no-sync ruff check app tests ../scripts/smoke_production.py` | 2026-07-30 | 通过 | `All checks passed!` |
| `cd backend && uv run --no-sync pytest tests/unit/test_frontend_readiness.py -q` | 2026-07-30 | 通过 | 51 个 srcset 解析与三态 URL 分类单元测试通过 |
| `cd backend && uv run --no-sync pytest tests/integration/test_frontend_serving.py -q` | 2026-07-30 | 通过 | 57 个构建完整性、根本地资源拒绝、生命周期、嵌套路由与静态路由定向回归测试通过 |
| `cd backend && uv run --no-sync pytest` | 2026-07-30 | 通过 | 119 个测试通过，无 warning |
| `cd backend && uv run --no-sync pytest tests/api` | 2026-07-30 | 通过 | 7 个测试通过 |
| `cd backend && uv run --no-sync pytest tests/integration` | 2026-07-30 | 通过 | 57 个测试通过 |
| `cd backend && uv run --no-sync python ../scripts/smoke_production.py` | 2026-07-30 | 通过 | 真实 Vite build 只含 external 或已验证的根绝对 `/assets/...` 引用，所有本地引用均返回非空 200；版本、API/client 边界与缺失资源 404 断言通过 |
| `./scripts/verify.sh` | 2026-07-30 | 通过 | 前端 4 项、后端 lint、55 unit、7 API、57 integration 与 production smoke 全部串行通过；未执行依赖同步 |
| `git check-ignore --no-index ...` | 2026-07-30 | 通过 | 6 个 dotenv 路径被忽略，4 个 `.env.example` 路径被保留 |
| `git diff --check` | 2026-07-30 | 通过 | 无空白错误 |

验证前后锁文件 SHA-256 保持一致：

- `backend/uv.lock`：
  `16588d99d5e7fdace8cbe67b27fefe1bb9da605398b20e665843099363104f58`
- `frontend/package-lock.json`：
  `1976dc24555fbb79cc091b117de254eda77091214f47d72c24a913ef7e4792fb`

### 首轮失败与修复记录

- 后端 lint 首轮发现 4 处 `E501` 行宽错误；已换行并复测通过。
- pytest 首轮无法从入口脚本导入 `app`；已在 pytest 配置中显式加入后端项目根目录并复测。
- FastAPI 当前版本不接受 `FileResponse | JSONResponse` 作为推断 response model；已对 SPA fallback 显式设置 `response_model=None` 并复测。
- Starlette 对旧 `httpx` 兼容层发出弃用警告；已改为其当前要求的 `httpx2` 并完成无警告复测。
- Codex 限制沙箱内的 TestClient 阶段出现挂起；同一统一命令在获批的常规进程权限下 20.65 秒完整通过。这是执行沙箱限制，不是项目运行失败。
- 新增路径逃逸测试首轮把 TestClient 规范化后的明文 `..` 请求误断言为
  `/assets` 404；构建完整性检查本身已正确返回 false。测试已改为直接断言
  app 保持 503、`/assets` 未挂载且外部文件内容未返回，随后完整复测通过。

## 手工验收结果

环境：Ubuntu 22.04.5、Linux 6.8.0-1060-gcp、Google Chrome 149.0.7827.114 headless。

1. 启动 FastAPI 和 Vite，Chrome DOM 实际显示“后端正常”；通过。
2. 停止 FastAPI、保留 Vite，Chrome DOM 和 390px 截图显示“后端不可达”；通过。
3. 360px、390px、430px 分别生成并检查截图；卡片均在视口内，无内容裁切或可见横向溢出；通过。
4. 仅启动构建后的 FastAPI，请求 `/` 和 `/m0/client-route`；均返回 200 和相同入口 HTML；通过。
5. 请求 `/api/health`；返回稳定健康 JSON；通过。
6. 请求 `/api/not-found`；返回 404 JSON，不含前端入口；通过。
7. 验收结束后关闭 Uvicorn、Vite 和 Chrome；未留下相关进程；通过。

宿主机未安装中文字体，因此 headless 截图中的中文显示为方框；DOM 中的中文文本和值均正确。这是验收宿主环境限制，不是应用 CSS 溢出。真实 iOS Safari 和 Android Chrome 尚未测试，留待发布里程碑的真实设备验收。

## 当前已知问题

- 最新代码审查提出的 `/assets/` 外根本地资源问题已通过三态资源合同和
  构建/生命周期回归修复；此前的 route-relative、资源属性、非空文件、URL
  安全、late build 快照、静态资源 404 和 API/OpenAPI 回归保持通过，当前
  没有已知未解决的 M0 自动验证问题。
- 尚未进行真实手机、iOS Safari 或 Android Chrome 验收。
- 当前只有 M0 页面，没有需要测试的软键盘、触摸排序、底部导航或保存表单。
- 高德 Key、实际地点坐标、慢网络、地图失败和目标 VM 尚未验证；这些均不属于 M0。
- Codex 限制沙箱需要额外权限才能稳定运行 FastAPI TestClient；普通项目终端中的统一验证已通过。

## 尚未实现

- Trip、Day、Place、ItineraryItem、DayNote、AlternativeItem。
- 任何 SQLite 业务表、迁移、repository 或 service 层。
- 行程查看、CRUD、插入、排序、跨日期移动、状态、评分和备注。
- 地点库、备选池、地图、高德导航和真实路线。
- JSON 业务导入导出、图片、PWA、Service Worker、GPS。
- 账号、多用户、Docker、systemd、Tailscale Serve 配置和云部署。

## 下一次会话唯一建议任务

对 M0 进行最终定向 review 和人工检查，并由用户在普通终端提交；不开始 M1。
