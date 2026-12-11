# KeyTemper API 与约定

`parse_scl` 读取音阶。隐式同度 1/1 在数组之前，每个明示音程相对于它，最后一项是周期。`parse_kbm` 读取键表、重复步长、参考键与频率。`tuning_table(scale, mapping)` 返回 128 个可选频率，按 MIDI 键号索引。缺省配置用 `default_mapping()`，零级对准 60，69 固定为 440 Hz，随音阶自身的周期连续展开。省略映射只是一项明确的宿主选择。浏览器与 Node 使用相同配置。

```moonbit
let scale = @kt.parse_scl("Equal divisions\n2\n600.0\n2/1")
let notes = @kt.tuning_table(scale, @kt.default_mapping())
assert_eq(notes[69], Some(440.0))
```

键表长度为 0 时连续映射。非零长度的键表按中间键对齐，既向高键也向低键重复。显式键表的形式八度字段为 0 时使用音阶级数；其他有符号步长原样使用。键表末尾可省略连续的空位，读入时依原声明长度补齐，中间空位仍需写 `x`。空位 `x`、闭区间以外的键返回 None（JSON null、CSV 空频率）。参考键可以在目标区间外，但其位置必须有音级，否则整表失败。多键可同音，周期可非八度，频率无需单调。与固定版 Surge 比较仅涵盖共同语义。Surge 对实际调律范围和负度数的处理有差异，不能用它证明这些情况；它们另有独立高精度与手算用例。

文本解析边界为每份字符串最多 1,048,576 个 UTF-16 单元、音阶最多 4,096 项，KBM 最多 128 个映射。支持正整比分子／分母各至 96 位十进制数字。零项 SCL 可解析，但不能生成频率表。负音分合法，负比值或零分母非法。键位与参考 MIDI 均限 0..127；音级和形式周期限 ±32767。不能表示为有限正 Double 的最终频率会被拒绝。文件宿主限制每份 1 MiB，按严格 UTF-8（支持 BOM）优先，失败时按 ISO-8859-1 解码；不支持 UTF-16 文件。这个回退是确定性的，也可能把其他单字节编码的描述显示错。纯 MoonBit 接口接收已解码字符串。

CLI 可执行 `node KeyTemper.mjs --csv SCALE.scl [MAP.kbm]`，缺省为 JSON。ESM 导出 `table(sclText, kbmText=null)`、`asCsv(result)`、`decodeTuning(bytes)`。失败走 stderr、退出码 2，不向 stdout 输出半张表。字段 `hz` 有 128 项；`steps` 为文件明示音级个数，`periodCents` 为最后一项。CSV 字段为 midi、hz、mapped。UI 试听每次由用户点击触发一个正弦波，试听区间 20–16000 Hz；表格和导出保留听域外的有限值。
