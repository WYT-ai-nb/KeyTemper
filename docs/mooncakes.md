# Mooncakes 发布配置与本地验收

正式候选使用 `WYT-ai-nb/keytemper@0.2.1`，配置中的拟议仓库为 `https://github.com/WYT-ai-nb/KeyTemper`。Mooncakes 模块名前缀须对应发布账户。仓库地址、包名、版本和元数据可在工程内复核。[目标配置](../tools/mooncakes-target.toml) · [MoonBit 模块配置](https://docs.moonbitlang.com/en/stable/toolchain/moon/module.html)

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

候选读取 `evidence/studio-release.json` 中列出的纯库文件。源代码在候选目录编译；核心实现使用 MoonBit core。网页、CLI 和可选外部软音源接入位于完整工程包。候选中保留 MIT 许可证和包级 README。下游测试从本次 ZIP 另行解压，通过一个临时 `moon.work` 导入六个包并运行调律、分轨 MIDI、WAV 和包 README 的例子。这里的工作区解析验证已打包的精确内容。注册表在线安装需要在实际发布之后另行复核。

已实测源模块 JS 与 Wasm-GC 各 77/77，下游工作区在两个后端各 79/79（包含源模块测试、六包调用、README 示例）。本次配置以 GitHub 和 Mooncakes 的拟议公开坐标生成；远端仓库权限、注册表账户和版本占用情况需在正式发布时核对。

`moon package` 会考虑 Git 忽略规则。工程根目录忽略了 `.work/`，因此脚本在专用缓存目录 `.work/mooncakes/` 初始化一个空的 Git 根以限定忽略规则。候选的 `source/` 中只有 62 个分发文件；初始化缓存 Git 根不会产生提交。手动移动候选目录后可用 `moon package` 再生成归档，并据 `report.json` 清单核对数量及内容。

## 正式发布时使用的目录

选用 `report.json` 中 `mode` 为 `configured-local-candidate`、包名/仓库/版本与本人确认值一致的那次运行。发布操作者先核实有权操作 `WYT-ai-nb`、目标 GitHub 仓库和该版本的可用性；取得实际发布授权后，工作目录应为该候选的 `source/`，以其中的 `moon.mod` 为准。工程根目录的 `local/keytemper` 服务于原本的离线应用和本地验收标签。正式发布命令会把当前模块送到注册表，授权后按官方发布流程操作。[MoonBit 包管理与发布流程](https://docs.moonbitlang.com/en/stable/toolchain/moon/package-manage-tour.html)

公开可用后，下游开发者在一个独立工程声明 `WYT-ai-nb/keytemper@0.2.1`，在无本地库映射的目录运行包说明中的 test。保留注册表文档页、解析版本及 CI 成功记录供正式验收填写。

## 其它本地预演方式

`--rehearse` 使用演练命名空间和保留的 `.invalid` 地址，供验证发布配置迁移。`--namespace <名称> --repository <GitHub HTTPS URL>` 用于显式提供其它坐标。这些命令均只生成本地候选和测试报告。
