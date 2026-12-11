# 复现与许可

本页的 release.py 指令只适用于历史标签 v0.1.0-local。0.2.x 请使用 tools/studio_release.py，见[新版复验说明](studio-review.md)。下方关于 Scala、Surge 与单键工具的验证仍适用。

从源码构建与运行的最短命令见 [README](../README.md)。从含本地 Git 历史的工程运行 `python -B tools/release.py verify`，会从 HEAD 另取干净目录测试、比较独立分发物，并把纯 MoonBit 库放入只含包和消费者的临时工作区复跑。随后 `python -B tools/release.py seal` 将当前干净交付提交打包。网络不会在这两步被自动调用；重新安装 MoonBit 等工具需单独准备。

## 三条独立验证路径

1. Scala 官方语料来自 [scales.zip](https://www.huygens-fokker.org/docs/scales.zip)。归档 SHA-256 在 [报告](../evidence/scala-archive.json)。将相同文件放在 `.work/scales.raw.zip`，运行 `python -B tools/check_archive.py .work/scales.raw.zip`。只解析音阶并按 38 位十进制预期核对各音程，不把能解析写作已通过所有音乐工作流验证。下载快照更换时程序会显式拒绝，历史文件已留在本机缓存中。
2. 参考实现使用 [Surge tuning-library 固定提交](https://github.com/surge-synthesizer/tuning-library/tree/d6fcc08f938cc2ad812b82f83e59e2b4070afdb7)，另有[真实 Surge 音色库资源](https://github.com/surge-synthesizer/surge/tree/4bf71e6ad022e2b6d57e535cd67b404a4718f331/resources/data/tuning_library)。联网运行 `python -B tools/public_samples.py` 仅将固定源码和样本下载至 `.work`；缓存就绪后可断网。用 C++20 编译下方的独立调用器；Windows 实测 w64devkit GCC 16.2.0，使用了 `-static`，预包含标准头以适配该编译器，上游文件未改。
3. 独立原创样本与 65 位十进制模型通过 `python -B tools/check_decimal.py` 验证，不需要外部库。网页通过 `python -B tools/check_browser.py --public` 验证，需要本机 Node 24、Python Playwright 和 Edge/Chromium。可传 `--browser`；没有公开样本时省略 `--public` 运行合成用例。检查振荡器的启动频率、界面、下载和无网络请求，不验证扬声器声压或人耳听感。

```sh
g++ -std=c++20 -O2 -static -include cstdint -I .work/tuning-library-d6fcc08f938cc2ad812b82f83e59e2b4070afdb7/include tools/oracle.cpp -o .work/oracle.exe
python -B tools/check_surge.py --oracle .work/oracle.exe
```

纯库及自制示例按 [MIT](../LICENSE) 分发。MoonBit core 使用 Apache-2.0 并保留完整上游 NOTICE（含数学函数的 Sun 等署名），编译器嵌入部分按 [MoonBit 编译器许可例外](https://github.com/moonbitlang/moonbit-compiler/blob/d4ada10d212b5376f7f8bf49cd2fbaa275a395df/LICENSE.TXT)的 MIT 选项处理。两种含 JS 的交付物均嵌入这些许可，详见 [归属](../licenses/SOURCES.txt)。测试参考 Surge tuning-library 为 MIT，编译器、外部参考源码和二进制、第三方音阶与 KBM（包括许可不确定的档案资源）均不分发。没有使用外部音频、字体、网页 CDN 或试听录音。
