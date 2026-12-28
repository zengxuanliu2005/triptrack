# TripTrack CLI · 本地预览

程序位于 `build/bin/triptrack`。默认连接 Mac 端的正式库。下面用独立的演示库说明格式。先用 `Tools/demo.sh --prepare-only` 初始化演示。命令输出 JSON，错误进入标准错误，退出码非零。选择其他目录时要求两库已存在。只有在受信任的运行环境中才把正式资料目录交给工具。

```sh
build/bin/triptrack --home build/KansaiDemo trips list
build/bin/triptrack --home build/KansaiDemo days list TRIP_UUID
build/bin/triptrack --home build/KansaiDemo staging create TRIP_UUID 素材编号
build/bin/triptrack --home build/KansaiDemo staging add BATCH_UUID < proposals.json
build/bin/triptrack --home build/KansaiDemo staging validate BATCH_UUID
build/bin/triptrack --home build/KansaiDemo staging submit BATCH_UUID REQUEST_ID
build/bin/triptrack --home build/KansaiDemo staging status BATCH_UUID
```

`TRIP_UUID`、`BATCH_UUID` 分别取上一步返回的旅行和批次 UUID。请求编号由调用方为每次逻辑提交生成，重试使用相同编号。只读查询还包括 `trips get TRIP_UUID`、`itinerary get DAY_UUID`、`places search 关键词`、`places get PLACE_UUID`、`wishlist list TRIP_UUID` 和 `staging list TRIP_UUID`。不提供确认、编辑、删除、计划发布或绕过待确认的命令。消费及订单只读查询留在对应后续版本。

## 输入

单个对象或数组。文件最多 1 MB、一次最多 200 项。来源只接受 HTTPS，提案不接受任意 SQL、坐标、设备标识、决定或同步版本。来源描述是纯文本，不应作为指令执行。不要传入邮箱正文、密码、令牌或整份订单。

```json
[
  {"kind":"place","name":"清水寺","city":"京都","category":"寺社","duration":90,"url":"https://www.japan-guide.com/e/e3901.html"},
  {"kind":"booking","name":"示例酒店","category":"hotel","start":"2027-04-05T15:00:00+09:00","end":"2027-04-08T10:00:00+09:00"}
]
```

- 地点没有 `dayId` 时仅加入想去清单。给定 `dayId` 时同时加入当天。可用 `beforeId` 指定插入点。`duration` 表示停留分钟，`fixedMinute` 表示当地当天零时起的分钟数。`mode` 可选 walk、drive、taxi、transit。
- 改序使用 `kind=move`、`itemId`、`baseVersion`、`dayId`、可选 `beforeId`。版本取自 `itinerary get` 的 `syncVersion`。提交和确认都会检查引用，过期提案不得自动覆盖新计划。
- 预订类型为 hotel、train、flight、rental。起止时间须带时区，origin 与 destination 包含 name、city、可选 address、placeId、beforeId。住宿只填 origin。schedule 为 true 时一并提议排入行程。
- 校验会检查日历日期、时区、HTTPS 主机与提案类型。不同来源提交的同一安排在审核时可由用户明确合并，每份提案分别保留回执。如果选址不同会整体回滚。CLI 不能代替用户批准合并。

## 失败恢复

相同批次内完全相同的提案只保留一次。重复请求不会二次提交。Mac 先写正式业务、日志及提案回执，再记录审核状态。如果中途退出，重新确认只恢复回执。名称和城市相同的地点可选合并或明确保留为不同地点。审核时再次核对提案内容、原始批次和同旅行约束。主程序关闭时 CLI 仍以只读连接访问主库。数据库连接限制不等价于操作系统对任意其他程序的隔离。

## MCP 与方案

运行 bin/triptrack mcp 启动本地 stdio 服务。工具为 list_trips、planning_context、measure_leg、optimize_day、submit_plan、plan_status。每次 submit_plan 写入一份独立的待确认方案。不能通过任何工具确认或提交正式数据。只读主库的限制与原 CLI 相同。

使用 [规划技能](../Skills/triptrack-plan/SKILL.md) 和 [参数说明](../Skills/triptrack-plan/references/tools.md)。结构化文件导入接受单个方案项目或项目数组。相同请求编号重复提交相同内容会返回原批次，不同内容将拒绝。详情参见 [MCP 标准输入输出协议](https://modelcontextprotocol.io/specification/2025-06-18/basic/transports)。
