# Mooncakes 安装与发行复验

0.2.1 已发布至 Mooncakes。要在自己的 MoonBit 工程中使用六个库包，可运行以下命令。[包说明和 API 用例](https://mooncakes.io/docs/WYT-ai-nb/keytemper) · [下载指定版本](https://download.mooncakes.io/user/WYT-ai-nb/keytemper/0.2.1.zip)

```sh
moon add WYT-ai-nb/keytemper@0.2.1
```

2026-12-12，从空白下游工程安装公开版本，`moon tree --json` 显示该版本的来源为 `registry`。安装文件的内容逐项匹配公开 ZIP 中的 62 个文件，公开 ZIP 的 SHA-256 为 `6c53d2a548110a21a59c53c0bef6dcea8f877ca6373a61dbe85ea46c0cee0304`。六包联合调用和包 README 示例在 JS 与 Wasm-GC 上分别通过 2/2。[公开安装记录](../evidence/registry-install-0.2.1.json)

在本仓执行以下命令可复跑这项联网验证。若需同时比对本地发行候选，加 `--candidate` 和候选 ZIP 路径。[验证脚本](../tools/check_registry_install.py)

```sh
python -B tools/check_registry_install.py
```

## 版本和模块名

仓库根模块 `local/keytemper` 用于同一工程内的库、网页和 CLI。发布准备脚本会把六包源码、接口和 `PACKAGE.md` 中的路径改为 `WYT-ai-nb/keytemper`。外部工程应按上方命令安装，使用 `import { "WYT-ai-nb/keytemper" @kt }`。注册表复验会核对归档摘要、包清单、README 和安装后的每个文件，并执行 README 中的测试。

`main` 的 RC3 修复尚未发布为新版本。复验 0.2.1 时请使用原始发行包或直接从注册表安装。用当前源码重建的候选包与 0.2.1 的文件内容有差异。

## 从本地工程复跑

需要 Git、Python 3.11 或以上、MoonBit 和可用的 JS/Wasm-GC 测试环境。从工程根目录运行以下命令。

```sh
python -B tools/prepare_mooncakes.py --configured
```

程序在 `.work/mooncakes/` 下创建新的输出目录。若要指定位置，加 `--output` 和一个尚未使用的目录。每次执行会打印实际路径。以下文件共同构成本地候选。

| 文件或目录 | 用途 |
|---|---|
| `source/` | 62 个候选文件。模块清单、包清单、六包公开接口和包说明均采用目标命名空间。 |
| `WYT-ai-nb-keytemper-0.2.1.zip` | `moon package` 在该命名空间实际生成的归档。 |
| `checksums.txt` | 该次运行生成的 ZIP 的 SHA-256。 |
| `report.json` | 状态为 `pass` 时，源文件、ZIP 中每个文件和最终目录重打包的每个文件均已比对。记录两个后端的测试数。 |

候选读取 `evidence/studio-release.json` 中列出的纯库文件。源代码在候选目录编译；核心实现使用 MoonBit core。网页、CLI 和可选外部软音源接入位于完整工程包。候选中保留 MIT 许可证和包级 README。下游测试从本次 ZIP 另行解压，通过一个临时 `moon.work` 导入六个包并运行调律、分轨 MIDI、WAV 和包 README 的例子。这个工作区测试同时运行库内及下游测试。

已实测源模块 JS 与 Wasm-GC 各 77/77，下游工作区在两个后端各 79/79（包含源模块测试、六包调用、README 示例）。独立安装后运行的两项下游测试见本页开头的公开安装记录。

`moon package` 会考虑 Git 忽略规则。工程根目录忽略了 `.work/`，因此脚本在专用缓存目录 `.work/mooncakes/` 初始化一个空的 Git 根以限定忽略规则。候选的 `source/` 中只有 62 个分发文件；初始化缓存 Git 根不会产生提交。手动移动候选目录后可用 `moon package` 再生成归档，并据 `report.json` 清单核对数量及内容。

## 分发目录

工程根模块 `local/keytemper` 用于构建离线网页和 Node CLI。注册表分发目录为配置生成的 `source/`。其中 `moon.mod` 声明公开的模块名、版本、许可证和 GitHub 仓库。每次构建都应将 `report.json` 的文件清单与成品 ZIP 核对。[目标配置](../tools/mooncakes-target.toml) · [MoonBit 包管理与发布流程](https://docs.moonbitlang.com/en/stable/toolchain/moon/package-manage-tour.html)

## 其它本地预演方式

`--rehearse` 使用演练命名空间和保留的 `.invalid` 地址，供验证发布配置迁移。`--namespace <名称> --repository <GitHub HTTPS URL>` 用于显式提供其它坐标。这些命令均只生成本地候选和测试报告。
