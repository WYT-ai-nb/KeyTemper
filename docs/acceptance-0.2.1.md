# KeyTemper 0.2.1 本地验收复验

复验日期为 2026 年 12 月 12 日，使用 Windows、MoonBit 0.10.17+093cb8f9c、JS 与 Wasm-GC。工程基线为本地 `v0.2.0-local`。候选由 `v0.2.1-local` 对应源码、库包及离线应用组成。从干净提交重跑的命令、实际工具链和成品 SHA-256 见[构建日志](../evidence/studio-release.json)。

## 结论

本地验收覆盖可运行交付物、M1–M7 的功能和明确失败条件。修复了上一版可复现的调律、预览和 MTS 状态问题，并用第三方库验证整曲导出。正式验收仍需核对赛事已批准的申报书、公开仓库默认分支及 CI 和可从 Mooncakes 获取的软件包。项目现有 `local/keytemper@0.2.1` 是本地包名和版本。仓库未配置远端，本轮使用从实测 ZIP 提取的包测试真实下游。附带的自审提示词正文为模板，项目目录中没有获批原文。不能据模板的开头认定本项目已过初审。

[十二月赛事官网源文件](https://raw.githubusercontent.com/moonbitlang/Hackathon2026/main/src/App.tsx)确认当期为十二月，项目验收提交代码、README、测试和可复现演示说明，具体时间以赛事通知为准。Mooncakes 发布和公开 CI 列为[本地验收指南](studio-review.md)要求核对的公开证据，依据当期实际通知确认其适用性。此报告不以其他赛期的行数或日期作为硬门槛。

按与旧版一致的物理行统计口径，0.2.1 有 7,130 行正式实现，其中跨后端 MoonBit 核心库 5,482 行、MoonBit 编写的 JS 接口桥 1,147 行及手写 JS 501 行。逐文件见[统计报告](../evidence/size-current.json)。

## 复验表

| 项目 | 输入和操作 | 成功条件与本轮结果 | 证据 |
|---|---|---|---|
| M1 解析 | 固定 Scala 快照和带控制字符的标题 | 5,401 份音阶、90,563 个音程对照通过。生成器拒绝解析器无法回读的控制字符。 | [Scala](../evidence/compat-0.2-archive.json) |
| M2 调律 | 旧版 9007199254740992 与 9007199254741092 音分案例；正常参考键、稀疏映射和 CSV 往返 | 两个音级仍相差 100 音分。极小间隔旋转若无法保留严格递增则报错。独立十进制模型覆盖 6,144 键，Surge 共同语义覆盖 1,024 键；已知映射差别可重现。 | [十进制](../evidence/compat-0.2-decimal.json) · [Surge](../evidence/compat-0.2-surge.json) |
| M3 独立入口 | 把成品迁到新路径，桌面 Edge 断网，导入原创与自选输入 | 6 次二进制下载均与 CLI 相同。换输入会取消过期任务。静音 WAV 显示静音，播放与文件恢复经实际浏览器验证。 | [Edge](../evidence/studio-browser.json) · [CLI](../evidence/studio-cli.json) |
| M4 分发 | 从干净源码构建，逐字节比较四个应用文件；另取提取的纯库构建独立下游 | JS 79/79、Wasm-GC 77/77；纯库有 62 个文件，下游双后端各 78/78，并调用六包，包括独立分轨及带统计的 WAV。所带示例原创，参考乐谱、工具和系统音色库均留在缓存。 | [干净构建](../evidence/studio-release.json) · [许可](studio-licenses.txt) |
| M5 音符与计时 | 正式 CLI 处理 361.265 秒公开乐曲和两份 16 MiB 临界文件 | 单个接收器仍正确拒绝 15 通道耗尽。使用独立接收器时生成 14 份同步 MIDI，核对 4,068 个旋律音、888 个鼓音、432 项速度及拍号事件。实测旋律音的最大量化误差低于 0.01182 音分。 | [分轨](../evidence/song-stems.json) · [16 MiB](../evidence/midi-boundary.json) |
| M6 MTS 隔离 | 两个设备写同一程序，错误分片，过长程序名，真实软件解析 | 未选设备时不合并两份状态。非法写入不破坏正式程序，分片失败后必须重置。8 份消息与 JZZ 字节相同，Java 验证 1,664 键。 | [MTS 对照](../evidence/mts.json) · [行为约束](mts.md) |
| M7 WAV 和下游音源 | 超带宽、零增益、复音不足的 WAV；Gervill 读取正式弯音 MIDI；独立 MoonSynth 接入 | 合成报告区分计划音符与产生的实际 PCM。Gervill 两键音高变化误差分别为 0.0683 和 0.0409 音分，MoonSynth 的同键对照波形频率分别为 466.163800 和 470.527138 Hz。测试覆盖软件音源。 | [WAV](../evidence/render.json) · [Gervill](../evidence/bend-host.json) · [MoonSynth](../evidence/render-host.json) |

## 最短复查路径

解压完整离线包，桌面 Edge 打开 `KeyTemper-Studio.html`，切换两套调律并点“生成试听 WAV”。同目录有 Node 24 CLI 和原创示例。每次生成应使用尚不存在的目录或文件。

```sh
node KeyTemper-Studio.mjs inspect examples/phrase.mid
node KeyTemper-Studio.mjs stems examples/phrase.mid --scl examples/studio31.scl --kbm examples/studio31.kbm --out parts
node KeyTemper-Studio.mjs render examples/phrase.mid --gain 0 --out mute.wav
node KeyTemper-Studio.mjs wav-info mute.wav
```

第二条命令的清单声明各文件须分别路由到独立的音源实例或 MIDI 端口。最后两条应显示静音。解压源码后先按 README 构建，再运行 `python -B tools/check_midi_boundary.py` 查看两个合法长文件和两种错误的复验结果。用固定公开输入复跑整曲需要先运行 `python -B tools/check_smf.py --fetch`，再运行 `python -B tools/verify_stems.py`。公开乐曲只用作对照数据。本轮整曲保留调律目标、起止时间、力度、速度和拍号，用户须显式接受简化原曲中的不支持控制消息和表情，且分别路由。实体 MIDI 设备的响应仍待设备实测。
