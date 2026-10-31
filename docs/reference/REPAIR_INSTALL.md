# 安装修复（API 4）

> 入口与操作步骤见 [INSTALL.md](../guides/INSTALL.md) 的「安装修复」一节；本文记录状态机、错误码与回滚边界。

Google Play 的流式安装把应用目录挂在 incremental-fs 上：该文件系统拒绝任何文件创建（root 也不例外），附加时层文件无法复制进应用 lib 目录。修复方式是把设备上已安装的 APK 重新喂给 pm install 会话做一次完整覆盖安装——新目录落在普通文件系统上，数据保留、无需重新下载。带 PairIP 启动校验的应用（如 com.studioside.starMain）在安装来源不是 com.android.vending 时会自杀于 `com.pairip.licensecheck.LicenseActivity`，因此非商店来源的重装还必须把安装来源恢复为商店值。

## 命令与状态

```
rdoc.sh repair start PKG      # 预检通过后启动后台 worker，返回 {"job":id,"plan":{...}}
rdoc.sh repair status [JOB]   # 无 JOB 时取最近任务；孤儿 worker 自动改写为 error
rdoc.sh repair cancel JOB     # 仅在阶段边界生效
rdoc.sh repair cleanup        # 清理 7 天前的终态任务与临时目录
```

API 仍为 4，新增 `capabilities.repair_install`。status 的每个 targets[] 项与 overview 的 active target 新增 `install` 对象：`fs`（none|normal|incremental-fs）、`installer`（记录的安装来源包名，无则 none）、`pairip`。完整 status 和 overview 使用完整对象。

探测实现：`install_mount_type` 对 /proc/mounts 做挂载点最长前缀匹配；安装来源解析 `pm list packages -i`；pairip 检测全文件扫描 base.apk 内未压缩的 pairipcore 明文标记（本 ROM 的 dumpsys 不输出组件清单；标记位于文件深部，starMain 在约 93% 处，条目名不含该词，无法用中央目录或前缀扫描替代）。**grep 的退出码语义必须区分**：0=检出、1=干净未检出、2=读取错误、124=超时——读取失败不能当“未检出”，JSON 以 `pairip_unknown:true` 透传给 App（确认框按“可能恢复来源”保守提示），repair-start 预检以 `probe_failed` 中止，worker 在提交前还会对提取出的完整本地 APK 复检一次。探测结果以 `pkg+APK size+mtime` 为键缓存在 `$DATADIR/install-probe.cache`（只缓存干净结果），status 稳态零增量开销；repair-start 始终绕过缓存重新探测，worker 终态时随 status 缓存一并清除（重装不改缓存键但会改写 installer），cleanup 在缓存超过 200 行时整体重置。

## 任务生命周期

任务目录 `$DATADIR/repair-jobs/<uuid>/`：`plan.env`（worker 读的 KEY=VALUE）、`plan.json`（App 展示用）、`state.json`（原子 tmp+mv 写入）、`apks.txt`、`worker.pid`（PID+启动时间）、`disarm.log`、`install.log`、`worker.log`。临时提取目录 `$DATADIR/repair-tmp/<uuid>/`，终态即删。

状态机：`preparing → stopping → extracting → installing → verifying → spoofing(可跳过) → booting(仅恢复时) → done|error|cancelled`。worker 不持 operation 锁（repair-start 只在预检期间持锁）；进行中的任务会让 `arm` 拒绝执行（lib 目录即将被整体替换）。孤儿任务自愈内建于准入检查：repair_active 对每个非终态任务核对 worker.pid 存活，死亡即改写为 worker_died——worker 崩溃或设备重启后不会永久阻塞 arm/repair start，无需用户先手动触发 repair status。worker 在 done/error/cancelled 时主动标记 status-dirty；卸载 worker 拒绝执行。错误码：`repair_not_needed`、`repair_busy`、`repair_no_space`、`disarm_failed`、`spoof_unsupported`、`extract_failed`、`install_create_failed`、`install_write_failed`（写入失败即 `pm install-abandon` 释放暂存空间）、`install_failed:<原因>`（提交失败同样 abandon）、`verify_failed`、`spoof_failed`、`worker_died`。

预检拦截：未安装、非增量安装（不修复正常目录）、截帧进行中、/data 剩余空间 < 2×APK 总大小 + 100MB、PairIP 应用但 ROM 缺 abx2xml/xml2abx（明确失败，不降级——装完 PairIP 应用闪退比不修更糟）。

**来源恢复的判定时机**：重装本身会改写安装来源（root 会话记录 com.android.shell），因此预检只按「是否 PairIP」规划恢复（plan.spoof 表示*可能*需要），worker 在提交之后重新探测 installer——仍是商店来源则直接跳过（不重启框架），不是才动 packages.xml。App 确认框对一切 PairIP 目标显示黑屏警告。

各阶段行为：

| 阶段 | 行为 | 取消 |
| --- | --- | --- |
| stopping | `rdoc.sh disarm PKG` 安全解除（含属性/设置快照恢复）；失败即 `disarm_failed` 中止 | 可 |
| extracting | 逐个 `pm path` 条目 `timeout 900 cat` 提取并校验字节数（incfs 未物化分块会 EIO/阻塞） | 文件间可 |
| installing | `pm install-create -r` → 逐包 `pm install-write -S` → `install-commit`，解析 `Failure [...]`；写失败/提交失败 abandon 会话释放暂存 | **最后检查点在 install-create 之前** |
| verifying | 重新解析 pm 路径，挂载类型必须非增量，root 试写删探针文件 | 不可 |
| spoofing | 提交后先对提取出的完整本地 APK 复检 pairip（失败即 `probe_failed`），再复测 installer ≠ 商店才执行：`stop_framework` **停框架并验证 system_server 退出**（≤45s，超时中止）→ 备份 → abx2xml → awk 重写目标包的 installer/installerUid/installInitiator/packageSource（Play 包在本 ROM 为 packageSource="0"）→ 大小 ±20% 检查 → xml2abx → 原子 mv → `start` | 不可 |
| booting | 轮询 sys.boot_completed ≤180s → 校验 installer；失败则再次停框架（同样验证退出）后**定向回滚**：从提交前已解码的 packages.txt 提取目标 tag 的原始四个来源字段（原始备份是二进制 ABX，不能直接 awk），对当前库按**包名**匹配目标 tag（不依赖属性顺序——伪造写入与 PMS 再序列化的字段顺序不同），只还原这四个字段，期间其他包管理变更原样保留 | 不可 |

`stop` 是不可回退点：进入 spoofing 的停框架段之后取消请求被忽略（取消安装在先会让 PairIP 应用卡在错误来源上，且 repair start 会因目录已非增量拒绝二次修复）。所有停框架等待都以 system_server 进程消失为成功条件，超时一律中止并恢复框架；fail() 的整库恢复只在“已换入且尚未进入定向回滚”的窗口兜底。备份固定在 `$DATADIR/backups/packages.xml.bak-<时间戳>`。

修复完成**不自动附加**（lib 目录路径已变，旧层必然丢失），由用户手动重新点附加。

## App 交互

- **主动预检**：点「附加」先查已加载 status 的 active target install 探测，`fs` 为增量即弹确认框（复制大小、约 2 倍临时空间、PairIP 场景的黑屏警告、数据保留说明），确认后调用 repair start 并进入 1s 轮询。
- **失败兜底**：arm 失败输出含 `install_incremental` 时置 repairNeeded 标记并立即刷新一次 status（fast-control 路径的 withControl 不带 install 探测，会把它清掉），控制页出现「修复安装」横幅；横幅在探测仍为空时合成 `fs=incremental-fs` 的兜底对象，不再静默失效。
- **跨重启恢复**：伪造阶段系统会杀掉本应用进程；worker 状态在模块侧持久，App 重启后 initState / onResume 调 `repair status`（无参取最近任务）重新挂上进度。
- **轮询自愈**：`repair status` 在 Kotlin 侧归为只读（超时不置 needsStatus）；Dart 轮询对连续 3 次查询失败主动刷新一次 status 修复通道状态，并设 30 分钟上限防止 worker 卡死时无限 busy。
- **能力门控**：`capabilities.repair_install` 缺失时确认框退化为升级提示。Kotlin 侧仅 readOnly 白名单包含 repair status；agent 的 dirty 名单按 `$cmd:$2` 只认 repair:start/cancel/cleanup，轮询不击穿 status 缓存。

## 边界与回滚

- 多 split（base + N）全部按 `pm path` 顺序提取，install-write 标签用 base/splitN。
- 卸载模块时若有 repair worker 存活，uninstall.sh 拒绝执行（半途杀 worker 可能把系统留在框架停止状态）。
- repair-cleanup 由维护周期复用 export 的 7 天规则；状态文件一律 tmp+mv 原子写。
- 真机回归：增量+PairIP 全链路（starMain 类）、非增量应用（not_needed）、无 PairIP 的 Play 应用（跳过框架重启）、空间不足、各阶段取消、框架重启期间 App 被杀后恢复、伪造失败回滚。已在 ZUI Android 15 实机验证 562MB/5 APK 任务 6 秒完成。
