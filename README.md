<div align="center">

<img src="docs/assets/app-icon.png" width="88" alt="轻右图标">

# 轻右 QingYou

**在访达里右键，新建文档、调整图片、整理 PDF。**

免费使用，坚持开源。文件在 Mac 本地处理，无需注册。

[**下载 0.4.0 开发版**](https://github.com/oiiizhou/QingYou/releases/tag/preview-0.4.0)　·　[**在线体验右键菜单**](https://oiiizhou.github.io/QingYou/)　·　[反馈问题](https://github.com/oiiizhou/QingYou/issues)

<a href="https://oiiizhou.github.io/QingYou/"><img src="docs/assets/workbench.png" width="760" alt="轻右工作台，支持拖入文件、调整图片、识别文字和整理 PDF"></a>

<sub>轻右 0.4.0 开发版 · Apple Silicon 与 Intel 通用安装包</sub>

</div>

## 右键能做什么？

- **写文档**　在当前文件夹新建 Word、Excel 或 PPT，也能把剪贴板里的文字存成文件。
- **交照片**　批量缩放到指定像素，按目标体积压缩，或将多张图片合成一份 PDF。
- **整理材料**　拖动文件调整合并顺序，输入 `2-4` 单独导出第 2 至 4 页。

## 第一次使用

下载 DMG，将轻右拖入「应用程序」。打开轻右，按提示启用访达扩展，回到文件夹空白处右键，试试「新建文件」。

需要 macOS 13 或更新版本，PDF 压缩需要 macOS 13.4+。开发版尚未经过 Apple 公证。

<details>
<summary>从源码运行开发版</summary>

安装 Xcode 后，在仓库根目录运行以下命令。

```bash
bash scripts/build.sh
open build/QingYou.app
```

运行测试用 `bash scripts/test.sh`。更多信息见[开发版安装说明](docs/安装说明.txt)。

</details>

[MIT 开源许可](LICENSE) · [GitHub Releases](https://github.com/oiiizhou/QingYou/releases)
