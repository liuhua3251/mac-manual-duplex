<div align="center">

# 🖨️ mac-manual-duplex

**Mac 单面打印机（爱普生 L3250 / HP DeskJet / 佳能 G 系列等）手动双面防重张拆页小工具**

[![CI](https://github.com/liuhua3251/mac-manual-duplex/actions/workflows/ci.yml/badge.svg)](https://github.com/liuhua3251/mac-manual-duplex/actions/workflows/ci.yml)
![License: MIT](https://img.shields.io/badge/license-MIT-blue)
![Platform: macOS 12+](https://img.shields.io/badge/platform-macOS%2012%2B-lightgrey?logo=apple)
![Swift 5.9+](https://img.shields.io/badge/Swift-5.9%2B-orange?logo=swift)

[快速上手](#快速上手) · [命令行](#方式二命令行-cli-模式) · [打印技巧](#打印技巧防重张) · [常见问题](#常见问题)

</div>

---

## 为什么做这个工具？

专为没有硬件双面器的单面后进纸打印机打造，解决手动双面打印时的四大痛点：

| 😫 痛点 | ✅ 解决方案 |
| --- | --- |
| 打完页码全反（`2-1, 4-3, 6-5`）还要一张张重排 | 默认 **先打偶数面 → 再打奇数面**，出纸直接就是 `1/2 → 3/4 → 5/6` 完美正序 |
| 喷墨机一次塞太多纸容易“连吐两张（重张）”全错位 | 自动按 **每批 8 张（可自定义）** 拆成小批，彻底杜绝重张灾难 |
| 厚文档打印太慢、太费纸 | 内置 **1 合 1 / 2 合 1 / 4 合 1** 多合一排版，**纯矢量绘制**，2 合 1 自动校正背面 180° 朝向 |
| 打废了中间几页不知道怎么补打 | 支持 `--range 32-35` **精准局部页码补打**，末尾单数页自动补 1 页空白对齐 |

---

## 工作流程

```mermaid
flowchart LR
    A["拖入 PDF"] --> B["自动拆分成批"]
    B --> C["打印【第1步】偶数面"]
    C --> D["晾干 1 分钟 + 搓松"]
    D --> E["翻面塞回进纸槽"]
    E --> F["打印【第2步】奇数面"]
    F --> G["完美正序出纸"]
```

---

## 核心特性

* **无第三方依赖**：纯 macOS 原生 Swift (`AppKit` + `PDFKit` + `CoreGraphics`)，无需安装 Python、`pypdf`、Homebrew 或任何第三方软件。
* **双击即用 + 命令行 CLI 双模式**：既可以双击 `.command` 拖入 PDF 交互式操作，也可以在终端一条命令搞定；双击启动器会在首次运行时编译并缓存原生二进制（`~/Library/Caches/mac-manual-duplex/`），后续启动几乎瞬间完成。
* **自带 2 张方向测试页（`--test`）**：新打印机 20 秒测出正确放纸方向，不浪费纸和墨。

## 环境要求

* macOS 12+
* Xcode Command Line Tools（如未安装，双击启动器会自动检测并提示执行 `xcode-select --install`）

---

## 快速上手

### 方式一：小白双击模式（推荐）
1. 下载本仓库，给脚本加一次执行权限（如系统提示未验证开发者，右键 → 打开即可）：
   ```bash
   chmod +x 手动双面拆页工具.command manual-duplex.swift
   ```
2. 双击 **`手动双面拆页工具.command`**（首次运行会自动编译并缓存二进制，约需十几秒，之后秒开）；
3. 把要打印的 PDF 直接拖进终端窗口，依次回车选择：
   * 每面排几页：`1`（原版）/ `2`（2 合 1）/ `4`（4 合 1）
   * 每批最多几张纸：默认 `8` 张
   * 页码范围：直接回车拆全本，或输入如 `32-35` 精准补打
4. 工具会在原 PDF 旁边自动生成输出文件夹（指定 `--range` 时自动附加 `_第S-E页`，避免与全本输出混放），完成后自动在 Finder 中打开。

### 方式二：命令行 CLI 模式
```bash
# 默认：1合一，每批 8 张，先偶后奇
swift manual-duplex.swift input.pdf

# 2合一（纯矢量 + 自动双面朝向校正），每批 8 张
swift manual-duplex.swift input.pdf --nup 2 --sheets 8

# 4合一极速省纸，每批 10 张
swift manual-duplex.swift input.pdf --nup 4 --sheets 10

# 精准补打第 32–35 页（支持 -、–、—、~、～、－ 等多种连接符）
swift manual-duplex.swift input.pdf --range 32-35

# 出纸面朝下的打印机：改为先打奇数面
swift manual-duplex.swift input.pdf --odd-first

# 自定义输出目录，并在完成后自动打开 Finder
swift manual-duplex.swift input.pdf --out ./out --reveal

# 生成 2 张双面方向测试页
swift manual-duplex.swift --test
```

### 常用参数

| 参数 | 说明 |
| --- | --- |
| `--nup <1\|2\|4>` | 每面排几页，默认 `1` |
| `--sheets <N>` | 每批最多几张物理纸（正整数），默认 `8` |
| `--range <A-B>` | 精准页码范围（1-based 含首尾，也支持单页如 `12` 及 `–`/`—`/`~`/`～`/`－`）；未指定 `--out` 时输出目录自动带上 `_第A-B页` |
| `--odd-first` | 将奇数面标为第 1 步先打（适合出纸面朝下的打印机） |
| `--out <dir>` | 自定义输出目录 |
| `--reveal` | 完成后自动在 Finder 中打开输出目录 |
| `--test [dir]` | 生成 2 张双面方向校准测试页 |
| `-h`, `--help` | 查看帮助信息 |

---

## 输出示例

生成目录结构：

```text
报告_手动双面_2合一/
├── 第01批_原1-32页_【第1步先打】偶数面（8张）.pdf
├── 第01批_原1-32页_【第2步再打】奇数面（8张）.pdf
├── 第02批_原33-37页_【第1步先打】偶数面（2张）.pdf
└── 第02批_原33-37页_【第2步再打】奇数面（2张）.pdf
```

终端输出示例：

```text
╭─ mac-manual-duplex ─────────────────────────╮
  📄 源文件  报告.pdf （共 37 页）
  ✂️  范围    第 1–37 页 （共 37 页）
  🧩 排版    2合一 · 每批上限 8 张 · 先打偶数面
  📁 输出    /Users/you/Desktop/报告_手动双面_2合一
╰─────────────────────────────────────────────╯

  ✅ 第01批  原1-32页  →  8 张双面
  ✅ 第02批  原33-37页  →  2 张双面

🎉 全部拆分完成！ （共 2 批 · 10 张双面纸）
   打印步骤：
     1. 先打【第1步】偶数面
     2. 晾 1 分钟让墨水干透，搓松纸张
     3. 翻面塞回（空白面朝自己、页眉朝下）
     4. 再打【第2步】奇数面
```

---

## 工作原理

工具直接调用 macOS 原生 `PDFKit` 与 `CoreGraphics` 进行**纯矢量绘制**（零栅格化、不压糊文字、不改变色彩），按每个页面的 `CropBox` 及 `/Rotate` 旋转角度自适应居中缩放。在 **2 合 1** 模式下，背面会自动相对正面旋转 180°，保证长边翻页时正反面阅读朝向完全一致；末尾若为单面，自动补一张与末页同尺寸的空白页对齐。

---

## 打印技巧（防重张）

适用爱普生 L3250 等后进纸单面机：

1. **先打 `【第1步先打】偶数面`**（打印弹窗保持默认**纵向 A4**，无需任何翻转设置）。
2. **晾干 + 搓松（关键！）**：第一面打完**晾 1 分钟**让墨水干透，像数钞票一样把纸四边搓松、抖两下进空气，轻轻磕齐（不要用力拍压），左侧限位挡板留 1mm 缝隙。
3. **翻面塞回后进纸槽**：空白面朝向自己、有字面靠后挡板，页眉朝下插入。
4. **再打 `【第2步再打】奇数面`**：打完出纸直接就是 `1/2, 3/4, 5/6` 完美正序，一张不用调！

---

## 常见问题

<details>
<summary>双击提示“无法验证开发者”或被 Gatekeeper 拦截怎么办？</summary>

右键点击 `手动双面拆页工具.command` → 选择「打开」，或在终端执行：

```bash
xattr -d com.apple.quarantine 手动双面拆页工具.command
```

</details>

<details>
<summary>提示“PDF 已加密”怎么办？</summary>

请先用 macOS「预览」打开该 PDF，输入密码后通过「文件 → 导出…」另存为未加密 PDF，再进行拆页。

</details>

<details>
<summary>带旋转（<code>/Rotate</code>）或裁切框（<code>CropBox</code>）的 PDF 会错位吗？</summary>

不会。工具已按页面 `CropBox` 及旋转角度进行矢量居中缩放排版，不会出现偏位、裁剪或把出血线打出来的情况。

</details>

---

## 运行测试

```bash
bash tests/smoke.sh
```

---

## License

MIT
