# 持续集成与本地复现

GitHub 工作流在 push、pull request 或手动触发时运行。它在 Ubuntu 24.04 上安装 Node.js 24、Python 3.13、MoonBit 编译器 `1.0.0-rc3+59b6157b9` 及同版 core。工作流按 SHA-256 核对两个 MoonBit 归档，并以完整提交 SHA 固定其使用的 GitHub Actions。仓库令牌仅有读取权限。[工作流配置](../.github/workflows/test.yml) · [MoonBit 官方下载](https://www.moonbitlang.com/download) · [GitHub Actions 安全使用指南](https://docs.github.com/en/actions/reference/security/secure-use)

在项目根目录执行以下命令。准备好上述工具及 Git 后，验证过程只使用仓库文件和机器上的工具，不依赖 Mooncakes 账号、第三方测试语料缓存或浏览器。

```sh
python -B tools/check_ci.py
```

| 检查对象 | 通过条件 |
| --- | --- |
| 工程 | 格式检查通过，JS、Wasm-GC 各自在 debug 和 release 下通过 `moon check` 和 `moon test`，四组均开启 `--deny-warn`，重新生成的 JS 公共接口与仓库快照一致。 |
| 应用 | 两份 HTML 与两份 Node 模块构建成功。测试搬移并调用模块，用 65 位十进制参考模型核对 6,144 个键位，检查 Studio 命令行、WAV 音高及 MIDI 文件大小边界。 |
| 工程默认包 | 在空输出目录打包，ZIP 文件清单与六个库包的源码及必要元数据精确相符，每项与源码逐字节相同。从 ZIP 解出的库在独立工作区通过双后端消费测试。 |
| Mooncakes 配置对应的候选包 | 读取项目中的目标命名空间与版本，核验实际候选 ZIP、包内 README 示例、双后端消费与重复打包结果。最终清单须与工程默认包一致。[候选包说明](mooncakes.md) |

RC3 改用 `capacity=` 和 `write_bytesview`。MTS 的 Receiver 与 StreamReader 保留公开方法，内部字段由抽象类型封装。RC3 的 JSON 解析器在深度阈值处可切换为迭代解析。为保留旧版限制，渲染入口在解析前检查容器深度，忽略字符串中的括号及转义字符。CI 用同一份合法乐谱验证 12 层通过、13 层拒绝及重复键拒绝。

## 0.2.1 发行时的记录

2026-12-12 已在 Windows 源码副本用 Node.js 24.24.0、Python 3.13.7 及 MoonBit `0.10.17+093cb8f9c`通过同一入口。项目测试 JS 79/79、Wasm-GC 77/77，工程默认包下游各 78/78，两个包的文件清单各有 62 项。工作流经 actionlint 1.7.12 静态检查，Linux 工具链与 core 下载字节的摘要均已核对。发行提交 `65007b0` 也已在 GitHub 托管 Ubuntu 24.04 完成整个工作流，所有步骤均成功。[对应成功运行](https://github.com/WYT-ai-nb/KeyTemper/actions/runs/48845684543) · [main 分支 CI](https://github.com/WYT-ai-nb/KeyTemper/actions/workflows/test.yml?query=branch%3Amain)。浏览器实测与第三方音乐实现的参考结果见[完整复验说明](studio-review.md)。

## 开发历史和公开输入

工作流取回完整 Git 历史，先核对固定的 0.2.1 提交链及随附报告。使用源码 ZIP 时，可以阅读逐项说明，或在完整克隆里运行第一条命令。构建后的公开样例验证另需访问 GitHub 附件和 Mooncakes。受托管环境限制，音源测量在本机单独执行，常规 CI 覆盖原谱弯音检测、严格拒绝与 MTS 导出回读。

```sh
python -B tools/verify_history.py
python -B tools/check_ci.py
python -B tools/check_public_tuning_case.py --fetch
moon update
python -B tools/check_registry_install.py
python -B tools/check_registry_ensemble.py
```

推送及手动运行都会执行公开样例、注册表独立安装和三库联用验证。拉取请求运行历史、构建和本地测试。若上游资源无法下载，记录中会标出对应步骤。验收时请核实运行的提交号以及每一步的实际状态。[提交链](acceptance/history.md) · [原始故障样本](acceptance/demand.md) · [三库联用](acceptance/interop.md) · [软音源播放](acceptance/walkthrough.md)
