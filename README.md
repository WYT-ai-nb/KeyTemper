# KeyTemper

KeyTemper 是原生 MoonBit 微分音调律库。给它一份 Scala 音阶（SCL）和可选的键盘映射（KBM），即可得到 MIDI 0–127 每个键的实际频率。可直接嵌入乐器或音乐工具，也可以在本机试听、检查空键、导出整张表。

**直接体验**　解压本地离线包，用桌面 Edge 打开 `KeyTemper.html`。点 **69** 听 440 Hz，点旁边的 **68** 听它与参考音的关系。灰色虚线键在当前演示中没有映射。切换“十二平均律”并点“载入示例”即可比较两种调律。所有计算在本机执行，无需安装、启动服务或连接乐器。不导入文件也能体验。

| 用途 | 入口 |
|---|---|
| 调音与试听 | 交付包中的 `KeyTemper.html`。可导入文本或编辑；重新计算后，导出 CSV 或 JSON。 |
| 批处理 | `node KeyTemper.mjs --csv examples/just-five.scl examples/white-keys.kbm`，结果写到标准输出。需要 Node 24，单文件可移动。 |
| 集成到 MoonBit | 纯库 ZIP 和 [接口说明](docs/api.md)。`tuning_table` 的输出为 128 个可选频率，空键不会伪装为 0 Hz。 |
| 核对初审、许可和证据 | [选题调查](docs/research.md)、[承诺和失败条件](docs/commitments.md)、[自查与申报事实](docs/review.md)、[来源与复现](docs/reproduce.md)。 |

**数据核验**　固定快照中的 5,401 份公开 SCL 全部解析成功，90,563 个音程由独立十进制实现逐个对照。八组输入的 1,024 键与固定版本 Surge C++ 的映射状态和音高均对齐。另有一组特殊映射出现 68 个频率差异，已保留[两种实现实测和手册计算](evidence/surge.json)。48 组额外输入覆盖非八度、负映射、空位和音域外参考等情况，[6,144 个键](evidence/decimal.json)均经独立高精度模型核对。官方档案验证针对音阶解析，不代表每份文件均已配对试听。

**源码快速验证**　实测 MoonBit 编译器 0.10.17+093cb8f9c、Node 24、Python 3.13。源码下的 `artifacts/` 是生成目录，首次使用从源码构建。

```sh
moon test --target js --deny-warn
moon test --target wasm-gc --deny-warn
python -B tools/build.py
node artifacts/KeyTemper.mjs --json examples/equal.scl
python -B tools/check_cli.py
python -B tools/check_decimal.py
```

支持的是调律文件与键频转换，未实现完整 Scala 作曲软件、乐器插件、MIDI 设备控制、MTS 消息或外接声卡检定。音阶数据遵循 [Scala 格式说明](https://www.huygens-fokker.org/scala/scl_format.html)，键位遵循 [Scala 键盘映射](https://www.huygens-fokker.org/scala/help.htm#mappings)及明确列出的受支持范围。[Surge XT 文档](https://surge-synth-team.org/surge-xt/microtuning-guide/methods/)说明了真实软件中的使用方式。项目处于本地交付状态，未报名、上传或发布。
