# KeyTemper Studio 项目申报书

**项目名称与方向**　KeyTemper Studio，面向 MoonBit 音乐软件的微分音调律库及 MIDI 转换工具。

**项目简介与通用性**　作曲者常用 Scala 音阶文件（SCL）描述音程，用键盘映射文件（KBM）指定琴键对应的音级。项目把这两份文件应用到已有 MIDI 乐谱，计算各键的目标频率，并输出其他音乐软件可读取的 MIDI 或可直接试听的 WAV。六个 MoonBit 包可分别用于合成器、乐谱编辑器和离线转换工具，支持 JS 与 Wasm-GC。

**预期使用场景**

1. 合成器开发者导入一份 31 平均律音阶和键盘映射，查询 128 键的频率与空键，逐声部设置音高。用参考键和跨周期键验证乐器实际采用的调律。
2. 音乐制作者将现有 MIDI 乐曲改成目标调律，导出保留起止时间、力度、速度与鼓轨的带弯音 MIDI。单个接收器通道耗尽时，可生成同步分轨，分别送入音源实例混音。
3. 调律设计者修改部分键位，比较新旧频率表，导出 MIDI Tuning Standard 增量消息供支持该协议的软件乐器使用，回读确认只有变更键被写入。

**核心交付与验证**　解析及回写 SCL/KBM，支持非八度周期与空键。读取 SMF 0/1 型、PPQN 计时的乐谱，处理延音、14 位弯音通道分配、MTS 消息及 PCM16 音频输出。0.2.1 已实现这些功能。独立解码器校验了一首 361 秒乐曲的 4,068 个旋律音和 888 个鼓音，软音源另行播放导出的 MIDI 并实测音高。复杂原曲表情须由使用者显式允许简化。

**原创性与来源**　项目以 MoonBit 原创实现，采用 MIT，开发使用 AI 辅助。依据 Scala 文件规范，使用 Surge 的 MIT 调律库对照频率计算。[Scala 规范](https://www.huygens-fokker.org/scala/scl_format.html) · [Surge tuning-library 及许可证](https://github.com/surge-synthesizer/tuning-library/blob/d6fcc08f938cc2ad812b82f83e59e2b4070afdb7/LICENSE.md)

**开发历史**　从键盘映射、离线工具到整曲调律、互操作验证和分发，0.2.1 基线含 14 个有实际改动的提交。[GitHub 仓库](https://github.com/WYT-ai-nb/KeyTemper) · [提交历史](https://github.com/WYT-ai-nb/KeyTemper/commits/main/)
