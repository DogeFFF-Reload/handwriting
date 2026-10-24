# contracts/

前后端、P1–P4 之间的 JSON 约定。改接口先改这里，再改代码；`ios/Tests/TutorCoreTests/ContractTests.swift` 会解码这里的每个文件，字段对不上测试就会失败。

## 通用约定

- **坐标**：一律是 iPad 画布坐标，单位 pt，原点在左上角。`region` 是 `{x, y, w, h, scale}`，`bbox` 是 `[x1, y1, x2, y2]`（两种格式并存是现状，见待定建议 A3）。
- **笔画点**：`[x, y, 时间秒, 压感]`，时间是相对这一笔起点的秒数（`PKStrokePoint.timeOffset`），压感是 `force`。
- **行号** `line_id`：客户端按 y 带状分组生成，格式 `L<自增序号>`，生成后不变，永不复用。几何模式整块区域算一行。
- **版本号** `revision`：建行时为 1，该行每次新增或擦除笔画加 1。客户端收到 `revision` 比当前小的识别结果或批注，直接丢弃。
- **笔画 id**：客户端维护，格式 `s<自增序号>`，永不复用；擦掉后再撤销会拿到新 id。

## 文件

| 文件 | 方向 | 说明 |
|---|---|---|
| `upload.check.json` | App → `/check` | 报告第 6 页的原样示例；`strokes` 是这一行现存的全部笔画，不是增量 |
| `upload.recognize.json` | App → `/recognize` | 走 Flash 时才附 `image`（整行截图 PNG base64），`latex` 不填 |
| `recognition.json` | `/recognize` → App | 识别结果，带回 `line_id`、`revision` |
| `annotation.direct.json` | `/check` → App | 报告第 6 页的原样示例，第一版用 |
| `annotation.ok.json` | `/check` → App | 改对后的批注；第二幕据此显示极值点和切线 |
| `annotation.socratic.json` | `/check` → App | 后续再开；不下发 `expected_latex` |
| `scene.function.json` | `/function` → App | 函数场景，`terms` 引用 `params`（A1 写法） |
| `scene.function.literal.json` | `/function` → App | 函数场景，`terms` 写死系数（A1 之前的写法），P2 两种都能吃 |
| `scene.geometry.json` | `/geometry` → App | 几何场景：点、对象、关系 |
| `error_codes.json` | P4 ↔ P3 | `errors[].kind` 的全部取值和每个码的说明样例 |

## 本轮新增 / 恢复的字段

| 字段 | 所在 JSON | 含义 | 变更 |
|---|---|---|---|
| `line_id` | 上传、识别结果、批注 | 客户端按 y 带状分组生成的行号，生成后不变 | 新增 |
| `revision` | 上传、识别结果、批注 | 该行的版本号，客户端丢弃版本号更小的结果 | 新增 |
| `trigger` | 上传 | `pause`（只识别）、`auto_check`（条件 a）、`double_tap`（条件 b） | 新增 |
| `removed_stroke_ids` | 上传 | 自上次请求以来该行被擦掉的笔画 | 新增 |
| `feedback_mode` | 批注 | `direct`（第一版）或 `socratic`（后续） | 新增 |
| `explanation` | 批注 | 按错误码套模板生成的一句说明 | 新增 |
| `expected_latex` | 批注 `errors[]` | 正确项，只在 `direct` 模式下下发 | 恢复 |

`hint_url`：`direct` 模式下是可选的 Max 润色说明流，`socratic` 模式下是反问流，形状不变（SSE，`data:` 每次推一小段文字，结束推 `event: done`）。

## 接口

| 接口 | 作用 | 负责 |
|---|---|---|
| `POST /recognize` | 整行笔画 + 截图 → 识别结果（Flash 后备） | P3 |
| `POST /function` | 函数行 → 函数场景 | P4（Server 先给假数据） |
| `POST /check` | 推导行 → 批注 | P4（Server 先给假数据） |
| `POST /geometry` | 几何草图 → 几何场景 | P3 / P4（Server 先给假数据） |
| `GET /hint/{id}` | SSE，逐字推送润色说明或反问 | P3 |
| `GET /replay`、`POST /replay` | 查看 / 切换回放模式 `off`、`auto`、`always`、`record` | P3 |

## 需要和 Swift 方案原文核对的地方

本目录是按《开发方向报告》写的。报告只写了相对《Swift 原生 48 小时方案》的改动，原方案里的函数 / 几何场景 JSON 没有出现在报告中，`scene.*.json` 是按报告第 9、11 页的描述（`terms`、`params`、A1 的 `{"param":"b","pow":1,"sign":-1}`）和旧版方案的几何场景重建的，开工时请对照原文再定一次。
