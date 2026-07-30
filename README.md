# TripTrack

TripTrack 是一个面向手机的私人旅行行程助手。本仓库当前处于 Iteration 1 的 M0 技术基线阶段，只提供最小前后端应用、健康检查、测试和 production 同源静态服务；尚无旅行领域业务功能。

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

`.env.example` 记录当前支持的安全配置示例。应用直接读取进程环境变量，不会自动加载 `.env`。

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
`127.0.0.1:8000`。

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

该命令假设已完成上述首次安装，依次运行前端 lint、typecheck、tests、production build，后端 lint、unit/API/integration tests，以及针对真实 `frontend/dist/` 的同源 smoke test。所有后端命令均使用 `uv run --no-sync`；验证不会创建或更新虚拟环境、安装或下载依赖、修改锁文件、启动驻留服务、操作 Git 或访问生产数据库。依赖缺失时会立即失败，并提示运行 `npm ci` 或 `uv sync --frozen`。

## 当前未实现

当前没有 Trip、Day、Place、ItineraryItem 等业务模型，也没有行程 CRUD、排序、状态、备注、备选池、地图、高德导航、SQLite 业务表、JSON 业务导入导出、账号、PWA、部署服务或云端配置。这些内容不属于 M0。
