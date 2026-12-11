# 从调律表到音频

`local/keytemper/render` 能在 JS 和 Wasm-GC 上将 128 键音高表与一组有起止时间的音符渲染为单声道或立体声 PCM16 WAV。调用者可直接传入 `tuning_table` 的结果；无网络、声卡、麦克风或系统音频库依赖。另有可选的真实 MoonSynth 适配器，二者可独立使用。

## 调度与输出

`Note` 的 key、velocity 范围均为 0..127。起止时间以秒表示，按四舍五入转换为采样帧。音量、左右声像、ADSR 包络、波形、采样率和最大复音数可配置。声像 −1 为最左、1 为最右，采用等功率律，单声道忽略声像。内置正弦、三角、锯齿与方波，后两种在跳变处加入带限阶跃校正；不承诺全频段无混叠。

```moonbit
let note : @audio.Note = {
  key: 69, velocity: 96, start_seconds: 0.0, end_seconds: 0.5, pan: 0.0,
}
let bytes = @audio.wav(table, [note], @audio.defaults())
```

`wav` 适合 64 MiB 内的小文件。较长录音应调用 `prepare(table,notes,config)`，先输出 `renderer.header()`，再按 `renderer.remaining()` 循环读取 `renderer.read_pcm(4096)`。文件头预先记下帧数，无需回写长度。每个小块与相同输入的一次性渲染逐字节一致。调用 `renderer.statistics()` 获取实际已输出的帧数、峰值、超出满幅的样本数、抢占的声部数，以及跳过音符的原因。

非正或非有限的映射频率会使整次准备失败。空键及达到 Nyquist 的键跳过，仍保留原谱的时间。时长为零或力度为零的音符同样不发声。复音满时优先回收已进入释放期的较静声部，再按音量、起始帧、原始顺序确定取舍。采样率范围为 8,000–192,000 Hz，最多 128 个声部、20 万音符、30 分钟的音符时间轴以及 5 亿个潜在声部采样帧。可选的 duration_seconds 表示最短输出时长，有声部释放尾音时可更长。遇到超过上限的输入会给出错误，不截掉中途的音符。

## 量测手中的 WAV

`open_pcm` 接受带数据边界校验的 RIFF/WAVE，支持 mono/stereo、整数 PCM16 和同格式的 WAVE_FORMAT_EXTENSIBLE 子类型。扫描任意顺序的 fmt/data 块和带偶字节填充的辅助块。拒绝压缩、浮点、RIFX、RF64、重复数据块、误报长度与不完整样本。输入上限 256 MiB。extensible 的声道按文件原始次序编号，未解释扬声器掩码。

- `levels(first,count,channel)` 一次扫描求最小、最大、原位置的峰值、RMS、均值、去直流 RMS 及打到 16 位端点的次数。命中端点不能单独证明录音削顶。空窗的统计计数为 0，峰值位置为空。
- `tone(first,count,channel,lo,hi)` 对持续单音，通过 FFT 自相关与累积均值归一差分估计周期。频率范围需在 10 Hz 到采样率四分之一之间。最多使用请求区间中央 65,536 帧，返回实际区间。去直流 RMS 低于 0.0001 时返回 silence，少于最低候选音高约三个周期时返回 insufficient-context，无可靠周期时返回 unpitched。只有 pitched 才返回 Hz。periodicity 是曲线的周期性指标，不能当作概率。复合和弦或瞬变不在单音估计的保证范围。
- 所有帧区间均为零基半开区间，count=-1 表示直到结尾。波形证据见 [主渲染检查](../evidence/render.json)。

## 与现有 MoonBit 合成器接入

[MoonSynth 固定源码](https://github.com/SDJM5/moonsynth/tree/2f28c50de6bc288d8ce5f8979335c78ebd8aba32)自带 DSP，但音符触发时默认采用十二平均律。其公开 API 支持两个振荡器的音分偏移；这个偏移会影响同一台合成器中的全部声音。直接在每个 note-on 时重设同一台合成器，会使其他正在延续的和弦音意外变调。

[integrations/moonsynth](../integrations/moonsynth) 是独立可选的原生模块，在 1–8 个声部中各维护一个原版 Synth，只针对该声部将 KeyTemper 的 Hz 转成相对于默认音高的音分偏移。然后调用上游的 note_on、note_off 和完整的 render 接口。音频经过上游振荡器、包络、滤波及混音路径，没有修改上游源码。空键和超 Nyquist 键不发声；重复键重触发旧声部。可选择把新调律只应用于未来音符，或立即用于当前按住的键；后一种策略会释放在新映射中变为空位的音。也可独立设置双振荡器音色及滤波、包络参数。

同一段键号 69、70、71、69 的旋律与三音和弦在两套调律下分别生成了 3.75 秒、24 kHz 立体声 WAV。按零交叉独立实测，单音 MIDI 70 在十二平均律为 **466.163800 Hz**，在上游分发的 31 级音阶配 12 键映射时为 **470.527138 Hz**。最后一个和弦的三根频率分量也以加窗投影验证。报告记录了各音的目标值、测值与波形 SHA-256，详见 [MoonSynth 宿主复验](../evidence/render-host.json)。本地适配器使用的是固定提交的现有项目，没有宣称维护者已采用或合并。

```sh
moon test render --target js --deny-warn
moon test render --target wasm-gc --deny-warn
moon build bridge_render --target js --release --deny-warn
python -B tools/check_render.py
python -B tools/public_samples.py
python -B tools/check_render_host.py --fetch
```

后两行会取回固定的参考资源。已缓存后不需要联网，省略 --fetch 即可复跑。上游源码仅在本地 .work 缓存和临时工作区中编译。[MoonSynth 采用 Apache 2.0](https://github.com/SDJM5/moonsynth/blob/2f28c50de6bc288d8ce5f8979335c78ebd8aba32/LICENSE)，KeyTemper 不复制其 DSP 源码、不分发其编译产物，也不复制上游演示音乐。供试听的 WAV 是本项目自制音符序列的录音。文件测频不等于实际扬声器、时钟或声学环境的检定。

## 普通 MIDI 交给独立软音源后是否仍是目标音高

运行 `python -B tools/check_bend_host.py`。该脚本需要本机已有 Java 8 Nashorn 和可用的 GM 音色库，可通过 `--jjs`、`--soundbank`、`--cli` 指定路径。Studio 将三个持续音分别按十二平均律和 31 平均律转成普通弯音 MIDI。Java MidiSystem 打开两个成品文件，将其中的 RPN、弯音、音符等事件交给 Gervill 离线发声。对陶笛音色的三个稳定窗口独立测频，键 70 实测升 16.1973 音分（预期 16.1290），键 71 降 6.4925 音分（预期 6.4516），参考键保持不变。初选的方波音色自身相对 A4 的偏差超过 8 音分门限，同一门限下陶笛通过。结果说明这一音色能够重放目标变化，不能据此推断所有 GM 采样音色精确。测频脚本和[结果](../evidence/bend-host.json)可分发，系统音色库、该音源生成的波形和 Java 程序本体均不随工程交付。

## 输出报告与静音

\`render.wav_with_stats\` 在生成同一份波形时统计发声情况。CLI 与网页报告中的 \`contributing_notes\` 与 \`audible_notes\` 均为曾产生至少一个可量化单声部样本的音符数。最终 PCM 是否包含非零样本由 \`nonzero_samples\` 和 \`has_signal\` 单独给出。声部相消、音量归零或音符全部超过 Nyquist 时，最后的波形可以是静音。超出带宽、复音上限导致的抢音和削波以数字列出。该统计衡量数字信号，无法判断具体播放环境的听感。
