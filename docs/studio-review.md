# 0.2 工程自查

0.2.1 在下面的功能范围内做了独立验收，新增整曲分轨和正确性回归，见[复验报告](acceptance-0.2.1.md)。

## 回答新增主张

| 主张 | 实现与实际去向 | 失败条件和证据 |
|---|---|---|
| 一首真实 MIDI 乐曲可按调律解读 | SMF 0/1 与 PPQN、跨轨排序、曲速、变拍、踏板，生成音符与弯音分段。另有真实 Mooncakes MIDI 包的样本作数据级互操作。 | 任何事件、音符区间、时间或频率对照有误即失败。[Mido 文件对照](../evidence/smf.json)、[弯音分段](../evidence/smf-pitch.json)、[生态样本](../evidence/smf-moon.json)。没有重称 MoonBit 第一个 MIDI 解析器。 |
| 可制作给其他音乐工具用的音乐文件 | 转普通弯音 MIDI，保留曲速，合并踏板实际时段，通道无法满足时拒绝；MTS 部分解释 00–09 类消息及接收状态。 | 新 MIDI 由 Mido 独立检查音高/范围/实际音数；SysEx 有 8 份与 JZZ 字节相同，Java 软件调音类实际接受了 13 份数据、核对 1,664 个键。[成品 CLI](../evidence/studio-cli.json)、[MTS](../evidence/mts.json)、[普通 MIDI 在 Gervill 播放后独立测频](../evidence/bend-host.json)。未测试实体设备。 |
| 有真实的 MoonBit 音乐宿主 | 在固定上游 MoonSynth 中用公开调音参数和复音实例演奏同一段 MIDI 键序列；另有本包振荡器从 SMF 直接生成 PCM。 | 从 WAV 样本测频和验证和弦谱线，而非将传入的数字当作结果。不能冒充上游采用。[宿主](../evidence/render-host.json)、[原生渲染检查](../evidence/render.json)。 |
| 成品可复现、离线、可分发 | 浏览器 Worker 可取消过时的任务；单文件 Studio CLI、HTML、单键工具和纯 MoonBit 库可分别使用。 | 检查离线文件 URL、实际下载与命令行逐字节一致、错误恢复及无远程请求。另从干净快照构建、从精确包在下游复测。[浏览器](../evidence/studio-browser.json)、[干净构建](../evidence/studio-release.json)。 |

## 代码长度怎么数

脚本 `tools/source_size.py` 对 Git 快照或工作树逐文件扫描，按项目自己的正式源码白名单计算物理行数。行内既有注释又有代码仅算一行，独立标点行在常规 SLOC 中保留。为避免把格式当作工作量，同时报告删掉只有括号、逗号等定界符的结果。两项都以物理行计。0.2.0 中六个跨后端库包占 5,232 行，五组仅供 JS 目标使用的手写 MoonBit 接口桥占 1,006 行，手写 JS 宿主占 478 行。桥接承担宿主数据转换、参数校验与错误回传，独立列示。实现数字不含单测、示例、上游源码、生成 JS、公共接口描述、文档、构建／打包／核查脚本或 HTML/CSS。可选 MoonSynth 适配器也保守地整体排除。上版与新版均用同一规则。0.2.1 构成与每个文件指纹见 [代码清单](../evidence/size-current.json)。这是自订的可复现口径，没有拿到参照的 24 个快照及其计数脚本，不能据此推算赛事分数。

## 如何复跑

最短的纯库与 CLI 路径见 [README](../README.md)。若要重现全部独立参考验证，使用文档指定的固定输入与工具。MIDI 乐谱和 Mido wheel 可通过 `tools/check_smf.py --fetch` 准备；公开乐谱只留在缓存。原 Scala 快照、Surge 和 C++ 编译方法见 [此前复现说明](reproduce.md)。参考软件和数据与正式实现分开。完整音源测试用软件合成器或 PCM 数值，未测实体扬声器。以下命令可在本地 D 盘的已准备缓存中运行。

```sh
python -B tools/build_studio.py
python -B tools/check_studio.py --public
python -B tools/check_studio_ui.py --report .work/browser-rerun.json
python -B tools/check_render_host.py --report .work/host-rerun.json
python -B tools/check_smf.py
python -B tools/check_smf_pitch.py
python -B tools/check_render.py --report .work/render-rerun.json
```

纯 MoonBit 的六个包与浏览器/命令行桥分开。仓库的 CI 配置只表示本地可复现步骤，没有公开仓库、真实远程 CI 或已上线的 Mooncakes 版本。正式申报需本人按当期赛事要求提交；获批范围只能用真正的申报和结果核对。
