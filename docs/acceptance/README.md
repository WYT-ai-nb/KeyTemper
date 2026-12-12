# KeyTemper Studio 0.2.1 评委验收说明

KeyTemper 把 Scala 音阶（SCL）和键盘映射（KBM）应用到 MIDI 乐曲。音乐制作者可以把转换后的 MIDI 交给独立软音源播放，也可以直接导出 WAV。软件基线为 `e99ac17`，公开发行标签 `v0.2.1` 指向 `fd9cb06`。本页增补的实测沿用已发行的命令行工具和库包，结果记录内含输入摘要或依赖版本。

正式申报书、完成情况和逐轮复核结果可分别查阅。下文提供复演步骤和逐项证据。[一页申报书](KeyTemper-项目申报书.md) · [项目完成说明](completion.md) · [五轮自审](five-reviews.md)

**增补复核。** 公开提交 `b53e774` 把历史核验、Surge XT 附件复测和 Mooncakes 三库联用接入 GitHub Actions。托管 Ubuntu 从完整仓库和公开输入独立运行，所有步骤通过。下文另标明本机音源复验的环境。[增补提交](https://github.com/WYT-ai-nb/KeyTemper/commit/b53e774699c24ba5b892d360b8f616ff68b0a17d) · [成功的公开运行](https://github.com/WYT-ai-nb/KeyTemper/actions/runs/48923357674)

## 评委可独立复查的四个问题

| 复查目标 | 操作和判据 |
|---|---|
| 谁在何时做了哪些工作 | 对照 [16 次原始提交与署名](history.md)，完整克隆可用 `python -B tools/verify_history.py --online` 核对公开版本、两次 CI 和发行附件。 |
| 用户是否真的遇到过这个问题 | [作曲者需求及历史故障](demand.md)附公开原帖。用 Surge XT 用户的原始音阶、映射和 Scala 参考值逐键对照。只测 400 Hz 参考键会漏掉错误。 |
| 能否与 MoonBit 现有音乐库一起用 | 在全新工程从注册表解析三个包，输入乐谱和同一份 SCL，换用两份 KBM，检验指定键的差别。[双后端联用证据](interop.md) |
| 遇到已有弯音和通道耗尽怎么办 | 用[复演手册](walkthrough.md)演示严格拒绝、调律程序选择和独立分轨。Gervill 的结果有两个通道和四个测量窗口组，可逐项对比。 |

以上案例和联用试验反映了公开需求与技术可用性。联用由本项目发起，目前没有上游团队采用本库的确认记录。

## 用一个键核对整条工作流

下载 [KeyTemper-0.2.1-offline.zip](https://github.com/WYT-ai-nb/KeyTemper/releases/download/v0.2.1/KeyTemper-0.2.1-offline.zip)，SHA-256 为 `325cdc2382d8c1b8518ad22016d8bac15d4c67bf50bb947c143aa4fe65f672d3`。将它解压到新目录，使用 Node 24 在解压根目录运行以下命令。每次复跑请用新的解压目录，工具会保护已有输出文件。也可直接用桌面 Edge 打开 `KeyTemper-Studio.html`，用内置短句切换十二平均律和 31 平均律，再点“生成试听 WAV”播放。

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

## 公开发行与验收依据

十二月官网将 MoonBit 主体、公开可追踪的开发历史、可运行示例与测试、本期实质贡献、开源来源和参赛者能解释技术选择列为验收标准。具体日期和执行口径以赛事方后续正式通知为准。[赛事官网](https://moonbitlang.github.io/Hackathon2026/) · [官网对应源码](https://github.com/moonbitlang/Hackathon2026/blob/7d21879969c2b321d3f5deb37d631028272ef935/src/App.tsx#L208-L231)

本地实现共有 6,629 行手写 MoonBit 和 501 行手写 JavaScript。0.1 的单键调律在 0.2 系列扩展为整曲转换与软音源接入。代码、许可和上游参照可分别从[逐文件清单](../../evidence/size-current.json)、[本期工作](../proposal-facts.md)和[许可说明](../studio-licenses.txt)复查。评审时可请参赛者结合键 70 的预测值解释键位映射、弯音量化以及软音源采样为何得到不同精度的结果。

公开仓库默认分支为 `main`。发行工程提交 `65007b0` 已在 GitHub 托管 Ubuntu 24.04 上通过全部 CI 步骤。当前分支后续运行可在工作流页按提交核查。[发行提交](https://github.com/WYT-ai-nb/KeyTemper/commit/65007b0f1350c920293c32eb5686fe2154f3742c) · [对应成功运行](https://github.com/WYT-ai-nb/KeyTemper/actions/runs/48845684543) · [main 分支 CI](https://github.com/WYT-ai-nb/KeyTemper/actions/workflows/test.yml?query=branch%3Amain)

软件开发者可在独立工程执行 `moon add WYT-ai-nb/keytemper@0.2.1`。公开安装的 62 个文件与发行候选逐项一致，联合调用六包的测试和 README 示例在 JS 与 Wasm-GC 上各通过 2/2。赛方正式核对时，项目范围仍以实际获批申报内容为准。[公开库包](https://download.mooncakes.io/user/WYT-ai-nb/keytemper/0.2.1.zip) · [注册表安装实测](../../evidence/registry-install-0.2.1.json) · [复验步骤](../mooncakes.md)
