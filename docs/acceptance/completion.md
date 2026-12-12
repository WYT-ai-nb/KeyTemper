# KeyTemper Studio 0.2.1 项目完成说明

**项目方向**　MoonBit 音乐调律工具库。软件基线为 `v0.2.1-local`，对应 `e99ac176d796d2f8f345bb88c75614103f275d9b`。本页供填写项目完成情况，正式承诺以参赛者获批文本为准。

**使用场景。** 作曲者拿到一份 MIDI 乐谱、一份 Scala 音阶和一份键盘映射后，需要知道每个键实际应发什么音，还要把结果交给现有音乐软件。KeyTemper 把三份输入转换为可查询的键频、可试听的 WAV、普通带弯音 MIDI 或 MTS 调律消息。合成器开发者可以直接调用 MoonBit 库，音乐制作者可以使用离线网页或 Node 命令行。

**已完成的工作。** 0.1 版实现了 SCL/KBM 解析、128 键映射和单键工具。0.2 系列补全了乐曲计时与延音、弯音通道分配、调律消息收发状态、PCM 合成与 MIDI/WAV 导出。0.2.1 修复了静音统计、混合设备调律状态和控制器复位问题。遇到单个音源的通道上限时，程序可以生成共享速度图的独立分轨。实现分布在六个 MoonBit 库包中，两个后端均通过本地测试。[功能与范围](../music-scope.md) · [版本复验](../acceptance-0.2.1.md)

**可观察的实效。** 在一首 361.265 秒的公开乐曲上，使用者显式允许简化不支持的原曲表情后，KeyTemper 导出了 14 份同步 MIDI。Mido 逐项核对了 4,068 个旋律音的起止、力度及目标音高、888 个鼓音和 432 个速度及拍号事件。旋律音最大量化误差低于 0.01182 音分，各分轨须路由到独立音源。另一组对照把本项目导出的 MIDI 交给 Gervill 播放，从波形验证两个键的音高变化，实测值与目标变化相差均小于 0.07 音分。[整曲验证](../../evidence/song-stems.json) · [独立音源波形验证](../../evidence/bend-host.json)

**来源与复查。** 项目自有源码采用 MIT，开发使用了 AI 辅助。编译产物内嵌的第三方许可与署名随件提供。Scala、Surge、Mido、JZZ 和 MoonSynth 的作用、版本及输入均可追溯。公开乐谱和参考软件保存在测试缓存。评委可用包内原创短句在离线环境完成七条复验命令。[许可与署名](../studio-licenses.txt) · [评委复演与验收表](README.md)

## 从实际需求到验证结果

作曲者提出过逐音改调容易出错的问题。KeyTemper 让使用者把 SCL 音阶与 KBM 键盘布局批量应用到已有 MIDI 文件。用 Surge XT 历史问题里的两份输入重算 128 键，最大差异约 0.00004713 音分。若仅检查 400 Hz 的参考键，一个其余 127 键都算错的算法也能通过。[需求和原始对照表](demand.md)

在独立工程中，Mooncakes 的 `music` 负责编写乐谱，`keytemper` 负责调律和渲染，`audio` 负责解码。相同音阶下只更改映射的一个位置，G♯5 的实测频率从 841.514217 Hz 变为 822.906950 Hz。另向 Gervill 导入 MTS 整表，原曲向上弯音 50 音分的演奏动作实测为 49.944 音分，第二通道保持原调律。两项联用试验均由本项目执行。外部团队是否已经采用本库尚待确认。[三库联用](interop.md) · [含弯音乐句对照](walkthrough.md)

## 公开交付记录

前 14 次提交沿用本地开发署名，其中 `e99ac17` 为软件基线。随后提交 `65007b0` 将验收材料、发行配置和双后端工作流纳入公开仓库，GitHub 托管 Ubuntu 24.04 的各步骤均已通过。[发行提交](https://github.com/WYT-ai-nb/KeyTemper/commit/65007b0f1350c920293c32eb5686fe2154f3742c) · [对应成功运行](https://github.com/WYT-ai-nb/KeyTemper/actions/runs/48845684543) · [main 分支 CI](https://github.com/WYT-ai-nb/KeyTemper/actions/workflows/test.yml?query=branch%3Amain) · [Studio 离线包](https://github.com/WYT-ai-nb/KeyTemper/releases/download/v0.2.1/KeyTemper-0.2.1-offline.zip)

从 Mooncakes 安装 `WYT-ai-nb/keytemper@0.2.1`，在独立工程确认依赖来源为 `registry`。对照公开 ZIP 和发布前候选，62 个文件逐项一致。随后分别在 JS 和 Wasm-GC 运行六包联合调用及 README 示例，每个后端通过 2/2。[注册表下载](https://download.mooncakes.io/user/WYT-ai-nb/keytemper/0.2.1.zip) · [安装记录](../../evidence/registry-install-0.2.1.json) · [复现步骤](../mooncakes.md)

发行标签 `v0.2.1` 对应 `fd9cb06`。后续补充了开发记录、公开案例复测和可运行样例，沿用注册表的 0.2.1 版本。评审可从具体函数、输入和失败条件核对实现，再查看公开分支上的新增改动。[原始署名与差异](history.md) · [后续改动](https://github.com/WYT-ai-nb/KeyTemper/compare/v0.2.1...main)

增补的公开案例和三库联用已在 GitHub 托管环境从公开输入重跑。开发者可在运行记录中查看每个工具实际使用的版本和输出。[增补提交与验证](https://github.com/WYT-ai-nb/KeyTemper/actions/runs/48923357674)
