<div align="center">

<img src="docs/assets/app-icon.png" width="84" alt="轻右">

# 轻右 QingYou

**在访达里右键，新建文档、调整图片、整理 PDF。**

[![开发版 0.4.0](https://img.shields.io/badge/preview-0.4.0-156CE5)](https://github.com/oiiizhou/QingYou/releases/tag/preview-0.4.0)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-252A31?logo=apple&logoColor=white)
![Apple Silicon 与 Intel](https://img.shields.io/badge/Universal-Apple%20Silicon%20%2B%20Intel-53687C)
[![MIT License](https://img.shields.io/badge/License-MIT-238656)](LICENSE)

免费使用，坚持开源。无需注册，文件在你的 Mac 上处理。

[**下载 DMG**](https://github.com/oiiizhou/QingYou/releases/download/preview-0.4.0/QingYou-0.4.0.dmg)  |  [**在线体验**](https://oiiizhou.github.io/QingYou/)  |  [**安装指南**](#快速开始)  |  [**版本记录**](https://github.com/oiiizhou/QingYou/releases)  |  [**反馈问题**](https://github.com/oiiizhou/QingYou/issues)

<a href="https://oiiizhou.github.io/QingYou/"><img src="docs/assets/workbench.png" width="760" alt="轻右工作台，左侧为常用工具，右侧可拖入文件或按类型浏览工具"></a>

<sub>轻右 0.4.0 工作台 · 除了右键，也可以把一批图片或 PDF 拖进窗口。点击上图体验交互演示。</sub>

</div>

## 右键速查

| 在访达中 | 右键选择 | 能做什么 |
| --- | --- | --- |
| 文件夹空白处 | **新建文件** | 在当前目录创建 Word、Excel、PPT 或 Markdown 文档 |
| 复制文字或图片后 | **粘贴为文件** | 将剪贴板内容直接保存为 TXT 或 PNG |
| 选中多张照片 | **图片处理** | 批量缩放至指定像素、限制每张图片的体积，或合成 PDF |
| 选中一份 PDF | **PDF 处理 → 拆分 PDF** | 输入 `2-4`，把第 2 至 4 页另存为一份文件 |
| 选中多份 PDF | **PDF 处理 → 合并 PDF** | 拖动文件调整顺序，预览后合并 |

## 快速开始

1. [下载 0.4.0 开发版](https://github.com/oiiizhou/QingYou/releases/tag/preview-0.4.0)，打开 DMG，将轻右拖入「应用程序」。
2. 打开轻右，点击「启用访达扩展」，按系统提示开启扩展。
3. 回到访达，在文件夹空白处右键新建文档，按 <kbd>Return</kbd> 改名。

> 需要 macOS 13 或更新版本，PDF 压缩需要 macOS 13.4+。开发版尚未经过 Apple 公证。安装或授权遇到问题时，请查看[安装说明](docs/安装说明.txt)。

<details>
<summary><strong>从源码构建与测试</strong></summary>

安装 Xcode 后，在仓库根目录运行以下命令。

```bash
bash scripts/build.sh
open build/QingYou.app
```

运行 `bash scripts/test.sh` 检查文件操作、应用集成、工作台和访达菜单。

</details>
