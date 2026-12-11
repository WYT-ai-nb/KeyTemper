# KeyTemper · MoonBit 库

将已解码的 Scala 音阶和键位映射转换为 MIDI 0–127 的频率表。无外部包或系统调用。可从本地工作区导入 `local/keytemper`，本包尚未发布到公共注册表。

```moonbit
let scale = @kt.parse_scl("12-ET fragment\n2\n600.0\n2/1")
let frequencies = @kt.tuning_table(scale, @kt.default_mapping())
assert_eq(frequencies[69], Some(440.0))
```

调用者处理错误。需要指定映射时，把 `default_mapping()` 换成 `parse_kbm(your_text)`。数组中 None 代表空键或超出调律范围。SCL 解析可接受零项，生成整表至少要一个音程。控制输入规模并拒绝非有限音高。本地包包含公共接口、库源码、原生测试及 MIT 许可证。
