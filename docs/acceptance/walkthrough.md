# 从琴键到成品的三次复演

在完整源码目录运行以下命令。构建 Studio 需要项目指定的 MoonBit 工具链和 Python 3.11 以上版本。若已有离线包，可以用包内的 `KeyTemper-Studio.mjs` 代替 `artifacts/KeyTemper-Studio.mjs`。演示用的 [wheel.mid](../../examples/wheel.mid) 是本次新增的原创乐句，随新版验收材料提供。[构建要求](../ci.md)

## 同样是 31 等分，为何键 61 有两个答案？

Surge XT 的历史案例指定键 60 为 400 Hz，映射从键 69 起每 12 键重复一次。参考键相差 −9 个键，按 `−9 = −1 × 12 + 3` 得到上一周期的第 3 号位置（从零计）。两个相邻位置 3 和 4 映射到音级 8 和 10，因而键 61 上升两级。应得 `400 × 2^(2/31) ≈ 418.294 Hz`。假设相邻键只升一级会得到 409.045 Hz。直接检查参考键会同时放过这两种计算。[映射算法](../../tuning.mbt) · [上游案例和原始附件](demand.md)

```sh
python -B tools/build_studio.py
python -B tools/check_public_tuning_case.py --fetch
```

现场可把映射起点移回一个完整周期。脚本在临时副本中把中键 69 改为 57，再比较 128 键。若频率发生变化，检查负余数的归一化及参考音与目标音是否在同一套音级坐标下换算。

## 原曲已经有弯音，如何保留演奏动作？

这段乐句在第一通道按住键 70，第二秒上推半个半音，第三秒回中，再由第二通道演奏同一个键作对照。先用 `pitch-track` 读出 4 个时间段。默认 `bend` 在 tick 96 检出已有弯音，应以退出码 2 拒绝并且没有生成目标文件。若主动选择 `--simplify`，原有弯音会被省略。下列命令使用新输出文件名。

```sh
node artifacts/KeyTemper-Studio.mjs pitch-track examples/wheel.mid --csv
node artifacts/KeyTemper-Studio.mjs bend examples/wheel.mid --scl examples/studio31.scl --kbm examples/studio31.kbm --out strict.mid
```

在支持 MIDI Tuning Standard 整表和程序选择的音源中，可以保留原始 MIDI 文件，让音源先加载调律表。示例把调律放在程序 3，第一通道通过 RPN 00 03 选择该程序，第二通道沿用原调律。这样原曲的弯音轮仍能控制演奏中的上推和回中。[整表及空键语义](../mts.md) · [Gervill 通道处理](https://github.com/openjdk/jdk8u/blob/master/jdk/src/share/classes/com/sun/media/sound/SoftChannel.java)

```sh
node artifacts/KeyTemper-Studio.mjs syx-export --scl examples/studio31.scl --kbm examples/studio31.kbm --program 3 --out program3.syx
python -B tools/check_mts_expression.py --cli-only
```

| 对照点 | 原曲实测 Hz | 加载调律表后实测 Hz |
|---|---:|---:|
| 第一通道起音 | 466.156 | 470.537 |
| 上推弯音 | 479.833 | 484.309 |
| 回中 | 466.156 | 470.537 |
| 第二通道同键 | 466.156 | 466.156 |

完整音源实验用 Java 8 自带的 `jjs` 与 Gervill，指定本机已获许可的 GM 音色库。省去 `--cli-only` 即可复跑。若路径未自动识别，使用 `--jjs` 和 `--soundbank`。实验用相同原曲播放两次，从每个阶段的三个 200 毫秒窗口独立测频，取中位数。预期弯音为 50 音分，实测 49.944 音分。目标通道在三个阶段相对原演奏都应升高约 16.129 音分，对照通道应保持原值，任一相对偏差超过 1.25 音分即失败。[音频结果](../../evidence/mts-expression.json) · [播放脚本](../../tools/check_bend_host.js) · [复验入口](../../tools/check_mts_expression.py)

本例使用完整键盘映射、固定弯音范围和指定音色。已有调律切换、控制器重置、稀疏映射或音源实现差异都可能影响结果，需逐项检查。硬件响应及其他音色库的精度尚待独立验证。

## 15 个旋律通道够不够？

MIDI 1.0 的弯音作用于整个通道。同一时刻的两个音即使弯音相同，音色、混音状态不同也要分开。相同输出键重叠时，先结束的音可能提前关掉另一个，分配器也会分开处理。默认给鼓保留第 10 通道，余下 15 个通道用尽就报告失败。分轨可保留时值和速度图，各文件须分别路由到独立端口或音源。[分配条件](../../bend/allocator.mbt) · [分轨实现](../../score/stems.mbt)

```sh
moon test score --target js --deny-warn
moon test score --target wasm-gc --deny-warn
```

在 361.265 秒的公开乐谱中，单一接收器耗尽可用通道，显式简化不支持的原曲表情后分成 14 份。分轨份数取决于原通道分组及每组同时需要的声部，不能用它反推峰值通道数。[整曲逐事件核对](../../evidence/song-stems.json) · [支持范围](../music-scope.md)
