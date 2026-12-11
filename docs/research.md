# KeyTemper 选题调查与本地初审

核查于 2026 年 12 月 11 日（北京时间）。调查针对独立的音乐调律模块。EdfSeek 的代码、测试与成果未计入本项目。可从[检索记录](../evidence/ecosystem.json)复查搜索式、范围、固定提交以及核查日的注册表摘要。

## 调律文件解决什么问题

给定音乐软件实际使用的 SCL 音阶和 KBM 键盘映射，键号 69 的频率不一定为 440 Hz，键号相差 12 也不一定意味着频率翻倍，部分键没有音高。[Scala 的 SCL 规范](https://www.huygens-fokker.org/scala/scl_format.html)同时指向键盘映射定义，明确说明只支持音阶文件会限制软件可用性。[Surge XT 的调律说明](https://surge-synth-team.org/surge-xt/microtuning-guide/methods/)给出了软件乐器采用两种文件的工作流。[Surge 团队对独立库的说明](https://surge-synth-team.org/sst-libraries/)解释了他们为何把处理算法独立出来供多个乐器复用。

| 可核对的使用任务 | 做完应得到的结果 |
|---|---|
| 乐器开发者将非十二平均律音阶与映射装入程序 | 能直接查询键号对应的频率、公认参考音的位置与被跳过的键，库调用不依赖浏览器或音频设备。 |
| 调音设计者检查一份映射的键位安排 | 在同一个频率表中检查中键上下两侧、跨周期键和空键，核实 3/1 等非八度周期的下一个周期。 |
| 音乐教学或互操作测试展示某个音程 | 离线查看或试听选定音，导出频率表，再与独立参考工具逐键比对。输入频率差异须可复算。 |

上述是有外部文档依据的任务和预期用途。尚未验证有 MoonBit 用户采用本库，也没有参赛方或上游维护者背书。

## 为何放弃前两个方向

| 候选 | 已有的同任务证据 | 取舍 |
|---|---|---|
| gettext 编译目录的上下文和复数查词 | [LP-XXX/moonmo](https://github.com/LP-XXX/moonmo/tree/d0a9da94a4a656815c2741c4781872bb4ffd05ac) 与 [YanFangNie/moongettext](https://github.com/YanFangNie/moongettext/tree/7ef95764ed37b47d4b8fabe1a6ed12c719850437) 已有纯 MoonBit 运行时。另有 PO/POT 校验包。 | 取消。另写一个 MO 查看器不能证明应新建基础库。 |
| Touchstone 文件的频段 S 参数限值检查 | [MoonTouchstone](https://github.com/guolei-dev-2/moonbit-touchstone/tree/5e6c548dec617cf0e582b1587c54243258bbc907)已有多频段限值、原始频点、极值和无法判定状态。[SParamKit](https://github.com/zhenghao493-netizen/moonbit-sparamkit)已有离线一/二端口工作台。 | 取消。检查和离线查看两条主路径均有现成实现。 |
| Scala 音阶与键盘映射 | 有公开交换格式、正式软件采用和独立对照实现。在本次检索范围内尚未发现同任务的 MoonBit 公开实现。 | 选定。独立模块仅负责解释两份文件并返回调律结果，普通 MIDI 编解码和完整合成器已另有项目。 |

## 与 MoonBit 相邻项目比较

从 [Mooncakes 全模块 API](https://mooncakes.io/api/v0/modules)检索了 4,381 条记录的模块名、描述和关键词。对 microton、microtuning、temperament、KBM、单独的 SCL、keyboard mapping、intonation 等词的组合筛查为零。宽查 Scala 仅命中编程语言；宽查 tuning 或中文调律词命中基准调参和游戏参数优化。MIDI、乐理和合成器宽查命中 6 个模块。再用 GitHub 仓库搜索，包含 README 的 `.kbm`、microtuning、microtonal 加 MoonBit 语言过滤均无命中。检索 keyboard mapping 得到的是 CHIP-8 游戏键盘；n-EDO 和 intonation 均命中下面的 music 库。

- [maya0513/music 0.2.0](https://mooncakes.io/docs/maya0513/music@0.2.0)及其[固定版 README](https://github.com/maya0513/music.mbt/blob/7a62185460bdef8336384a7090870fac5ec27421/README.md)提供音高、音分、数值 n-EDO 换算和五限纯律音程。对一份包含 31 个音级的音阶配 12 键一周期的映射，仅将 MIDI 键号代入 n-EDO 公式不会得到映射指定的 0、3、5 等音级。其文档未列出接收 SCL 与 KBM 文件并应用该映射的接口。这个判断来自接口说明，不代表既有工具的数值换算有误。
- [moonsic](https://github.com/hyl-star/moonsic)提供基于乐谱的音高、MIDI 和音频导出；[moonbit-music-theory](https://github.com/Zcxssxx/moonbit-music-theory)面向音程、和声和 MIDI；[moonsynth](https://github.com/sdjm5/moonsynth/blob/2f28c50de6bc288d8ce5f8979335c78ebd8aba32/README.md)文档按平均律解释音名。上述公开 README 中未找到 Scala 音阶与键盘映射的配对输入。它们说明生态内已有相邻使用场景，没有证明某个项目承诺采用 KeyTemper。
- 可以向现有乐理库贡献 `scala` 子包，或向合成器增加可选适配器。本项目选择单列模块，使只需 128 键频率查询的应用可以独立采用，也让多个宿主复用一套参考样本。若发现已存在能用相同文件完成同一任务的 MoonBit 子包，应优先贡献对照测试或适配器，重新评估是否独立申报。
- GitHub 精确名称 `KeyTemper` 也指一个读取 USB 温度计的旧工具及其派生仓。两者与音乐无关；正式确定可发布的命名空间时仍要重查。调查没有覆盖私有代码、所有源码文本或所有未公开申报，故不主张全生态首创。

## 生态外现成工具

[ToolQuill 的 SCL/KBM 检视器](https://toolquill.net/music-production/scala-scl-kbm-microtuning-inspector)已经在浏览器里支持成对文件、范围及空键、参考音、频率检查和正弦试听；[Scale Workshop](https://github.com/xenharmonic-devs/scale-workshop)也已提供成熟的音阶设计和浏览器播放。只想听一组调律的人已有这些选择。因此，新建模块的技术理由建立在可嵌入的 MoonBit 频率表接口、跨后端和明确的数值验证上。网页是库的可运行示例，不能作为独创功能申报。

[Surge 公开问题 #68](https://github.com/surge-synthesizer/tuning-library/issues/68)给出 Scala 与一个成熟实现对特定 KBM 的解释差异，并有具体键位、音级及作者反馈。这里可以对照真实出现过的互操作误差。参考实现和规范出现分歧时，应分别记录版本、原始输入、两个结果及采用哪种解释。

## 可复查的样本和基线

[Surge C++ 调律库的固定版本](https://github.com/surge-synthesizer/tuning-library/tree/d6fcc08f938cc2ad812b82f83e59e2b4070afdb7)提供调律解析、键是否映射和频率计算。[许可正文](https://github.com/surge-synthesizer/tuning-library/blob/d6fcc08f938cc2ad812b82f83e59e2b4070afdb7/LICENSE.md)为 MIT。用于开发期对照时保留版本和许可证；本项目能否交付须以实际执行的对照记录为准。实现报告还应区分每个键是否映射、参考音频率以及非八度周期；宽容的上游也可能接受本项目按范围明确拒绝的输入。

| 公开输入来源 | 独立核对的价值 |
|---|---|
| [31edo.scl 和 31edo_meantone.kbm](https://github.com/surge-synthesizer/tuning-library/tree/d6fcc08f938cc2ad812b82f83e59e2b4070afdb7/tests/data) | 音阶有 31 级，映射大小为 12，正式周期为 31 阶。69 键参考值 440 Hz。可辨认把每键错当作一级的实现。 |
| [ED3-17.scl 和 empty-note69.kbm](https://github.com/surge-synthesizer/tuning-library/tree/d6fcc08f938cc2ad812b82f83e59e2b4070afdb7/tests/data) | 17 等分 3/1 周期，可区分硬编码八度的实现。该 KBM 的映射大小为 0，参考音为 MIDI 69、452 Hz。 |
| [Surge 实际分发的数据目录](https://github.com/surge-synthesizer/surge/tree/4bf71e6ad022e2b6d57e535cd67b404a4718f331/resources/data/tuning_library/Equal%20Linear%20Temperaments%2017-71) | 同目录 Pythagorean 12.scl 使用不同有理数音程，Halberstadt 60-440-69.kbm 以 60 为中键、69 为 440 Hz。与上游开发测试夹具分开记录，可作实际分发样本。 |

其中第一组与第三组已分别由 Windows Edge 断网导入，逐键核对网页表格、真实下载的 JSON、CSV 和便携 Node 入口，见[浏览器实测](../evidence/browser.json)。其余独立计算基线与实际覆盖范围以专门的验证日志为准。第三方样本或素材不可据上游项目的名称推断许可。若分发，须单独查清文件适用许可和署名。仅本地缓存实测、记录哈希及来源是另一可行路径。

## 本地独立初审

**选题可保留。** 已查出并否决两个高度重复的方向。调律项目能清楚描述一个现有 MoonBit 乐理函数不能单独完成的互操作任务，有明确规范和独立参考程序，且和此前其他工程功能分开。判断达到选题准备条件；赛事正式结果需以主办方实际审查为准。

| 严格评委会质疑什么 | 达标边界与拒绝条件 |
|---|---|
| “只有演示音，没有重用价值” | 独立包公开接收 SCL/KBM 并输出频率/空键；外部调用、浏览器和 CLI 能复用同一核心。只有页面硬编码几个音阶则不达标。 |
| “演奏听起来正确，但数值和映射可能错” | 未映射键与超范围键不输出虚假频率。锚点、负方向周期、非八度、稀疏键映射与独立基线逐键对照；关键差异必须解释清楚。 |
| “已有项目可直接用” | 重新用相同输入核查候选包。如果现有维护项目已有同接口和覆盖，应优先贡献，撤回重复主张。 |
| “文档承诺完整 Scala / 支持真正乐器” | 说明支持的文件语法、编码、区间、数值边界和拒绝情形。Web Audio 音高演示不代表实际控制硬件或符合 MIDI 调律消息标准。 |
| “已报初审、已发布” | 必须出示本人实际获批范围、公开仓和公开发行记录。只有本地源码、测试与 CI 配置时不能认定通过官方初审或最终验收。 |

### 已验证的浏览器问题

独立试用发现，同时导入新音阶和新映射时，旧版可能保留原音阶却显示计算成功。修复后在浏览器中分别延迟两份实际文件的读取，强制交换完成顺序，并用同一字段的新选择覆盖较早的选择。两种顺序均只输出最后有效的文件组合。另复验了非法文件、随后替换另一份文件、恢复正常输入和从示例导入单独音阶。[测试脚本](../tools/check_browser.py)及[运行记录](../evidence/browser.json)随工程交付。

断网实测使用 Windows 桌面 Edge 158.0.4370.61，页面可见 128 行，导出的 CSV 与独立运行的 Node 入口逐字节一致，JSON 逐值一致。真实 Web Audio 振荡器收到 440 Hz 和 250 Hz 的正弦波指令。没有试听物理扬声器，也没有据此推断其他浏览器、音响或硬件宿主的表现。

## 十二月报名与验收边界

[赛事官网固定源文件](https://github.com/moonbitlang/Hackathon2026/blob/7d21879969c2b321d3f5deb37d631028272ef935/src/App.tsx)标示本期为十二月，并要求提交参赛信息、公开仓库及项目说明。[十二月执行口径](https://assets.mooncakes.io/skills/Milky2018/osc2026-guide@0.1.0/references/2026-09-12-hackathon-research.md)于 12 月 10 日更新，列明个人参赛、个人当月最多三个项目、报名与验收均截至 12 月 31 日 23:59（北京时间）。官网源文案中的组队说明与此口径存在差异；可在[当期表单](https://bxup9uklfcb.feishu.cn/share/base/form/shrcnWUMlgpbwHaXgzV7HmNhNhg)及赛事最新通知核对。此次没有向赛事方查询或核验参赛人的名额。

[选题指南](https://assets.mooncakes.io/skills/Milky2018/osc2026-guide@0.1.0/references/project-selection.md)建议先检索相似实现，用自己的输入比对，再确定新增价值。[当期执行口径](https://assets.mooncakes.io/skills/Milky2018/osc2026-guide@0.1.0/references/2026-09-12-hackathon-research.md)和[章程入口](https://bxup9uklfcb.feishu.cn/wiki/Dx4Bwd6D1i3GfHkajQCcF7SznEd)要求参赛者本人撰写不超过一页的 Markdown 申报正文，说明至少三个完整预期使用场景。本项目可提供技术事实和证据；材料不代替本人申报。历史表单的十个提交字段与“无代码亦可申报”的当期执行口径有差异，开发历史应保留真实时间和内容。正式验收还需公开默认分支、实际 CI、发行包与可复现样例、许可证及本人获批承诺；在本地不执行报名、发布或对外发送。
