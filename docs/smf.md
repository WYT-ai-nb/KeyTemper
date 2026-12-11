# 标准 MIDI 文件与演奏时间表

`local/keytemper/smf` 接收内存中的字节，不访问文件系统和音频设备。格式根据 [MIDI Association 的 Standard MIDI Files 规范 RP-001](https://midi.org/standard-midi-files-specification) 独立实现。解析器保留原始音高键号，调律在得到音符事件后进行。

## 文件输入和输出

`parse(Bytes)` 支持 SMF 0 的单轨和 SMF 1 的同步多轨，仅接受 PPQN 整数时基。轨内用可变长 delta 表示时间；公有 `Event.tick` 是从乐曲开头起算的绝对 tick。公开消息类型保留全部通道声音事件、任意合法编号的 meta、F0 和 F7 两种 SysEx 事件。元数据和 SysEx 的内容按原字节保留，包括尚未解释的元数据。MIDI 文件不是 MIDI 线路抓取，单独的线路实时状态字节不能直接放入轨道。

`encode(song, running_status=false)` 可禁用运行状态压缩；缺省启用。序列化先验证调用者可编辑的数据。它保证的是所支持事件、时刻和载荷的往返等价，不承诺保留冗余状态字节或非最短 VLQ 编码。时间必须非递减，每轨最后一条且只有最后一条为 End-of-Track，包括明确的结尾静默时长。文件级错误带零基字节位置，调用者传入的对象无字节位置，使用 -1。

主动拒绝类型 2、SMPTE 动画时基、头扩展和无关 chunk。文件限 16 MiB，最多 256 轨、250,000 个事件，单个 meta/SysEx 限 1 MiB，绝对 tick 限 2,147,483,647。超过这些边界会返回错误。

## 时间、音符与控制

`merged_events` 对同一时刻采用轨号、轨内序号的确定顺序。`tempo_map` 使用标准缺省值每四分音符 500,000 微秒。每次变速时累积整数“tick × 每四分音符微秒数”；相邻片段不提前取整。可双向换算 tick 与秒，秒转 tick 取最近整数。最后一段速度会在查询范围内向后延续。

`performance` 提供每个音符的起奏、物理释放、实际止音、声道及起奏时音色/音色库编号。处理零力度 Note On、同音重复起奏（FIFO 配对）、CC64 延音、CC120 立即静音、CC121 控制器复位和 CC123–127 全部释放键。未配对的释放会计数；文件结尾仍响的声音截断在全曲尾部。当前视图只解释一个 MIDI 端口，遇到其他端口会显式拒绝。未知设备 SysEx、复音键压和专有合成器行为不改变此音符视图的起止区间。

`automation` 按声道记录弯音轮、弯音灵敏度（RPN 0）、精细与粗略调律（RPN 1、2）、声道压力以及 CC7 音量、CC10 声像和 CC11 表情。`at(channel,tick)` 返回该时刻所有事件处理完成后的状态；`spans(channel,from,to)` 将半开窗口分成若干状态恒定区间。时间完全相同时需要处理先后顺序的宿主应使用 `merged_events`。向其它 RPN/NRPN 写入的数据和相对增减命令不会伪造已支持的音高，`unhandled_data_changes` 记录这类未解释写入的次数。没有将 CC 值强行解释为某个厂牌乐器的响度曲线。

`bar_map` 读取拍号、每拍节拍器时钟和每 MIDI 四分音符对应的记谱三十二分音符数。第 1 小节第 1 拍从 tick 0 起算。小节中途变拍时，从新的小节序号开始；拍位置返回精确有理数。反查某一拍的首个整数 tick 时，缩短小节中不存在的拍返回 None。记谱换算支持分母到 1,024，且要求有效的三十二分音符数；不影响原始事件往返。

## 独立验证

执行 `moon test smf --target js --deny-warn` 和 `moon test smf --target wasm-gc --deny-warn`。另有外部权威性不同的两项实测：Mido 1.3.3 比对标准事件载荷和写回结果；独立 Python 演奏模型在 Mido 解码的事件上计算音符起止并调用其时间转换，逐音符比较。Mido 本身不提供“含延音的整曲音符表”作为独立 API。

`python -B tools/check_smf.py --fetch --report evidence/smf.json` 首次从已固定的 PyPI URL 获取参考 wheel，并按 [pretty-midi 的 example.mid Git blob](https://api.github.com/repos/craffel/pretty-midi/git/blobs/8e0f81fe144584359c297aa41e0330c4657a163d) 获取公开乐曲；二者核验 SHA-256 后仅存于 `.work/smf-reference`。已有缓存时省略 `--fetch` 即可离线复跑。参考 MIT 库 Mido 和外部乐曲不打包，不据上游仓库许可推断音乐作品的再分发授权。需要已安装 MoonBit、Node、Python 和可供 Mido 使用的 Python packaging。固定乐曲只代表所测文件，跨类型、控制器和异常边界另有自制测试。

## 从带弯音的 MIDI 还原音高指令

`pitch_track(song, hz, include_drums=false)` 接收 128 项键根频率；遇到空键保留跳过计数。一个音在延音期间仍跟随该声道的弯音轮、RPN 弯音灵敏度、声道粗调与细调。每次实际音高改变开始一段新的半开区间。声道音量或声像变化不会把音高曲线切碎。不插值、不推测音源的滑音平滑；这些数值是文件发出的音高指令，没有测量实际扬声器的声频。调音 SysEx 和未解释的数据写入会报告计数；输入包含这些信息时不保证实现该设备最终输出的音高。默认跳过通道 10（零基 9）；显式包含时将其当作有音高的键处理，不能据此还原真实打击乐器。

独立 JS 入口 `pitch_segments(data,scl,kbm,use_map,include_drums)` 返回 JSON，按音符、段开始时间排列。空 SCL 且无 KBM 时采用 A4=440 的十二平均律；传入 SCL 时可替换键根频。段含原键、声道（0–15）、声部音色、力度、tick 与秒边界、根频率、偏移半音和最终 Hz。缺省最多 32,768 段，超限整次失败，不输出局部结果。库调用者可设置 1 至 131,072 段的明确预算。需要完全相同 tick 的顺序信息时可直接读取原始事件；相同 tick 的零时长状态不会产生一段音频。

`python -B tools/check_smf_pitch.py --report evidence/smf-pitch.json` 通过独立 Mido 解码、逐 tick 处理和十二平均律公式，核对公开乐曲 305 次弯音指令产生的 4,316 段（过滤通道 10 的 888 个鼓音，有一条未解释 SysEx）。另一个有理数调律输入由同一脚本生成，跨越延音踏板和 RPN 灵敏度变化，逐段核对 660 Hz、1320 Hz 等输入指令。

## 现有 MoonBit 项目

[CAIMEOX/midi 0.1.0](https://mooncakes.io/docs/CAIMEOX/midi@0.1.0) 已提供解析与写出。本项目的产物是调律工作流，SMF 编解码不作为新颖性主张。检查已发布 ZIP 可见其源文件清单将 *.mbt 指向 native，API 的 SysEx 构造不单独携带 F0/F7 起始状态，也未提供音符演奏视图或变速/弯音曲线。用 `python -B tools/check_smf_moon.py --fetch --report evidence/smf-moon.json` 可验证该版本附带的同一 MIDI 输入，固定文件有 10 轨、1,648 个事件、691 个音符。此项证明相同数据可用，不表示已有外部用户采用。本地没有因该包原始清单与当前 MoonBit 不同而改动上游实现，并且不分发外部乐曲或上游包。
