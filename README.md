# KeyTemper Studio 0.2.1

把一首已有 MIDI 乐曲放进自选的 Scala 音阶，试听真实波形，再导出给其他音乐软件。乐曲的时间、调律和发声是三个独立环节。库在 MoonBit 的 JS、Wasm-GC 后端可用；离线网页和 Node 工具使用同一套 MoonBit 算法。无需上传文件，不控制实体设备。

## 不装软件就能试

从 [GitHub Release 下载离线包](https://github.com/WYT-ai-nb/KeyTemper/releases/download/v0.2.1/KeyTemper-0.2.1-offline.zip)，解压后用 Windows 桌面 Edge 打开 **KeyTemper-Studio.html**。默认有一首原创的七音短句，按“生成试听 WAV”，再点播放器。把“31 平均律”切换为“十二平均律”，重算这首乐曲，即可比较同一个键的音高。可以选自己的 MIDI、SCL 和 KBM 文件，保存 WAV、带弯音的 MIDI 或调律 SysEx。通用 WAV 使用振荡器音色；不模拟完整的 General MIDI 乐器音色库。原单键工作台仍可用 **KeyTemper.html** 打开。

压缩包的 `audio/` 中另有同一段原创旋律的两份 WAV，由未经改动的第三方 MoonBit 项目 **MoonSynth** 实际合成。独立适配器使用上游公开接口；听音文件不是乐器厂商的录音。实测 MIDI 70 的音频频率分别为 466.163800 Hz 和 470.527138 Hz。[接入过程与限制](docs/render.md) · [测频记录](evidence/render-host.json)。

## 命令行

以下命令在解压后的目录运行，需 Node 24。所有文件输出均须是新路径。CLI 的原子写入使用硬链接，目标文件系统需支持硬链接（本机在 NTFS 验证）；失败会报错，不会覆盖旧文件。音频时界单位为秒；命令行 MIDI 通道选项使用 1–16，WAV 通道编号从 0 起。

```sh
node KeyTemper-Studio.mjs inspect examples/phrase.mid
node KeyTemper-Studio.mjs render examples/phrase.mid --scl examples/studio31.scl --kbm examples/studio31.kbm --out my-song.wav
node KeyTemper-Studio.mjs bend examples/phrase.mid --scl examples/studio31.scl --kbm examples/studio31.kbm --out my-song.mid
node KeyTemper-Studio.mjs stems examples/phrase.mid --scl examples/studio31.scl --kbm examples/studio31.kbm --out my-parts
node KeyTemper-Studio.mjs pitch-track my-song.mid --csv
node KeyTemper-Studio.mjs syx-export --scl examples/equal.scl --out equal.syx
node KeyTemper-Studio.mjs syx-inspect equal.syx
node KeyTemper-Studio.mjs --help
```

`table`、`divide`、`rotate`、`select`、`anchor` 和 `scala-from-csv` 用于创建与转换调律；`compare` 和 `keyboard` 帮助判断哪些键发生了变化、哪些音高能保留在弯音范围内。MTS 支持输出前的 `syx-range` 与更新已有音色程序的 `syx-delta`。若两份表没有变化，无 SysEx 消息可发，返回 `written:false` 且不创建文件。普通音高表的空键表示不发声，MTS 中的“不改变”沿用接收端原有音高。两者不能混用。导出绝对调律时默认拒绝越界音，可显式 `--skip-outside` 并检查跳过的键号。

如果弯音文件所需的并发通道超过单个 MIDI 接收器的容量，`stems` 会生成同步的多份 MIDI。让每份文件从同一位置开始，并分别路由到独立音源实例或 MIDI 端口。按需开启 `--simplify`，再检查 `manifest.json` 中省略的原曲表情数。具体限制见[实现边界](docs/music-scope.md)。

## 一个音阶，两种实际键盘布局

用公开版本的 `maya0513/music` 写入四个音，KeyTemper 读取相同的 31 平均律音阶和两份不同的 KBM，最后用 `maya0513/audio` 解码 WAV。两次演奏的 A4 都是 440 Hz，G♯5 却从约 841.51 Hz 变到 822.91 Hz。这正是开发者需要处理键盘映射的地方。另用用户提交给 Surge XT 的历史样例对照，128 键均符合随帖的 Scala 参考表。[三库联用](docs/acceptance/interop.md) · [公开需求和故障复验](docs/acceptance/demand.md)

原曲已有弯音轮动作时，先用 `pitch-track` 检查音高变化。支持 MTS 整表和程序选择的软音源可以单独加载调律表。我们在 Gervill 上重放原始乐句，50 音分的弯音实测保留 49.94 音分。[原曲与通道对照](docs/acceptance/walkthrough.md)

## 评委复演与公开发行

用离线成品中的同一个键，依次核对 Scala 目标频率、导出 MIDI 的弯音以及 WAV 实测音高。评委手册给出七条命令、预期数值和各项失败条件。[评委验收说明](docs/acceptance/README.md) · [一页申报书](docs/acceptance/KeyTemper-项目申报书.md) · [开发记录与署名](docs/acceptance/history.md) · [五轮自审](docs/acceptance/five-reviews.md)

在自己的 MoonBit 工程中运行 `moon add WYT-ai-nb/keytemper@0.2.1` 安装六个库包。公开安装复验逐一核对了 62 个文件，JS 和 Wasm-GC 均通过六包联合示例与 README 示例。仓库中用于构建网页和 CLI 的开发模块名为 `local/keytemper`。[正式库包](https://download.mooncakes.io/user/WYT-ai-nb/keytemper/0.2.1.zip) · [安装实测](evidence/registry-install-0.2.1.json) · [安装与构建](docs/mooncakes.md)

当前 `main` 使用 MoonBit `1.0.0-rc3+59b6157b9`。在仓库根目录执行 `python -B tools/check_ci.py`，可严格检查 JS 和 Wasm-GC 的 debug、release 四种组合。已发布的 [Mooncakes 0.2.1](https://mooncakes.io/docs/WYT-ai-nb/keytemper@0.2.1) 和 GitHub 发行附件保留原版内容。要复测已发布包，请运行 `moon update` 和 `python -B tools/check_registry_install.py`。该脚本会在空白工程中核对模块名及包内 README 示例。

增补提交 `b53e774` 在 GitHub 托管 Ubuntu 24.04 完成构建、历史核对、Surge XT 公开附件复测和三库联用。[该次运行](https://github.com/WYT-ai-nb/KeyTemper/actions/runs/48923357674) · [main 分支 CI](https://github.com/WYT-ai-nb/KeyTemper/actions/workflows/test.yml?query=branch%3Amain) · [本地重跑](docs/ci.md)

## 开发与复验

| 模块 | 做了什么 |
|---|---|
| 根包 | SCL/KBM 解析与写出、频率表、CSV 回存、调律比较 |
| smf | 标准 MIDI 0/1 文件、拍号和速度图、延音、RPN 和按文件指令计算的分段音高 |
| bend、score | 量化弯音、分配同时发声的通道、按时段取乐谱、调律乐曲写回 |
| mts | MIDI Tuning Standard 的请求、整表、单键、八度消息与程序状态 |
| render | 分块复音合成、WAV 读取与输出、单音检测 |

运行下列命令可从源码重建应用并复测。公开注册表的库包可用上面的安装命令获取。执行 `tools/studio_release.py verify` 时须在含对应提交的本地 Git 工程中运行。完整复验及公开输入的可选准备见 [验收自查](docs/studio-review.md)。源码 ZIP 不包含外部乐谱、编译器、缓存或参考实现。

```sh
moon test --target js --deny-warn
moon test --target wasm-gc --deny-warn
python -B tools/build_studio.py
python -B tools/check_studio.py
python -B tools/source_size.py
```

[实现界限](docs/music-scope.md) · [SMF](docs/smf.md) · [MTS](docs/mts.md) · [渲染](docs/render.md) · [Scala API](docs/api.md) · [0.2.1 验收复验](docs/acceptance-0.2.1.md) · [历史选题调查](docs/research.md) · [申报事实底稿](docs/proposal-facts.md) · [第三方许可](docs/studio-licenses.txt)。首版的功能与验收记录保存在[早期提交](https://github.com/WYT-ai-nb/KeyTemper/commit/34376a7)。
