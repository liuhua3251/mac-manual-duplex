#!/usr/bin/env swift
import Foundation
import AppKit
import PDFKit
import CoreGraphics

// MARK: - Terminal Styling

let useColor = isatty(STDOUT_FILENO) != 0 && ProcessInfo.processInfo.environment["NO_COLOR"] == nil

func style(_ s: String, _ code: String) -> String {
    useColor ? "\u{1B}[\(code)m\(s)\u{1B}[0m" : s
}

func bold(_ s: String) -> String   { style(s, "1") }
func dim(_ s: String) -> String    { style(s, "2") }
func red(_ s: String) -> String    { style(s, "31") }
func green(_ s: String) -> String  { style(s, "32") }
func yellow(_ s: String) -> String { style(s, "33") }
func cyan(_ s: String) -> String   { style(s, "36") }

// MARK: - CLI Options

struct Options {
    var inputPath: String = ""
    var nUp: Int = 1               // 1, 2, or 4
    var sheetsPerBatch: Int = 8    // max physical sheets per batch (anti multi-feed)
    var pageRange: String = ""     // e.g. "32-35" (1-based inclusive, exact)
    var oddFirst: Bool = false     // default: even-first so rear-feed inkjets exit in 1/2, 3/4, 5/6 order
    var makeTest: Bool = false     // generate 2-sheet orientation calibration test PDFs
    var reveal: Bool = false       // open output directory in Finder when finished
    var outputDir: String = ""
}

func printUsage() {
    print("""
    \(bold("mac-manual-duplex")) — macOS 手动双面防重张拆页工具 \(dim("（无第三方依赖 · 纯矢量）"))

    \(bold("用法"))
      swift manual-duplex.swift <input.pdf> [选项]
      swift manual-duplex.swift --test [output_dir]

    \(bold("选项"))
      \(cyan("--nup <1|2|4>"))       每面排版页数：1（默认）/ 2（横向双页，自动翻转对齐）/ 4（2×2 网格）
      \(cyan("--sheets <N>"))        每批最多物理纸张数（默认：8，防喷墨机粘纸重张）
      \(cyan("--range <A-B>"))       精准页码范围（1-based 含首尾，支持单页与多种连接符）
      \(cyan("--odd-first"))         将奇数面标为第 1 步先打（适合出纸面朝下的打印机）
      \(cyan("--out <dir>"))         自定义输出目录
      \(cyan("--reveal"))            完成后自动在 Finder 中打开输出目录
      \(cyan("--test"))              生成 2 张双面方向校准测试页
      \(cyan("-h, --help"))          显示此帮助信息

    \(bold("示例"))
      \(dim("# 2合一省纸，每批 8 张，默认先偶后奇"))
      swift manual-duplex.swift report.pdf --nup 2 --sheets 8

      \(dim("# 补打第 32–35 页，完成后打开输出文件夹"))
      swift manual-duplex.swift report.pdf --range 32-35 --reveal

      \(dim("# 生成 2 张新打印机方向测试页"))
      swift manual-duplex.swift --test
    """)
}

func parseArgs() -> Options {
    var opts = Options()
    var positionals: [String] = []
    let args = Array(CommandLine.arguments.dropFirst())
    if args.isEmpty {
        printUsage()
        exit(0)
    }
    var i = 0
    while i < args.count {
        let a = args[i]
        switch a {
        case "-h", "--help":
            printUsage()
            exit(0)
        case "--test":
            opts.makeTest = true
        case "--odd-first":
            opts.oddFirst = true
        case "--reveal":
            opts.reveal = true
        case "--nup":
            i += 1
            if i < args.count, let v = Int(args[i]), [1, 2, 4].contains(v) {
                opts.nUp = v
            } else {
                fputs("❌ --nup 仅支持 1、2 或 4\n", stderr)
                exit(1)
            }
        case "--sheets":
            i += 1
            if i < args.count, let v = Int(args[i]), v >= 1 {
                opts.sheetsPerBatch = v
            } else {
                fputs("❌ --sheets 必须是正整数\n", stderr)
                exit(1)
            }
        case "--range":
            i += 1
            guard i < args.count else {
                fputs("❌ --range 缺少参数值\n", stderr)
                exit(1)
            }
            opts.pageRange = args[i]
        case "--out":
            i += 1
            guard i < args.count else {
                fputs("❌ --out 缺少参数值\n", stderr)
                exit(1)
            }
            opts.outputDir = args[i]
        default:
            if a.hasPrefix("-") {
                fputs("❌ 未知参数：\(a)\n", stderr)
                printUsage()
                exit(1)
            }
            positionals.append(a)
        }
        i += 1
    }
    if positionals.count > 1 {
        fputs("❌ 多余的位置参数：\(positionals[1])\n", stderr)
        printUsage()
        exit(1)
    }
    if let first = positionals.first {
        opts.inputPath = first
    }
    return opts
}

// MARK: - PDF Helpers (100% Vector, Zero Rasterization)

let a4Width: CGFloat = 595.28
let a4Height: CGFloat = 841.89

func effectivePageSize(_ page: PDFPage) -> CGSize {
    let box = page.bounds(for: .cropBox)
    let rot = ((page.rotation % 360) + 360) % 360
    if rot == 90 || rot == 270 {
        return CGSize(width: box.height, height: box.width)
    }
    return box.size
}

func makeBlankPage(size: CGSize) -> PDFPage {
    let w = size.width > 0 ? size.width : a4Width
    let h = size.height > 0 ? size.height : a4Height
    let data = NSMutableData()
    var rect = CGRect(x: 0, y: 0, width: w, height: h)
    let consumer = CGDataConsumer(data: data as CFMutableData)!
    let ctx = CGContext(consumer: consumer, mediaBox: &rect, nil)!
    ctx.beginPDFPage(nil)
    ctx.endPDFPage()
    ctx.closePDF()
    return PDFDocument(data: data as Data)!.page(at: 0)!
}

func drawVectorPage(_ page: PDFPage, into ctx: CGContext, targetRect: CGRect, drawBorder: Bool) {
    let size = effectivePageSize(page)
    let w = size.width
    let h = size.height
    guard w > 0, h > 0 else { return }

    ctx.saveGState()
    ctx.clip(to: targetRect)

    let scale = min(targetRect.width / w, targetRect.height / h)
    let dx = targetRect.minX + (targetRect.width - w * scale) / 2.0
    let dy = targetRect.minY + (targetRect.height - h * scale) / 2.0

    ctx.translateBy(x: dx, y: dy)
    ctx.scaleBy(x: scale, y: scale)
    // PDFPage.draw(with:to:) already accounts for box origin and /Rotate.
    page.draw(with: .cropBox, to: ctx)
    ctx.restoreGState()

    if drawBorder {
        ctx.saveGState()
        ctx.setStrokeColor(gray: 0.78, alpha: 1.0)
        ctx.setLineWidth(0.5)
        ctx.stroke(targetRect)
        ctx.restoreGState()
    }
}

/// Build an N-up vector PDF page (nUp = 2 or 4) on Portrait A4.
/// For nUp == 2: draws 2 landscape slots rotated onto Portrait A4.
/// When `flipForBackSide` is true, rotates 180° relative to front so long-edge flipping stays right-side-up!
func renderNUpPass(pages: [PDFPage], sideIndices: [Int], nUp: Int, flipForBackSide: Bool, outURL: URL) {
    var mediaBox = CGRect(x: 0, y: 0, width: a4Width, height: a4Height)
    guard let ctx = CGContext(outURL as CFURL, mediaBox: &mediaBox, nil) else {
        fputs("❌ 无法创建输出文件：\(outURL.path)\n", stderr)
        exit(1)
    }

    let margin: CGFloat = 18.0
    let gap: CGFloat = 10.0

    for sideIdx in sideIndices {
        ctx.beginPDFPage(nil)
        ctx.setFillColor(gray: 1.0, alpha: 1.0)
        ctx.fill(mediaBox)

        let base = sideIdx * nUp
        if nUp == 2 {
            ctx.saveGState()
            if flipForBackSide {
                // Top of landscape text on RIGHT edge -> matches flipped front side!
                ctx.translateBy(x: 0, y: a4Height)
                ctx.rotate(by: -.pi / 2.0)
            } else {
                // Top of landscape text on LEFT edge
                ctx.translateBy(x: a4Width, y: 0)
                ctx.rotate(by: .pi / 2.0)
            }
            let landW = a4Height
            let landH = a4Width
            let cellW = (landW - margin * 2 - gap) / 2.0
            let cellH = landH - margin * 2

            for slot in 0..<2 {
                let pIdx = base + slot
                if pIdx < pages.count {
                    let rect = CGRect(x: margin + CGFloat(slot) * (cellW + gap), y: margin, width: cellW, height: cellH)
                    drawVectorPage(pages[pIdx], into: ctx, targetRect: rect, drawBorder: true)
                }
            }
            ctx.restoreGState()
        } else if nUp == 4 {
            let cellW = (a4Width - margin * 2 - gap) / 2.0
            let cellH = (a4Height - margin * 2 - gap) / 2.0
            let coords = [(0, 1), (1, 1), (0, 0), (1, 0)]
            for slot in 0..<4 {
                let pIdx = base + slot
                if pIdx < pages.count {
                    let (cx, cy) = coords[slot]
                    let rect = CGRect(
                        x: margin + CGFloat(cx) * (cellW + gap),
                        y: margin + CGFloat(cy) * (cellH + gap),
                        width: cellW,
                        height: cellH
                    )
                    drawVectorPage(pages[pIdx], into: ctx, targetRect: rect, drawBorder: true)
                }
            }
        }
        ctx.endPDFPage()
    }
    ctx.closePDF()
}

// MARK: - Orientation Calibration Test Generator

func ensureDirectory(_ url: URL) {
    do {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    } catch {
        fputs("❌ 无法创建输出目录：\(url.path)（\(error.localizedDescription)）\n", stderr)
        exit(1)
    }
}

func generateTestSheets(outDir: URL) {
    ensureDirectory(outDir)

    func drawTestPDF(pages: [(String, String)], filename: String) {
        let url = outDir.appendingPathComponent(filename)
        var mediaBox = CGRect(x: 0, y: 0, width: a4Width, height: a4Height)
        guard let ctx = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else {
            fputs("❌ 无法创建输出文件：\(url.path)\n", stderr)
            exit(1)
        }

        for (bigNum, note) in pages {
            ctx.beginPDFPage(nil)
            ctx.setFillColor(gray: 1.0, alpha: 1.0)
            ctx.fill(mediaBox)

            // Outer border
            ctx.setStrokeColor(gray: 0.1, alpha: 1.0)
            ctx.setLineWidth(3.0)
            ctx.stroke(CGRect(x: 36, y: 36, width: a4Width - 72, height: a4Height - 72))

            // Draw text using CoreText via NSAttributedString
            let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = nsCtx

            let topAttr: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: 22),
                .foregroundColor: NSColor.black
            ]
            let topStr = NSAttributedString(string: "▲▲▲  页眉顶部（TOP）  ▲▲▲", attributes: topAttr)
            topStr.draw(at: NSPoint(x: (a4Width - topStr.size().width) / 2, y: a4Height - 100))

            let numAttr: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: 130),
                .foregroundColor: NSColor.black
            ]
            let numStr = NSAttributedString(string: bigNum, attributes: numAttr)
            numStr.draw(at: NSPoint(x: (a4Width - numStr.size().width) / 2, y: a4Height / 2 - 40))

            let noteAttr: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 18),
                .foregroundColor: NSColor.darkGray
            ]
            let noteStr = NSAttributedString(string: note, attributes: noteAttr)
            noteStr.draw(at: NSPoint(x: (a4Width - noteStr.size().width) / 2, y: 120))

            NSGraphicsContext.restoreGraphicsState()
            ctx.endPDFPage()
        }
        ctx.closePDF()
    }

    drawTestPDF(pages: [("2", "第 2 页（先打）· 完成后应在 第 1 页 背面"), ("4", "第 4 页（先打）· 完成后应在 第 3 页 背面")],
                filename: "00_方向测试_【第1步先打】偶数页（2张）.pdf")
    drawTestPDF(pages: [("1", "第 1 页（后打）· 完成后应朝上且与第 2 页箭头同向"), ("3", "第 3 页（后打）· 完成后应朝上且与第 4 页箭头同向")],
                filename: "00_方向测试_【第2步再打】奇数页（2张）.pdf")
    print("\(green("✅ 已生成 2 张双面方向测试页"))：\(dim(outDir.path))")
}

// MARK: - Main Execution

let opts = parseArgs()

if opts.makeTest {
    let custom = !opts.outputDir.isEmpty ? opts.outputDir : opts.inputPath
    let dir = custom.isEmpty
        ? URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("双面方向测试页")
        : URL(fileURLWithPath: custom)
    generateTestSheets(outDir: dir)
    if opts.reveal {
        NSWorkspace.shared.open(dir)
    }
    exit(0)
}

guard !opts.inputPath.isEmpty else {
    fputs("❌ 请提供输入 PDF 路径（或使用 --help 查看用法）\n", stderr)
    exit(1)
}

let inputURL = URL(fileURLWithPath: opts.inputPath)
guard let srcDoc = PDFDocument(url: inputURL) else {
    fputs("❌ 无法打开 PDF：\(opts.inputPath)\n", stderr)
    exit(1)
}

if srcDoc.isLocked {
    fputs("❌ PDF 已加密，请先在「预览」中导出为未加密 PDF\n", stderr)
    exit(1)
}

let totalSrcPages = srcDoc.pageCount
guard totalSrcPages > 0 else {
    fputs("❌ PDF 没有任何页面（0 页）：\(opts.inputPath)\n", stderr)
    exit(1)
}

var startPage = 1
var endPage = totalSrcPages

if !opts.pageRange.isEmpty {
    var normalized = opts.pageRange
    for dash in ["–", "—", "~", "～", "－"] {
        normalized = normalized.replacingOccurrences(of: dash, with: "-")
    }
    normalized = normalized.filter { !$0.isWhitespace }

    let parts = normalized.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
    if parts.count == 2, let s = parts[0], let e = parts[1], s >= 1, e >= s {
        if s > totalSrcPages {
            fputs("❌ 起始页 \(s) 超出总页数 \(totalSrcPages)\n", stderr)
            exit(1)
        }
        startPage = s
        if e > totalSrcPages {
            fputs("⚠️ 结束页 \(e) 超出总页数 \(totalSrcPages)，已自动截断至第 \(totalSrcPages) 页\n", stderr)
            endPage = totalSrcPages
        } else {
            endPage = e
        }
    } else if parts.count == 1, let single = parts[0], single >= 1 {
        if single > totalSrcPages {
            fputs("❌ 起始页 \(single) 超出总页数 \(totalSrcPages)\n", stderr)
            exit(1)
        }
        startPage = single
        endPage = single
    } else {
        fputs("❌ 页码范围格式无效：\(opts.pageRange)（正确示例：32-35）\n", stderr)
        exit(1)
    }
}

var selectedPages: [PDFPage] = []
for p in startPage...endPage {
    if let page = srcDoc.page(at: p - 1) {
        selectedPages.append(page)
    }
}
guard !selectedPages.isEmpty else {
    fputs("❌ 无法读取所选页码范围：第 \(startPage)-\(endPage) 页\n", stderr)
    exit(1)
}

let blankPageSize = selectedPages.last.map { effectivePageSize($0) } ?? CGSize(width: a4Width, height: a4Height)

let baseName = inputURL.deletingPathExtension().lastPathComponent
let nUpTag = opts.nUp == 1 ? "原版1合一" : "\(opts.nUp)合一"
let defaultDirName = opts.pageRange.isEmpty
    ? "\(baseName)_手动双面_\(nUpTag)"
    : "\(baseName)_手动双面_\(nUpTag)_第\(startPage)-\(endPage)页"
let outDir: URL = opts.outputDir.isEmpty
    ? inputURL.deletingLastPathComponent().appendingPathComponent(defaultDirName)
    : URL(fileURLWithPath: opts.outputDir)
ensureDirectory(outDir)

// Calculate logical sides after N-up
let totalSidesRaw = Int(ceil(Double(selectedPages.count) / Double(opts.nUp)))
let sidesPerBatch = opts.sheetsPerBatch * 2

let orderDesc = opts.oddFirst ? "先打奇数面" : "先打偶数面"
print(cyan("╭─ mac-manual-duplex ─────────────────────────╮"))
print("  📄 \(cyan("源文件"))  \(bold(inputURL.lastPathComponent)) \(dim("（共 \(totalSrcPages) 页）"))")
print("  ✂️  \(cyan("范围"))    第 \(startPage)–\(endPage) 页 \(dim("（共 \(selectedPages.count) 页）"))")
print("  🧩 \(cyan("排版"))    \(nUpTag) · 每批上限 \(opts.sheetsPerBatch) 张 · \(orderDesc)")
print("  📁 \(cyan("输出"))    \(dim(outDir.path))")
print(cyan("╰─────────────────────────────────────────────╯"))
print("")

var sideCursor = 0
var batchIdx = 1
var totalSheets = 0

while sideCursor < totalSidesRaw {
    let batchSideCountRaw = min(sidesPerBatch, totalSidesRaw - sideCursor)
    let batchSideCountEven = (batchSideCountRaw % 2 == 0) ? batchSideCountRaw : batchSideCountRaw + 1
    let batchSheets = batchSideCountEven / 2

    let srcPStart = startPage + sideCursor * opts.nUp
    let srcPEnd = min(endPage, startPage + (sideCursor + batchSideCountRaw) * opts.nUp - 1)
    let tag = String(format: "第%02d批_原%d-%d页", batchIdx, srcPStart, srcPEnd)

    let oddSideIndices  = stride(from: sideCursor, to: sideCursor + batchSideCountEven, by: 2).map { $0 }
    let evenSideIndices = stride(from: sideCursor + 1, to: sideCursor + batchSideCountEven, by: 2).map { $0 }

    let step1Label = opts.oddFirst ? "【第1步先打】奇数面" : "【第1步先打】偶数面"
    let step2Label = opts.oddFirst ? "【第2步再打】偶数面" : "【第2步再打】奇数面"

    let step1URL = outDir.appendingPathComponent("\(tag)_\(step1Label)（\(batchSheets)张）.pdf")
    let step2URL = outDir.appendingPathComponent("\(tag)_\(step2Label)（\(batchSheets)张）.pdf")

    if opts.nUp == 1 {
        func writeDirect(_ indices: [Int], to url: URL) {
            let doc = PDFDocument()
            for (k, idx) in indices.enumerated() {
                let page: PDFPage
                if idx < selectedPages.count, let copied = selectedPages[idx].copy() as? PDFPage {
                    page = copied
                } else {
                    page = makeBlankPage(size: blankPageSize)
                }
                doc.insert(page, at: k)
            }
            if !doc.write(to: url) {
                fputs("❌ 无法写入输出文件：\(url.path)\n", stderr)
                exit(1)
            }
        }
        if opts.oddFirst {
            writeDirect(oddSideIndices, to: step1URL)
            writeDirect(evenSideIndices, to: step2URL)
        } else {
            writeDirect(evenSideIndices, to: step1URL)
            writeDirect(oddSideIndices, to: step2URL)
        }
    } else {
        if opts.oddFirst {
            renderNUpPass(pages: selectedPages, sideIndices: oddSideIndices, nUp: opts.nUp, flipForBackSide: false, outURL: step1URL)
            renderNUpPass(pages: selectedPages, sideIndices: evenSideIndices, nUp: opts.nUp, flipForBackSide: true, outURL: step2URL)
        } else {
            renderNUpPass(pages: selectedPages, sideIndices: evenSideIndices, nUp: opts.nUp, flipForBackSide: true, outURL: step1URL)
            renderNUpPass(pages: selectedPages, sideIndices: oddSideIndices, nUp: opts.nUp, flipForBackSide: false, outURL: step2URL)
        }
    }

    let batchLabel = String(format: "第%02d批", batchIdx)
    print("  ✅ \(bold(batchLabel))  原\(srcPStart)-\(srcPEnd)页  \(dim("→"))  \(batchSheets) 张双面")
    totalSheets += batchSheets
    sideCursor += batchSideCountRaw
    batchIdx += 1
}

let batchCount = batchIdx - 1
let firstSide = opts.oddFirst ? "奇数面" : "偶数面"
let secondSide = opts.oddFirst ? "偶数面" : "奇数面"
print("")
print("\(green(bold("🎉 全部拆分完成！"))) \(dim("（共 \(batchCount) 批 · \(totalSheets) 张双面纸）"))")
print(dim("   打印步骤："))
print(dim("     1. 先打【第1步】\(firstSide)"))
print(dim("     2. 晾 1 分钟让墨水干透，搓松纸张"))
print(dim("     3. 翻面塞回（空白面朝自己、页眉朝下）"))
print(dim("     4. 再打【第2步】\(secondSide)"))
if opts.reveal {
    NSWorkspace.shared.open(outDir)
}
