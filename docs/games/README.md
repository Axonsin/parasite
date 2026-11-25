# 游戏适配记录

针对具体游戏的截帧适配、兼容修复与专项审计。每个游戏一个子目录，新增文档放进对应目录，并更新本表。

| 游戏 | 包名 | 引擎 / 图形 API | 结论 | 文档 |
| :--- | :--- | :--- | :--- | :--- |
| 明日方舟：终末地 | `com.hypergryph.endfield` | Unity / Vulkan | 补全全局入口查询注入后可捕获 | [TARGET_ENDFIELD_2026-09-30.md](endfield/TARGET_ENDFIELD_2026-09-30.md) |
| 绝区零 | `com.miHoYo.Nap` | Unity / Vulkan | 启动退出已修复，3D 场景捕获与回放通过 | [ZZZ_STARTUP_FIX_2026-10-02.md](zzz/ZZZ_STARTUP_FIX_2026-10-02.md) |
| GFL2 | `com.Sunborn.SnqxExilium` | Unity / Vulkan | 短入口与 lazy-memory 修复后场景捕获通过；同文也记录绝区零初期结论与终末地回归 | [GFL2_ZZZ_CAPTURE_COMPAT_2026-10-02.md](gfl2/GFL2_ZZZ_CAPTURE_COMPAT_2026-10-02.md) |
| 碧蓝航线 | `com.bilibili.azurlane` | GLES | 补 `debug.gles.layers` 后 overlay 与截帧可用 | [AZURLANE_GLES_FIX_2026-10-04.md](azurlane/AZURLANE_GLES_FIX_2026-10-04.md) |
| 异环 NTE | `com.hottagames.yh.laohu` | UE / Vulkan | 定位为 AFME SDK 构造未初始化，保留兼容守卫 | [NTE_HANDLE_AUDIT_2026-09-30.md](nte/NTE_HANDLE_AUDIT_2026-09-30.md) |
| 蓝色星原：旅谣 | `com.manjuu.promilia` | Unity / Vulkan | Frida 线程名与 libc hook 触发两次退出，bootstrap 改名并还原后可与 RenderDoc 同时启用 | [PROMILIA_FRIDA_TRACE_CLEANUP_2026-11-25.md](promilia/PROMILIA_FRIDA_TRACE_CLEANUP_2026-11-25.md) |

## 约定

- 目录名用游戏短名（`endfield` / `zzz` / `gfl2` / `azurlane` / `nte`）。
- 文件名用 `<游戏或主题>_<问题>_<YYYY-MM-DD>.md`。
- 跨多个游戏的报告放在主要目标的目录，并在表格「文档」列注明还覆盖哪些游戏。
