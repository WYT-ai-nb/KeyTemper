# KeyTemper 0.2.1 的开发记录与复查方法

从首份使用约定到公开的 `v0.2.1`，Git 共记录了 16 次提交。其中 5 次修改运行代码，5 次实现或修改验证、构建和发行工具，1 次建立功能约定并提供原创样例，5 次只更新说明和实测记录。每项只计一次。评审可直接查看下表链接中的实际增删内容。[逐项机器记录](../../evidence/history-0.2.1.json) · [公开版本](https://github.com/WYT-ai-nb/KeyTemper/releases/tag/v0.2.1)

## 署名与时间

前 14 次提交集中在北京时间 2026 年 12 月 11 日 15:06 至 12 日 00:19，作者字段为 `KeyTemper local development`。首次公开推送带入这段本地历史。12 日 02:15 和 02:19 的两次发行提交署名 `WYT-ai-nb`。12 日查询 GitHub 时，前 14 条记录的关联账号为空，后两条关联该账号。提交时间只记录版本入库时点，无法据此推算工时。历史中保留本地署名，个人贡献还需结合技术讲解和复演判断。[GitHub 提交与账号字段](https://api.github.com/repos/WYT-ai-nb/KeyTemper/commits?sha=fd9cb0620d24efcaf770cf03f8baf712aefe12a2&per_page=100)

## 哪次修改解决了什么问题

| 北京时间 | 提交差异 | 性质 | 可检查的变化 |
|---|---|---|---|
| 12-11 15:06 | [5578ab7](https://github.com/WYT-ai-nb/KeyTemper/commit/5578ab7ced0f3a544c9d03e16d9b1a8978e35b56) | 约定和样例 | 确立 M1–M4 的失败条件，加入两份音阶和白键映射。 |
| 15:13 | [cd2d732](https://github.com/WYT-ai-nb/KeyTemper/commit/cd2d73216aaf841d8d97a8e0a476f69d444be12d) | 运行代码 | 区分音分与比值，按参考音和空键映射计算音高，配套解析与键位测试。 |
| 15:15 | [4062c45](https://github.com/WYT-ai-nb/KeyTemper/commit/4062c45f1601d4f8951570b3093426ad165e6227) | 运行代码 | 通过 MoonBit 接口桥在浏览器与命令行使用同一套调律实现。 |
| 15:16 | [855adeb](https://github.com/WYT-ai-nb/KeyTemper/commit/855adebaf7c71bbcafa4990745907737e85fe51e) | 验证工具 | 加入公开音阶集合、Surge 对照、独立数值模型和浏览器下载检查。 |
| 15:16 | [34376a7](https://github.com/WYT-ai-nb/KeyTemper/commit/34376a7bca7a04260e69e5472596bb93ff7255f6) | 说明和记录 | 写入上一个提交的 0.1 包复验结果和兼容范围。 |
| 16:05 | [1b987ca](https://github.com/WYT-ai-nb/KeyTemper/commit/1b987ca4ce6b361bf3301ff43f7bcba9eed24c9c) | 运行代码 | 加入整曲计时、弯音分配、MTS 收发、PCM 输出和 MoonSynth 接入。 |
| 16:06 | [4c4f134](https://github.com/WYT-ai-nb/KeyTemper/commit/4c4f134542db517b5a7fc3be0a4bf04a846e8709) | 运行代码 | 打通 Studio 网页与 CLI，加入 M5–M7、文件互操作和独立音源检查。 |
| 16:07 | [cd9b3eb](https://github.com/WYT-ai-nb/KeyTemper/commit/cd9b3ebb880ae3dd757465ecc35772dcd20024e1) | 验证工具 | 对 Git 快照和独立源码包分别按生产文件清单统计行数。 |
| 16:08 | [4b009ee](https://github.com/WYT-ai-nb/KeyTemper/commit/4b009eea6e98572802f26a9b5819826b23ca2463) | 发行工具 | 构建独立分发包，验证归档和下游使用。 |
| 16:09 | [bb0c320](https://github.com/WYT-ai-nb/KeyTemper/commit/bb0c320b108acd73cae1a499b0c8eea798c0fc75) | 验证工具 | 用独立软件音源播放导出的 MIDI，从波形测量调律差异。 |
| 16:09 | [4dbf7c4](https://github.com/WYT-ai-nb/KeyTemper/commit/4dbf7c4613beaad94edf01ec6f69363047dc6a86) | 说明和记录 | 保存上一个提交的 0.2.0 干净环境重建结果。 |
| 12-12 00:18 | [1f224ad](https://github.com/WYT-ai-nb/KeyTemper/commit/1f224adc7ea2b11afab259d6058fad6d9b2be23d) | 运行代码 | 修正跨设备调律状态和静音判断，增加同音重叠分轨及整曲验证。 |
| 00:18 | [9e038b4](https://github.com/WYT-ai-nb/KeyTemper/commit/9e038b41516bd673cacebf1dc62375b1d4844327) | 说明和记录 | 写入上一个提交的 7,130 行逐文件清单。 |
| 00:19 | [e99ac17](https://github.com/WYT-ai-nb/KeyTemper/commit/e99ac176d796d2f8f345bb88c75614103f275d9b) | 说明和记录 | 保存上一个提交的 0.2.1 复验结果及分发记录。 |
| 02:15 | [65007b0](https://github.com/WYT-ai-nb/KeyTemper/commit/65007b0f1350c920293c32eb5686fe2154f3742c) | 发行工具 | 为公开包生成命名空间、验证下游安装，固定 CI 工具链。 |
| 02:19 | [fd9cb06](https://github.com/WYT-ai-nb/KeyTemper/commit/fd9cb0620d24efcaf770cf03f8baf712aefe12a2) | 说明和记录 | 记录实际 Mooncakes 安装、双后端用例及托管 CI 结果。 |

**复演一处具体修正。** 两个重叠的同音事件如果共用一个输出通道，接收端可能在第一个音结束时提前释放第二个。在仓库根运行 `moon test score --target js --deny-warn`。其中 `1f224ad` 引入的用例在 tick 1 同时按下 16 个同音，超过 15 个旋律通道。预期两份独立分轨分别承载 15 个音和 1 个音。全部音符在 tick 48 结束，两份乐谱的末尾均保留至 tick 96。[分轨实现](https://github.com/WYT-ai-nb/KeyTemper/blob/1f224adc7ea2b11afab259d6058fad6d9b2be23d/score/stems.mbt) · [同音分轨测试](https://github.com/WYT-ai-nb/KeyTemper/blob/1f224adc7ea2b11afab259d6058fad6d9b2be23d/score/stems_wbtest.mbt)

## 复核 Git 与公开发行是否对应

从包含本页的完整克隆根目录执行。需要 Git 和 Python 3.11 或更高版本。下载的源码 ZIP 缺少 Git 历史，阅读时可直接使用上表各项提交链接。

```sh
python -B tools/verify_history.py
python -B tools/verify_history.py --online
```

第一条命令沿发布提交回到根提交，核对连续父链、作者、时间、改动文件数和稳定补丁 ID，并读取 4 份历史报告，确认它们各自绑定实际被测的父提交。空提交、重复补丁或与记录不符会使检查失败。生产代码采用项目已有的逐文件统计口径。补丁 ID 只能检查补丁是否重复，仍需人工判断内容价值。[核验代码](../../tools/verify_history.py) · [代码范围](../../tools/source_size.py)

第二条命令另行匿名查询 GitHub，核对基线的 16 个提交、账号关联、发行标签、两次成功的推送工作流及离线包与库包的公开 SHA-256。核对固定在 `fd9cb06`，后续提交可从主分支单独查看。需要重试时，网络或 API 限流会在命令行显示。[首次公开推送 CI](https://github.com/WYT-ai-nb/KeyTemper/actions/runs/48845684543) · [发行标签对应 CI](https://github.com/WYT-ai-nb/KeyTemper/actions/runs/48846093806) · [后续改动](https://github.com/WYT-ai-nb/KeyTemper/compare/v0.2.1...main)
