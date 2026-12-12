# KeyTemper Studio 项目申报书

**项目名称与方向**　KeyTemper Studio，面向 MoonBit 合成器、乐谱编辑器和音乐制作工具的微分音调律库。

**要解决的问题**　有作曲者反映，给整首乐曲逐音调整音分再复制，耗时且易错。音阶文件（SCL）定义音程，键盘映射（KBM）选择每个琴键对应的音级。KeyTemper 读取这两份文件，把调律批量应用到已有 MIDI 乐谱。六个库包可在 JS 和 Wasm-GC 上复用，另有离线网页和命令行工具。[作曲者的需求](https://github.com/musescore/MuseScore/issues/19564)

**预期使用场景**

1. 合成器开发者导入一份 31 平均律音阶和键盘映射，取得 128 键频率及空键。切换映射后，开发者可逐键核对音高，再交给各声部发声。
2. 编曲者导入 MIDI 乐曲，按目标音高分配弯音通道。通道用尽时，把同步分轨送入独立音源混音，再逐项核对音符时值、力度和鼓轨。
3. 演奏者把整张 MIDI 调律表（MTS）载入支持程序选择的音源，只给旋律通道换调律，重放原谱。通过另一通道作对照，检查弯音轮的上推与回中。

**核心功能与实测**　0.2.1 已实现 SCL/KBM 解析与回写、带延音的 SMF 0/1 乐谱处理（PPQN 计时）、弯音分配、MTS 消息和 WAV 导出。复测 Surge 公开案例，128 键与 Scala 表的最大偏差低于 0.00005 音分。联用 Mooncakes 的 music 和 audio，实测仅换映射就使 G♯5 从 841.51 Hz 变为 822.91 Hz。复杂原曲表情默认严格检查，简化需用户确认。[原始案例](https://github.com/surge-synthesizer/surge/issues/7822) · [联用实测](https://github.com/WYT-ai-nb/KeyTemper/blob/main/docs/acceptance/interop.md)

**原创性与来源**　MoonBit 原创实现，MIT 许可，使用 AI 辅助开发。依据 Scala 格式说明，参考 Surge 调律库（MIT）作独立对照。[Scala 规范](https://www.huygens-fokker.org/scala/scl_format.html) · [Surge tuning-library](https://github.com/surge-synthesizer/tuning-library/tree/d6fcc08f938cc2ad812b82f83e59e2b4070afdb7)

**开发记录**　0.2.1 发行时共有 16 次提交，前 14 次保留本地署名。各次代码差异、测试和发行记录可逐项复核。[GitHub 仓库](https://github.com/WYT-ai-nb/KeyTemper) · [开发历史](https://github.com/WYT-ai-nb/KeyTemper/blob/main/docs/acceptance/history.md)
