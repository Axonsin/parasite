> 当前 v0.7.0 / API 4 行为与接口见 [API_4.md](../reference/API_4.md)。以下保留旧版本说明；文件身份、协议、锁与删除规则以 API 4 为准。

# 产物页合并时间线（2026-10-04）

## 需求

产物页原先按"当前选中目标"筛选产物（`activeCaptures` 只显示 active target 的条目），导出消息卡固定置顶。改为：**全部产物与导出记录合并为一条时间线**，按各自时间戳倒序交错排列，不再按当前应用筛选。

## 实现（App 端为主）

- `parasite.dart`：删除 `activeCaptures` 过滤 getter；status 本就返回全部产物（`mtime` 倒序），页面直接使用。
- `pages.dart`：
  - `CapturesPage` 改为 StatefulWidget，接管原 `ExportCard` 的 1 秒轮询（`exports` + `notificationState`）；
  - 新增 `buildCaptureTimeline(captures, jobs, {modern})`：产物卡（`mtime`）与导出记录卡（`updated`）合并按时间倒序，同秒时导出记录在前（导出必然发生在截帧之后）；导出记录仅 API 3 参与合并，全部显示不限条数；
  - `ExportCard` 拆为无轮询的 `_ExportJobCard`（带 `export-record/<id>` key）；
  - "全部删除"从"仅当前目标"改为**所有已配置目标 + 产物所属包**逐一 `capture delete-all`，与全量展示语义一致；确认文案不变（"所有 .rdc 会被删除"）。
- 模块端配套：`capture_path` 与 `capture delete-all` 的包名校验放宽为仅字符合法性、不再要求在 `TARGETS` 内——时间线会显示后续从配置移除的目标（如终末地、绝区零）的产物，其缩略图 / 导出 / 删除必须仍然可用。路径形状校验（`<包名>/files/RenderDoc/<name>.rdc`、拒绝遍历）不变。

## 测试

- 新增 `buildCaptureTimeline` 排序测试（新旧产物 + 导出记录交错、同秒导出在前、跨游戏不分离）；
- 更新 `widget_test.dart` 三处 `activeCaptures` 用法（改为显式按包名选取，身份/origin 语义断言保留）；
- 模块新增 `test_capture_ops_work_for_packages_no_longer_configured`；7 个 Python 套件、WebUI 12 项、`flutter analyze` + 64 项 `flutter test` 全部通过。

## 实机验收（HA29QMVJ）

- App 覆盖安装（51.7MB），模块 `rdoc-files.sh` 热更新。
- 产物页：38 个产物（碧蓝航线 / IO 卡拉彼丘 / 终末地 / 绝区零）单条时间线倒序混排，统计卡"38 个产物 · 共 13.45 GB"，缩略图全部正常；导出记录按其时间戳沉在列表对应位置。
- 对已不在目标列表的终末地产物执行 `capture thumbnail`：`THUMBNAIL_OK 200 320`，放宽校验生效。
- 文档：APP.md 使用说明、MODULE.md 归集段落同步更新。
