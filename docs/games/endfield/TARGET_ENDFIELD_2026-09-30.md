# 终末地 Vulkan 捕获修复

2026-09-30，设备 HA29QMVJ，Android 15 / API 35，Adreno 830。
目标 `com.hypergryph.endfield`，版本 1.5.3 / 50，Unity 引擎。

## 原因与修改

旧版附加部署成功，`rdoc.sh launch` 也能启动游戏；SO 出现在进程 maps，控制 socket 正常。
但系统 `vkCreateInstance` 是短入口，现有 interceptor 无法重写足够指令，日志报告
`End of function reached after 8 byte when rewriting 12 bytes`。
Unity 通过 `vkGetInstanceProcAddr` 取得 create 函数，原有只针对 create 名称的 PLT / dlsym
回退没有覆盖这条路径。日志没有渲染实例的 VKINJECT / capture layer 初始化记录，socket 截帧返回 NO_CAPTURE。
因此，“SO 已载入 / 已附加”不能单独证明渲染实例进入了捕获层。

RenderDoc 现在注册 loader 的 `vkGetInstanceProcAddr` hook。全局查询 vkCreateInstance
返回现有注入 wrapper，查询函数自身返回 wrapper；非空 instance 查询仍交给原 loader，保留实际层分派链。
即使这两个短入口的 inline hook 均失败，PLT / dlsym 回退也能覆盖 Unity 的全局查询路径。
修复后日志出现 `app='Endfield' engine='Unity'` 的 VKINJECT 和捕获层初始化，画面显示层内 overlay。
严格句柄守卫、帧生成禁用行为、捕获格式与 App 权限未改动。

源码提交：RenderDoc `dba8fba01dd148b6f1386b750a1f9c1f8f3c0e8c`
（`fix: 补齐全局 Vulkan 入口查询以支持终末地截帧`）。

## 实机验证

| 场景 | 结果 |
| --- | --- |
| 旧 SO / 冷启动 | 游戏可运行，SO / socket 存在，NO_CAPTURE，无层 overlay |
| 新 SO / 冷启动 | Unity 渲染实例实际注入，overlay 可见，socket 截帧成功 |
| App 按钮 | 请求 `c8c35d73-1084-49be-ba7b-4906fb72586d` 成功，15:06:58.367 至 15:06:59.972，共 1.605 秒，第二份 RDC 生成 |
| 终末地完整回放 | 57 个绘制，执行事件 68 / 238 / 359，读取 9,231,360 字节颜色纹理，PNG 成功 |
| 异环兼容回归 | 层注入 / 属性触发成功，147 个绘制，执行 105 / 850 / 1343，读取 7,430,400 字节，PNG 成功 |
| 缩略图 | App 通过 agent 成功提取终末地第一份产物缩略图 |
| 构建 | ARM64 捕获层构建成功；同工具链重新链接 helper，其字节、哈希及 Build ID 未变 |
| 最终审计 | 模块 ZIP / 设备 / 仓库运行文件逐项一致，APK 哈希一致；配置、属性、目标与 agent PID 恢复 |

本次捕获场景为游戏启动 / 登录画面；没有将角色操作、所有场景或其它 GPU 列为已验证。
PNG 已实际打开检查，内容存在；记录的是交换链原始纹理方向。
未改 Flutter / Kotlin，APK 沿用上一轮已构建、签名并安装的版本。

证据在 `local/endfield/`，交付副本在 `local/release-parasite/evidence/endfield/`。
`gipa-logcat.txt`、`gipa.png`、`gipa-trigger.txt` 对应层注入 / overlay / 第一份截帧；
`app-trigger-agent.log`、`root-agent.log`、`app-after-status.json` 对应实际 App 按钮；
`replay.log` / `replay.png` 与 `nte-replay.log` / `nte-replay.png` 对应完整回放。
审计命令为 `python scripts/validate_vulkan_target.py --package-release`，不会删除 RDC。

## 当前投送版本

- SO：29,098,624 字节，SHA-256 `46d9d76c5c5ececb09590d9a98ad6b3c5a1f1c364fae4f2be6001fa9dcbe1fce`。
- SO / 符号 Build ID：`7f4f95c64e39398c63bb1a1aa46d54a377f291f1`。
- 符号：WSL `/home/danny/build-android-arm64/lib/libVkLayer_GLES_RenderDoc.so.dbg`，387,878,592 字节，SHA-256 `f318f01ecfb94009269a056a20a3ad816566cc9b22896eaf969d8499bb213683`。
- helper SHA-256：`ca7ceec8e1c5d504b9520cce224d7c613ed046ee69486b9a9e63413788dcf154`，Build ID `0bcc77bb651d5826bf45ea0b53d81f4416e5452a`。
- 旧 SO：`local/endfield/layer-before.so`；旧符号：WSL `lib/libVkLayer_GLES_RenderDoc.pre-endfield.so.dbg`。
- 模块仍为 v0.5.0 / API 3，App 仍为 0.2.0+2；最新 ZIP / APK 在 `local/release-parasite/`，哈希见 SHA256SUMS.txt。

运行日志中的 `61ebb957...` 是原 CMake 缓存标签；实际源码与二进制版本以以上哈希、Build ID、提交和 BUILD_INFO.json 为准。
首次 P0–P4 的历史 SO / 回放证据保留在原报告与 `prior-full-audit.json`，不以新哈希替换历史结果。

## 数据与收尾

3 份新增 RDC 均在 `E:\Download\RDCParasite\20260930-endfield\HA29QMVJ\<包名>\media\`，
manifest 记录来源、大小、时间及设备 / PC SHA-256，校验一致：

| RDC | 字节 | SHA-256 |
| --- | ---: | --- |
| 终末地 frame552 | 149,384,685 | `cb16401941c47b3bb21f34955c6783f53762fad46b0d5e82063bb98c65d73e70` |
| 终末地 App 按钮 frame3581 | 149,794,806 | `bc5d028c9ad8c5bf713054035718f38d1a6c8d87fddf9b68123360699bcc2890` |
| 异环回归 frame1873 | 111,448,561 | `b61d40cc93e06fef9d52058a236ba475c0bf5096c60514434484e8f4ea184676` |

没有删除任何 RDC。原 22 份异环产物的大小 / mtime 与此前已验证备份一致；新增产物仍在手机。
结束恢复本轮开始时的终末地配置、已附加状态和属性，两个测试游戏均停止，agent 保持 PID 13773。
App 页面显示终末地、已附加、目标未运行、产物 2；可以点击“启动应用”继续使用，无需重启设备。

截图中 Parasite 自身的系统悬浮窗权限仍为未授权；点击“启动悬浮窗”或“去系统授权页”可授权。
这项权限控制操作小球，不控制游戏内 RenderDoc 文字 overlay。本轮保持用户原权限设置。
