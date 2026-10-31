# 捕获层来源

> 行为参考。版本与能力以 `module/bin/rdoc-layer.sh`、`tools/BUILD_INFO.json` 和实际 `status.layer_selection` 为准。构建见 [BUILD.md](../guides/BUILD.md)。

设置中的捕获层来源只有两种：bundled 使用随模块分发的 fork；extended 使用 Android 设备安装的 RenderDocCmd ARM64 层。来源选择要求所有目标解除附加、主进程及子进程退出、控制连接断开。来源切换不自动重启游戏。

## 命令与状态

```
rdoc.sh layer scan
rdoc.sh layer status
rdoc.sh layer select bundled
rdoc.sh layer select extended
rdoc.sh layer select extended org.renderdoc.renderdoccmd.arm64
```

`layer_selection` 包含所选 source/package/version/input/sha256、available/reason/locked、features、effective_trigger_mode 和实际 deployments。顶层 features 描述当前生效层：有部署记录时按部署 hash，未部署时按所选来源，非法来源为 false；deployments[].features 逐目标报告实际部署能力。完整 status 和 control 响应使用完整记录；overview 保持轻量，不读取 SO 哈希或解压 APK，只检查来源是否存在，最终是否可注入以附加前完整校验为准。

scan/status 不保存配置、不生成暂存文件、不连接游戏。无候选允许保存 extended，但附加明确失败。一个有效候选可自动选择；多个候选需指定包。已选择的包卸载后不自动换用其他包，也不回退 bundled。

附加前每次重新解析 pm 安装路径，优先取已解压 native library，否则检查 base/split APK 的准确 ARM64 条目。独立 rdoc-layer 工具不 dlopen 外部库，检查 ELF64 AArch64 与 Vulkan/GLES 导出，支持 stored/deflate APK，检查 CRC、边界、重复条目及大小上限。JSON 中的 sha256 始终对应 SO 内容，APK 源文件变化另用整体哈希和属性检测。

复制／提取后再次核验来源属性、哈希、包版本及 APK 清单。验证好的 SO 以内容哈希存放于 Root 私有 layers 目录；一次多目标部署固定使用同一副本。旧暂存库不能代替当前来源。目标目录的 parasite-layer.conf 记录实际来源、包版本及 SO 哈希，随部署事务备份、恢复和清理。

## 能力矩阵

| 能力 | bundled | 外部未知构建 |
| --- | --- | --- |
| 属性截帧 | 支持 | 未确认，禁用；自动模式使用 socket |
| 层内文字显示／隐藏 | 支持 | 未确认，禁用 |
| 短入口 Hook 策略／专用诊断 | 支持 | 未确认，禁用 |
| 实时连接、API、窗口数量与轮换 | 协议 9 握手后启用 | 协议 9 握手后启用 |
| 投送名称、归集、导出、分享 | 支持 | 支持 |

外部内容哈希等于内置已知构建时复用能力。其他外部构建不凭包名、版本或字符串标记宣称支持 fork 扩展。禁用项目保留灰色名称及说明，模块命令同时拒绝写入。已有 prop/overlay/hook 偏好保留；实际生效值按当前层能力计算，切回 bundled 恢复偏好。已连接会话始终绑定 socket，不回退全局属性、不重发变更请求。

协议兼容性在实际握手时确认，当前只支持协议 9。未连接显示待验证；不兼容返回明确升级／兼容错误。RenderDocCmd 来源不代表官方身份。官方缺少 fork 的 Hook 或句柄修复时，部分游戏仍可能无法捕获。

rdoc-capture 继续加载内置匹配库，不随 extended 改变。外部捕获的缩略图／回放可能存在版本兼容限制，失败必须显示错误，原始文件和按字节导出不受影响。

每次发布保存源码、设备配置／状态、同签名同 versionCode 基线回滚 APK、模块及 Root 状态归档，并按清单备份全部 RDC。验收仅删除本轮夹具和产物，复核已有 RDC／Download 哈希，恢复原目标与服务。回滚脚本默认仅核对；显式 --apply 才恢复基线。
