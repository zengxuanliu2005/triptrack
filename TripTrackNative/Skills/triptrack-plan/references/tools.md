# TripTrack 本地工具

- list_trips 接受空对象，返回 trips 和 selected。旅行 ID 在 uuid 中。
- planning_context 接受 trip 和可选的 city。city 仅筛选全局收藏。mustVisit 内为收藏 UUID。stops 中的 uuid、syncVersion、dayId 供移动命令使用。
- measure_leg 查询一段有方向的真实地图耗时。from 和 to 分别传入 {"placeId":"已有的 UUID"} 或 {"city":"南京","name":"南京博物院"}，mode 为 walk、drive、taxi 或 transit。只查询与本次规划相关且允许发给地图的地点，打车采用驾车估算。查不到时标为未知。
- optimize_day 接受 start、visits、minutes 和可选 first、last。时间均为当地零点后的分钟数。矩阵按 visits 顺序，行出发、列到达。每站提供 id 和 duration，可选 earliest 与 latestEnd，后者是最晚离开时间。固定预约同时提供 earliest 与 earliest + duration 所对应的 latestEnd。
- submit_plan 接受 trip、title、request 和 items 数组。返回批次 uuid。每批 1 到 200 项。相同 request 只能重放相同内容。
- plan_status 接受 batch。

## 方案项目

place 要求 name 和 city。优先使用已核实的收藏并附带 placeId，名称和城市须与该收藏一致。安排进当天需给出 dayId，未提供则只收藏。可选 address、category、duration、fixedMinute、mode 与 beforeId。mode 为 walk、drive、taxi 或 transit。beforeId 省略表示当日末尾。

move 要求 itemId、baseVersion、dayId，可选 beforeId，引用已有计划中的站点 UUID。

booking 要求 name、category、start、end。类型为 hotel、train、flight 或 rental。origin 和 destination 均包含 name、city，可选 address、placeId、beforeId。placeId 只能引用已存在且名称和城市匹配的地点。酒店只填 origin。可只保存订单，也可以设置 schedule 为 true，提议把地点排入对应日期。酒店自动安排入住，退房可在订单中单独加入。

地点可选 highlights 字符串数组。每条不超过 30 字，最多 3 项，只填能从来源核实的菜品、特色或拍摄条件。不要传本机路径、图片二进制或陌生图片链接。

所有类型可带简短 evidence 和不含账号凭据的 HTTPS url。禁止传坐标和审批字段。来源文件和私密凭据不应直接复制进 evidence。

一条跨夜航班示例，数据仅为格式测试。

~~~json
{"kind":"booking","name":"示例航班","category":"flight","start":"2027-04-05T23:00:00+09:00","end":"2027-04-06T05:30:00+08:00","origin":{"city":"大阪","name":"关西国际机场 T1"},"destination":{"city":"上海","name":"上海浦东国际机场 T2"},"schedule":true}
~~~
