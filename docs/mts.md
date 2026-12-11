# 将音阶交给支持 MIDI Tuning Standard 的设备或软件

KeyTemper 的频率表可以有空键，也可能超出 MIDI 调律协议可表示的音高。导出前使用 `mts_preflight` 检查所有 128 个键。严格模式会指出第一个无法表示的音高。显式跳过超范围项时，导出结果随附每个被跳过的键号，源表不会修改。零、负数和非有限频率均拒绝，即使已允许跳过。

**MTS 中的空项表示保留接收方当前音高。** 该协议没有通过音高数据使单键静音的表示。如果一台原来使用十二平均律的乐器载入稀疏 KBM 转换得到的 SysEx，空位可能仍会按十二平均律发声。需要完全模拟 KBM 空键的宿主，还要在发出 Note On 前检查原始映射。项目不自动连接或控制硬件。

## 文件和音高

`.syx` 包含连续的 F0..F7 字节消息，不带 SMF 事件长度或 delta time。模块支持 [MIDI Association 的通用 SysEx 命令表](https://midi.org/midi-1-0-universal-system-exclusive-messages) 所列的 MTS 子命令 00 至 09。各字段与[原 MTS 和扩展说明](https://musescore.org/sites/musescore.org/files/2018-06/midituning.pdf)对照。

| 命令 | 收发语义 |
|---|---|
| 00、03 | 非实时程序请求，可选 bank 号。请求不修改调律状态。 |
| 01、04 | 128 键调律表，含 16 字节 ASCII 名及校验。 |
| 02、07 | 逐键修改，原版 02 为实时；带 bank 的 07 可选实时或非实时。每包 1–127 项，128 项拆分。相同键出现多次时按先后应用。 |
| 05、06 | 按程序保存一组十二音级偏移，各使用一或二个数据字节。 |
| 08、09 | 为 16 位通道掩码指向的通道设置十二个相对偏移，可选实时或非实时。重复加载替换原偏移，避免叠加两次。 |

绝对音高的三个七位字节依次表示整半音以及 14 位半音小数，锚定 MIDI 69 为 440 Hz。相邻量化点约差 0.006104 音分，最近点最大舍入误差约为 0.003052 音分。最低值约 8.176 Hz。顶点是 7F 7F 7E，约 13.29 kHz，再高的 7F 7F 7F 已被保留。写入端不会移调、截断或将保留字用作实际音高。

发出的 dump 按去除 F0、校验字节和 F7 后的全部字节异或生成校验。扩展规范记载，原版 01 的校验曾有多个厂商解释。默认拒绝不匹配的任何消息；`AllowLegacy01` 仅对原版 01 关闭校验，其余结构、长度和七位数据仍严格检查。其余 dump 的校验始终执行。标签接受最多 16 个可打印 ASCII 字符，写出补空格，读入接受尾部 NUL 或空格并去掉填充。

## MoonBit 接入

库用 `import { "local/keytemper/mts" @mts }`。持久 bank/program、设备与键号用线缆值 0–127，通道编号 0–15。无 bank 字段的消息在本地接收模型中落到 bank 0。

```moonbit
let table : Array[Double?] = Array::make(128, None)
table[69] = Some(442.0)
let bank : @mts.Address = { bank: Some(3), program: 8 }
let frame = @mts.bulk_from_hz(127, bank, "Concert 442", table)
let bytes = @mts.encode(frame)
let r = @mts.receiver(Some(1))
let accepted = r.apply(@mts.decode(bytes))
assert_true(accepted)
```

- `preflight`、`project_table`、`quantization_report` 分别负责可表示性、显式跳过策略和实际量化误差。
- `encode` / `decode` 处理单条消息，`encode_stream` / `decode_stream` 处理严格的原始文件。文件上限 4 MiB、8,192 条消息；离线文件不静默剥除多余事件。
- `stream_reader().feed(...)` 适用于分片输送。可在消息内识别实时字节，分别产生含原始流位置的事件。遇错后必须 reset。它只接收 MTS SysEx 与所支持的实时状态，不代替通用 MIDI 解析器。
- `Receiver::seed` 可提供已知的设备初始音高，未设初值的键保留未知。`program` 返回副本。`reply` 按请求生成可响应的程序；缺失的程序或错误的设备寻址不产生应答。最多保存 2,048 份程序。用 `select_program` 或 RPN 00/03、00/04 的 Data Entry MSB 选择程序或 bank；未实现增减控制器和所有 RPN。
- `fit_octave` 检查一份表的所有键是否具备十二键重复性、是否都在指定偏移范围，并按调用者给的音分容差复验量化结果。有空键或不能重复的音阶会报错。
- `plan_transfer` 根据已知接收方的初始调律和期望表生成差量或整表；仅当是非实时 banked 设置且整表更短时，`Shortest` 才在有效候选中选整表。若原版无 bank 的非实时请求无法用单音调整表示，可选择整表。实时调整不会因为整表更短而改变语义。比较的对象是音高，强制写入标签时要选 `DumpOnly`。结果的 `preserved_holes` 用于提示接收器保持旧音高。
- `schedule_din` 在 31,250 波特、每字节十个串行位的条件下估计传输时长，可选设备间隔。它不测量 USB 延迟，不保证真实设备处理速度。

## 独立实测

首轮以 [JZZ 1.9.6](https://www.npmjs.com/package/jzz/v/1.9.6) 生成请求、逐键更新和两种精度的通道偏移，用另一侧的消息解析器逐项核验，并逐字节比较八个完整消息。另由本机 Java 8 自带的软件合成器类 `com.sun.media.sound.SoftTuning` 读取本项目生成的真实原始消息字节，再查询全部 128 键。覆盖 13 份表、1,664 键（含 Surge 实际音色库的音阶和映射，MIDI 0 超出表示范围并保留了接收方原音高）。最大绝对误差和实际工具版本见 [MTS 对照记录](../evidence/mts.json)。这项测试通过合成器调律容器之后读取数值，未测实际 MIDI 硬件或物理声音。JZZ、Java、Surge 样本只用于验证，不随产品分发。

```sh
moon test mts --target js --deny-warn
moon test mts --target wasm-gc --deny-warn
moon build bridge_mts --release --target js --deny-warn
python -B tools/check_mts_fetch.py
node tools/check_mts_oracle.mjs --jjs <Java8-jjs> --report .work/mts/result.json
```

带 `--public true` 时，还需 README 记载的两个固定 Surge 工厂样本和根包 JS bridge。Nashorn 的测试依赖 Java 8 JRE 自带的 jjs，仅为这条独立验证路径所需。下载独立预期后本路径可离线复跑。

## 多设备数据与错误恢复

同一个库号和程序号同时写给多个具体目标时，\`syx-read\` 要求 \`--device\`。\`syx-inspect\` 在 \`ambiguousPrograms\` 中报告冲突，各设备的状态不合并。广播和同一设备的消息仍按发生顺序处理。过滤到特定设备的接收器只以相应设备号响应请求。过大的输入使分片读取器进入失败状态，调用 \`reset\` 后才能重新接收完整输入。过长程序名在写入前拒绝，既有程序保持原样。
