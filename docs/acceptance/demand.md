# 谁需要同时读取音阶和键盘映射

2026 年 12 月 12 日复核。作曲者希望把现有映射批量应用到乐曲，软件乐器需要保证参考键以外的音高也正确。这里用两份公开问题和一次可重跑的历史故障复验说明需求。KeyTemper 的测试由本项目执行，外部作者采用情况尚无记录。

## 作曲者的工作量

2023 年，一位长期在 MuseScore 写微分音作品的作曲者描述了逐个音符调整音分、再复制粘贴的过程。作者希望直接使用已有的 SCL 音阶和 KBM 键盘映射，减少出错。该请求还涉及多映射和 MTS-ESP。KeyTemper 处理其中文件与乐谱转换这一段，输入普通 MIDI 乐谱和两份调律文件，输出可回读的 MIDI 或 WAV。程序在编辑器外运行，所支持的 MTS 消息范围另有说明。[MuseScore #19564](https://github.com/musescore/MuseScore/issues/19564) · [整曲独立解码记录](../../evidence/song-stems.json) · [MTS 范围](../mts.md)

SCL 给出音级之间的音程，KBM 指定每个琴键落在哪一级。相同音阶可以配不同键盘布局，调律软件需要把参考音、周期和键位分开处理。Scala 文件说明和 Surge XT 的使用指南均有这个工作流。[Scala 格式与键盘映射](https://www.huygens-fokker.org/scala/scl_format.html) · [Surge XT 调律指南](https://surge-synth-team.org/surge-xt/microtuning-guide/methods/)

## 用已关闭的 Surge XT 问题复查 128 个键

2024 年的报告给出 Surge XT 1.3.2 上的音高跳变。发帖人起初怀疑 MIDI 60 应为 200 Hz。原始 KBM 和随帖上传的 Scala 频率表均指定它为 400 Hz。维护者追查发现，映射起点在 69 键，参考键在该周期之外，旧实现把其它键算偏了一个八度。只检查参考键会漏掉这个故障。上游已关闭此问题。[原始报告及附件](https://github.com/surge-synthesizer/surge/issues/7822) · [维护者的诊断](https://github.com/surge-synthesizer/surge/issues/7822#issuecomment-2396945658) · [修复记录](https://github.com/surge-synthesizer/surge/pull/7823)

使用原帖的 SCL、KBM 和 Scala 频率表，以 KeyTemper Studio 0.2.1 的 `table` 命令作以下对照。参考表以 Hz 保留六位小数，SCL 的音分值也有舍入。本例采用 0.0001 音分的逐键容差。[实测值与三个附件的 SHA-256](../../evidence/public-tuning-case.json)

| 对照 | 结果 | 失败条件 |
|---|---|---|
| 读取原始两份输入，对照 Scala 表 | 128 键均在容差内。最大误差出现在 7 键，约 0.00004713 音分。61 键为 418.293658 Hz，表中为 418.293659 Hz。 | 缺键、频率无效、60 键偏离 400 Hz 或任一键超差。 |
| 保留参考音和映射内容，把中键从 69 移到 57，恰好一个 12 键映射周期 | 128 个键的结果逐项相同。 | 任一键的频率发生变化。 |
| 对照计算固定同一参考音，却按每键一个 31 等分音级计算 | 61 键得到 409.044574 Hz。仅参考键吻合，其余 127 键均偏离。这份 KBM 的相邻琴键可相差多个音级。 | 对照组未能区分逐级换算与键盘映射。 |

从 [0.2.1 离线包](https://github.com/WYT-ai-nb/KeyTemper/releases/download/v0.2.1/KeyTemper-0.2.1-offline.zip) 解压 `KeyTemper-Studio.mjs`，放入源码树的 `artifacts/`。在仓库根目录使用 Python 3.11 以上和 Node 24 运行以下命令，或用 `--cli` 指定解压后模块的路径。程序只下载并校验三份公开文本，缓存位于 `.work/surge-7822/`。再次运行可删去 `--fetch` 使用已缓存的原件。[复验代码](../../tools/check_public_tuning_case.py)

```sh
python -B tools/check_public_tuning_case.py --fetch
```

## MoonBit 软件能复用哪一段

本次读取 Mooncakes 公开目录 4,410 条记录，在包名、简介、关键词中搜索微分音、调律、SCL、KBM、音阶映射等中英文词组，命中本项目。另以 MIDI、音乐理论和 MoonSynth 检索相邻软件，取回下列五个包的精确版本，复核了 368 份 MoonBit 源码、接口或 Markdown 文件，其中 44 份为接口文件。检索词、版本、归档地址及摘要均可复查。[目录与包清单](../../evidence/music-catalog.json) · [Mooncakes 公开目录](https://mooncakes.io/api/v0/modules)

- [maya0513/music 0.2.0](https://mooncakes.io/docs/maya0513/music@0.2.0) 提供 `midi_to_frequency_edo` 等音高换算接口。上面的 61 键示例说明还需要解释 KBM 才能得出作曲者选择的音级。
- [CAIMEOX/midi 0.1.0](https://mooncakes.io/docs/CAIMEOX/midi@0.1.0)、[hyl-star/moonsic 0.1.0](https://mooncakes.io/docs/hyl-star/moonsic@0.1.0) 和 [moonbit-music-theory 0.1.2](https://mooncakes.io/docs/Zcxssxx/moonbit-music-theory@0.1.2) 已提供乐谱或 MIDI 读写能力。[moon_sf2 0.1.1](https://mooncakes.io/docs/xiguaAp6y3/moon_sf2@0.1.1) 有 MIDI 与音色库渲染接口。KeyTemper 可以在这些任务之间提供键频表和乐曲重调。

五个包的受检文件均未命中 Scala、KBM、SCL 等格式词。在这些版本的公开接口中，尚未找到接收成对文件、按映射逐键求频的入口。这一判断只覆盖所列版本、文件和搜索词。跨库联用的实测可见 [music 与 audio 联用](interop.md)和 [MoonSynth 适配器](../render.md)。
