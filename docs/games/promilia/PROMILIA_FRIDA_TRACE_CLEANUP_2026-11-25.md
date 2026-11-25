# 蓝色星原：旅谣 — Frida 与 RenderDoc 同时启用时闪退

> 目标 `com.manjuu.promilia`（Unity 2022.3.62f3 / Vulkan）。2026-11-25 在 Lenovo TB322FC（Adreno 830，Android 15，KernelSU 3.1.9 + SUSFS）、模块 v0.15.4、Florida frida-gadget 17.6.0 上定位并验证。

## 现象

`set frida 1` 后 `arm` + `launch`，游戏在第 4 秒左右以 `exit_group(0)` 退出。把 Frida 的线程改名绕过第一道之后，进程改为在启动约 25 秒（SDK 登录回调后 0.2–1.2 秒）被 SIGSEGV / SIGBUS / SIGILL 杀死，每次信号不同。只启用 RenderDoc 时同一路径正常。

## 原因

三处独立的问题叠在一起：

1. **线程名（第 4 秒）。** `libmsaoaidsec.so` 的一条线程启动后睡 4.006 秒，醒来读 `/proc/self/task/*/status`，发现 `frida-gadget`、`gmain`、`gdbus`、`gum-js-loop`、`pool-ggbond` 之类的名字就 `exit_group(0)`。Florida 只对 Frida 自己的 `enumerateThreads()` 隐藏这些线程，骗不过直接读 `/proc` 的检查。
2. **libc 里的内联 hook（第 25 秒）。** Frida 启动时在 `libc.so`（`abort`、`_exit`、`sigaction`、`signal`）和 `linker64` 各留一处内联 hook，对应代码页变成 `rwx`。对照实验（gadget 用 script 模式、不带 RenderDoc、不带客户端）：

   | 处理 | 结果 |
   | :--- | :--- |
   | 只改名 | T+22 s 死亡 |
   | 改名 + 按磁盘文件还原 libc.so 的 hook 页 | 存活 50 s |
   | 改名 + 只还原 linker64 | T+22 s 死亡 |

   触发点因此落在 libc.so 的 hook 上。检测代码本身没有逆向，"登录后做代码完整性比对"是按现象做的推测。
3. **引导层被卸载。** Vulkan loader 枚举完调试层就 `dlclose`，linker 在层加载约 22 ms 后 `munmap` 掉整个模块。此前没有影响，因为构造函数返回后层内不再有代码运行；一旦留下监视线程，它回到自己的代码就踩进已取消映射的页。内核探针记录到 loader 线程上的 `munmap`（返回地址在 linker64）和随后落在该地址范围内的 SIGSEGV。交接记录里"延迟加载线程一睡醒就崩"是同一回事，和保护组件如何对待外来线程无关。

## 修复

`module/src/frida_bootstrap.c` 在 gadget 加载后启动一个监视线程，两项行为都是按目标的兼容设置，写入 `parasite-frida.conf`：

- `frida_rename`（默认 `1`）：轮询 `/proc/self/task/*/comm`，把带 Frida / GLib 名字的线程改名为 `Binder:<pid>_<n>`。前 30 秒每 200 ms 一次，之后每 2 秒。
- `frida_unhook=<秒>`（默认 `0`）：在这段时间内把 `libc.so`、`linker64` 里可写的代码页按磁盘文件还原并恢复 `r-x`。

任一生效时，层用 `RTLD_NODELETE` 把自己留在进程内，监视线程才有所在。本目标需要：

```sh
rdoc.sh compat-set com.manjuu.promilia frida_preload libmsaoaidauth.so   # 原有
rdoc.sh compat-set com.manjuu.promilia frida_unhook 20
```

App 里对应「设置 → Frida → Frida 兼容」，三项都可在那里设置。

## 验证

`set frida 1` + `arm` + `launch`，RenderDoc 捕获层与 Frida（listen 模式）同时投送：

| 项目 | 结果 |
| :--- | :--- |
| 进程存活 | 60 s 一轮、3 分钟一轮；默认端口 27042 与滚动端口各测一次 |
| `rdoc.sh target list` | 列出 RenderDoc socket |
| Frida 客户端 attach + 简单脚本 | 通过；会话新建的线程同样被改名 |
| `rdoc.sh trigger` | 产出 29 MB 的 RDC，`RDOC` 头、RenderDoc 1.46、Adreno 830 驱动 |
| `disarm` 后冷启动 | 40 s 正常，无 Frida / RenderDoc 日志，应用 lib 目录无残留 |

## 限制

- 线程改名靠轮询，新线程在最长一个轮询间隔内仍以原名可见。
- `frida_unhook` 窗口内写入 `libc.so` / `linker64` 的任何 hook 都会被清除，脚本里 `Interceptor` 写入的也一样。窗口结束后再写入的会保留，是否被同一检查发现没有验证。
- Frida 自己的信号通知和模块加载通知依赖这几处 hook，开启 `frida_unhook` 后失效。
- 整个修复都在进程内完成，没有用到 KernelSU 的专有特性。
