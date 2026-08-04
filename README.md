# TripTrack

TripTrack 是一个面向手机的私人旅行行程助手。本仓库当前完成了 Iteration 1
的 M1：在 M0 应用与 production 同源服务基线上，增加了核心 SQLite
持久化、前向 migration 和基础只读 API；尚无旅行编辑页面或写入 API。

## 环境要求

- Node.js 22 与 npm
- Python 3.13
- uv

项目不使用 Docker。前端依赖由 npm 管理，后端依赖由 uv 管理。

## 首次安装依赖

```bash
cd frontend
npm ci

cd ../backend
uv sync --frozen
```

`.env.example` 记录当前支持的安全配置示例。应用直接读取进程环境变量，
不会自动加载 `.env`。`DATABASE_PATH` 默认解析为仓库
`data/travel.db`，`DATABASE_BUSY_TIMEOUT_MS` 默认是 5000。

## 开发运行

先启动后端：

```bash
cd backend
uv run --no-sync uvicorn app.main:app --host 127.0.0.1 --port 8000 --reload
```

再在另一个终端启动前端：

```bash
cd frontend
npm run dev
```

Vite 会将 `/api` 请求代理到 `http://127.0.0.1:8000`。浏览器打开终端输出的本地地址后，页面会显示后端健康状态。

## 前端命令

```bash
cd frontend
npm run lint
npm run typecheck
npm run test
npm run build
```

production build 输出到 `frontend/dist/`。

## 后端命令

```bash
cd backend
uv run --no-sync ruff check app tests ../scripts/smoke_production.py
uv run --no-sync pytest
```

健康检查：

```bash
curl http://127.0.0.1:8000/api/health
```

M1 只读 API：

```text
GET /api/trips
GET /api/trips/current
GET /api/trips/{trip_id}
GET /api/trips/{trip_id}/days
GET /api/days/{day_id}
GET /api/days/{day_id}/itinerary
GET /api/places
GET /api/places/{place_id}
GET /api/itinerary-items/{item_id}
```

应用 lifespan 启动时会按 `backend/migrations/` 中的严格编号执行尚未应用的
前向 SQL migration，并在 `schema_migrations` 中记录版本。重复启动不会
重复应用 migration；当前不提供 down migration。SQLite 文件连接统一启用
外键、WAL 和有限 `busy_timeout`。只有 migration runner 可以创建数据库；
业务读取和 migration status 只打开已有文件，缺失时返回错误而不创建替代
空库。

## Production 同源运行

Production 同源运行顺序固定为：

1. 按“首次安装依赖”完成前后端依赖安装。
2. 先执行前端 production build。
3. 再以单个 Uvicorn worker 启动 FastAPI production 服务。
4. 如果 FastAPI 在 build 前已经启动，build 完成后必须重启该服务。

```bash
cd frontend
npm run build

cd ../backend
APP_ENV=production uv run --no-sync python -m app
```

FastAPI 会在应用启动时一次性检查 `frontend/dist/`、`index.html` 和
`assets/`：入口必须引用至少一个根绝对 `/assets/` module 脚本，且资源型
HTML 属性引用的每个本地资源都必须使用 `/assets/...`、存在、非空、可读并
位于 `dist/assets/` 内。外部 URL 可以存在，但 `/styles.css`、
`/favicon.ico` 等根目录资源和 `assets/...`、`./assets/...` 等
route-relative 资源都会被拒绝；编码和点路径仍会经过安全校验。缺少哈希
JS/CSS 等引用资源的部分构建也会被拒绝。检查通过后，FastAPI 会保留
`/api/*` 给后端，并为非 API 客户端路径返回前端入口。默认只监听
`127.0.0.1:8000`。同一 lifespan 启动过程还会安全创建数据库父目录并应用
待执行 migration；数据库初始化失败时服务不会以半套 schema 启动。

当前 M0 的 production 部署合同是 HTTPS origin 的根路径。Vite 显式使用
`base="/"`；所有 production 本地资源统一位于 `/assets/`。当前不支持
`/favicon.ico` 等独立根目录静态文件，也不支持把同一构建直接挂载到
`/triptrack/` 等任意子路径。

运行中的 FastAPI 进程不会动态发现新构建。不要在 production 服务使用的
`frontend/dist/` 中逐个覆盖文件；应先完成整个 `npm run build`，再启动或
重启 FastAPI。

## 日常统一验证

从仓库根目录运行：

```bash
./scripts/verify.sh
```

该命令假设已完成上述首次安装，依次运行前端 lint、typecheck、tests、
production build，后端 lint、unit/API/integration tests，以及针对真实
`frontend/dist/` 的同源 smoke test。所有后端命令均使用
`uv run --no-sync`；验证不会创建或更新虚拟环境、安装或下载依赖、修改锁
文件、启动驻留服务、操作 Git 或访问生产数据库。后端测试和 production
smoke 均使用独立的临时文件数据库，并断言仓库 `data/` 没有变化。依赖缺失
时会立即失败，并提示运行 `npm ci` 或 `uv sync --frozen`。

## 当前未实现

当前没有行程写入 CRUD、插入或排序、跨日期移动、状态评价流程、每日备注、
备选池、地图、高德导航、JSON 导入导出、云南正式种子、账号、PWA、部署
服务或云端配置。前端仍是 M0 最小应用壳；M2 今日业务页面尚未开始。
