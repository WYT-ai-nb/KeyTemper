# KeyTemper Studio 0.2.1 评委验收说明

KeyTemper 把 Scala 音阶（SCL）和键盘映射（KBM）应用到 MIDI 乐曲。音乐制作者可以把转换后的 MIDI 交给独立软音源播放，也可以直接导出 WAV。此次复验的本地标签为 `v0.2.1-local`，源码提交为 `e99ac176d796d2f8f345bb88c75614103f275d9b`。下列结论绑定到这份软件。

[项目完成说明](completion.md)可用于填报完成情况，下文提供复演步骤和逐项证据。

## 用一个键核对整条工作流

完整包名为 `KeyTemper-0.2.1-offline.zip`，SHA-256 为 `325cdc2382d8c1b8518ad22016d8bac15d4c67bf50bb947c143aa4fe65f672d3`。将它解压到新目录，使用 Node 24 在解压根目录运行以下命令。每次复跑请用新的解压目录，工具会保护已有输出文件。也可直接用桌面 Edge 打开 `KeyTemper-Studio.html`，用内置短句切换十二平均律和 31 平均律，再点“生成试听 WAV”播放。

```sh
node KeyTemper-Studio.mjs inspect examples/phrase.mid
node KeyTemper-Studio.mjs bend examples/phrase.mid --scl examples/studio31.scl --kbm examples/studio31.kbm --out retuned.mid
node KeyTemper-Studio.mjs pitch-track retuned.mid
node KeyTemper-Studio.mjs render examples/phrase.mid --scl examples/studio31.scl --kbm examples/studio31.kbm --sample-rate 24000 --channels 1 --out phrase.wav
node KeyTemper-Studio.mjs tone phrase.wav --first 15000 --count 3600 --low 300 --high 800
```

原曲有 2 轨、7 个音符，长 3.65 秒。键 69 对应 440 Hz，映射把键 70 放在高出三个 31 平均律级的位置，所以目标为 `440 × 2^(3/31) = 470.527067 Hz`。在生成的 MIDI 中，第二个音符的弯音指令换算为 470.529422 Hz，整首最大量化误差为 0.011814 音分以内。WAV 有 89,760 帧，含释放尾声。最后一条命令取第二个音的稳定片段估频，本次得到 470.618 Hz，复演容差为 1 Hz。可逐条比对退出码、测值和输出文件摘要。[本次七条命令的实测记录](demo-results.json)

接着运行下面两条。第一条把含弯音设置的成品送入默认严格模式，预期返回退出码 2，提示控制器 101，并保持 `rejected.wav` 不存在。第二条比较完全相同的调律，预期成功返回 `changed=0`、`written=false`，且 `changes.syx` 不存在。

```sh
node KeyTemper-Studio.mjs render retuned.mid --out rejected.wav
node KeyTemper-Studio.mjs syx-delta examples/equal.scl --scl examples/equal.scl --out changes.syx
```

## 从演示追到验收证据

M1–M7 对应工程[承诺表](../commitments.md)。正式比对范围待参赛者提供获批文本后确认。

| 项目 | 复核点与判失败条件 | 0.2.1 本地证据 |
|---|---|---|
| M1 解析 | 固定语料中出现拒绝或独立数值对照不一致即失败。 | [5,401 份 SCL、90,563 个音程](../../evidence/compat-0.2-archive.json) |
| M2 键位与频率 | 有声键相对误差大于 (2 × 10⁻¹²)，或误将空键赋频，即失败。 | [独立十进制模型的 6,144 键](../../evidence/compat-0.2-decimal.json) |
| M3 离线交互 | 切换输入后仍可下载旧结果，或网页与 CLI 导出字节不同，即失败。 | [浏览器实际下载和过期任务测试](../../evidence/studio-browser.json) |
| M4 可复现交付 | 任一应用重建字节不一致，或独立下游无法导入、调用六包，即失败。 | [JS 79/79、Wasm-GC 77/77，以及两个后端各 78 项下游工作区测试](../../evidence/studio-release.json) |
| M5 整曲转换 | 独立解码后起止 tick、力度、鼓通道事件及速度或拍号不符，或旋律音误差超过半个弯音量化步长，即失败。 | [361.265 秒公开曲目核对结果](../../evidence/song-stems.json) |
| M6 调律消息 | 消息字节与独立发送端有差异、接收端数值超过报告容差，或零变化时落下空文件，即失败。 | [JZZ 的 8 份消息和 Java 的 1,664 键](../../evidence/mts.json) · [零变化演示](demo-results.json) |
| M7 实际发声 | 导出的 MIDI 在独立软音源中的键间调律变化超过测试容差，或最终 PCM 全零而报告 `has_signal=true`，即失败。 | [Gervill 实际波形](../../evidence/bend-host.json) · [MoonSynth 测频](../../evidence/render-host.json) · [成品 CLI 的静音检查](../../evidence/studio-cli.json) |

已知使用边界包括 SMF 0/1 型和 PPQN 计时。复杂曲目须显式允许简化不支持的原有表情。已测整曲在 15 个通道用尽后生成了 14 份同步 MIDI，共 4,068 个旋律音和 888 个鼓音。每份文件须分别路由到独立音源实例或 MIDI 端口。音频实测覆盖软件音源。其他平台与实体设备的适用范围见[技术复验](../acceptance-0.2.1.md)。

## 正式验收待核对的记录

十二月官网将 MoonBit 主体、公开可追踪的开发历史、可运行示例与测试、本期实质贡献、开源来源和参赛者能解释技术选择列为验收标准。具体日期和执行口径以赛事方后续正式通知为准。[赛事官网](https://moonbitlang.github.io/Hackathon2026/) · [官网对应源码](https://github.com/moonbitlang/Hackathon2026/blob/7d21879969c2b321d3f5deb37d631028272ef935/src/App.tsx#L208-L231)

本地实现共有 6,629 行手写 MoonBit 和 501 行手写 JavaScript。0.1 的单键调律在 0.2 系列扩展为整曲转换与软音源接入。代码、许可和上游参照可分别从[逐文件清单](../../evidence/size-current.json)、[本期工作](../proposal-facts.md)和[许可说明](../studio-licenses.txt)复查。评审时可请参赛者结合键 70 的预测值解释键位映射、弯音量化以及软音源采样为何得到不同精度的结果。

拟用仓库为 `WYT-ai-nb/KeyTemper`。正式提交材料仍需配入获批申报书或赛事确认的变更、实际公开默认分支及提交号、对应 GitHub Actions 运行链接，以及 Mooncakes 实际发布坐标与独立安装结果。CI 与注册表项用于核对本项目的公开交付；正式适用条件以本期验收通知为准。
