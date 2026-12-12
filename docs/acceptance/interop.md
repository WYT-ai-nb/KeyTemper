# 同一份 MIDI 换键盘映射后，音高会怎样变化

作曲者想用普通 12 键键盘弹奏 31 平均律。一个八度里有 31 个可选音级，必须决定落在每个键上的音级。Scala 用 SCL 定义音阶，用 KBM 指定键位。一些合成器也能直接加载这对文件。使用已有乐理库编写乐句时，KeyTemper 可以把这份映射应用到整份 MIDI，再把声音交给独立程序检查。[Scala 对映射的说明](https://www.huygens-fokker.org/scala/scl_format.html) · [Surge XT 调律指南](https://surge-synth-team.org/surge-xt/microtuning-guide/methods/)

## 为何只改一份 KBM

固定 Surge 测试集的 `31edo.scl`，参考键 A4 固定为 440 Hz。用 `maya0513/music` 将 A4、B♭4、G♯5、A5 四个音名编码成 SMF 0 乐句，每音 96 tick，力度 90。两份 KBM 都在十二个键内走完 31 级，只有最后一格不同。按键号逐级递增的 31 等分公式则会把 G♯5 放在第 11 级，得到 562.690745 Hz。这个计算适用于一键一级的键盘。给定 KBM 后，公式中的步数应取映射指定的音级。[上游键盘映射](https://github.com/surge-synthesizer/tuning-library/blob/d6fcc08f938cc2ad812b82f83e59e2b4070afdb7/tests/data/31edo_meantone.kbm) · [Studio 映射](../../examples/studio31.kbm)

| G♯5，MIDI 80 | 从 A4 起的级数 | 映射频率 Hz | 弯音 MIDI 回读 Hz | WAV 实测 Hz |
|---|---:|---:|---:|---:|
| Surge 样本 | 29 | 841.514073 | 841.515219 | 841.514217 |
| Studio 样本 | 28 | 822.906964 | 822.902845 | 822.906950 |

其余三个音的两次测量一致。KeyTemper 读取乐谱后分别导出弯音 MIDI 和单声道 PCM16 WAV。MIDI 回读采用 KeyTemper 的音高轨迹接口。WAV 经 `maya0513/audio` 解码，测量程序只取每个音开始后 0.125–0.425 秒的波形，以相邻采样点插值计算上升过零时刻，并用独立库的过零率交叉检查。目标音高按 `440 × 2^(音级 / 31)` 另算。上游文件的音分已经过舍入。[MoonBit 联用示例](../../tools/registry_ensemble.mbt) · [逐音报告](../../evidence/registry-ensemble.json)

## 复跑和失败判据

在项目根目录使用 Python 3.11 以上、Node 24 和项目指定的 MoonBit 工具链。首次复跑需要访问 GitHub API 和 Mooncakes。首行更新本地注册表索引。

```sh
moon update
python -B tools/check_registry_ensemble.py
```

脚本在新目录只放消费者源码、三个公开模块的版本声明和输入数据。用 `moon tree --json` 确认三个依赖均来自注册表，逐文件对照有固定 SHA-256 的公开 ZIP，共 62 + 37 + 64 个文件。JS 与 Wasm-GC 各跑一次。2026-12-12 在空索引、空包缓存和未登录的独立环境重跑，生成的报告与本页报告字节一致。加 `--report my-result.json` 可另存结果。[验证脚本](../../tools/check_registry_ensemble.py) · [工具链说明](../ci.md)

- 任一音的起止 tick 或力度改变、弯音误差达到 0.013 音分、实测偏差达到 0.02 Hz 或两个后端的频率保留六位小数后不一致，检查失败。
- 为同一乐句加入偏离中心的弯音。默认策略须拒绝再次调律，明确允许简化后应记录移除一条消息并保留四个音。该检查覆盖已有弯音这一种表情处理边界。[完整支持范围](../music-scope.md)

本例由 KeyTemper 项目编写并运行，可证明已发布库的互操作性。第三方维护者采用情况尚待独立确认。上游项目源码和调律样本只供复跑时使用。三个库及 Surge tuning-library 均采用 MIT 许可。[music 0.2.0](https://mooncakes.io/docs/maya0513/music@0.2.0) · [audio 0.2.0](https://mooncakes.io/docs/maya0513/audio@0.2.0) · [KeyTemper 0.2.1](https://mooncakes.io/docs/WYT-ai-nb/keytemper@0.2.1) · [Surge tuning-library 许可](https://github.com/surge-synthesizer/tuning-library/blob/d6fcc08f938cc2ad812b82f83e59e2b4070afdb7/LICENSE.md)
