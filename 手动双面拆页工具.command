#!/bin/zsh
# Mac 单面打印机 · 手动双面防重张拆页小工具（单文件独立版，放桌面/任意位置双击即用）
# 由 build_standalone.py 自动生成，请勿直接修改；改 manual-duplex.swift 后重新构建即可。

clear
echo "================================================================"
echo "  Mac 手动双面防重张拆页工具 (1合一 / 2合一 / 4合一 · 纯矢量 · 自动识别横竖页)"
echo "================================================================"
echo ""
echo "请选择模式："
echo "  [1] 拆分 PDF 用于手动双面打印（默认）"
echo "  [2] 生成 2 张「双面方向测试页」（新打印机校准方向用）"
echo ""
printf "请输入 1 或 2（直接回车选 1）："
read -r MODE
MODE=${MODE:-1}

run_swift() {
  swift - "$@" << 'SWIFT_EOF'
import Foundation
import PDFKit
import CoreGraphics
import AppKit

// MARK: - CLI Options

struct Options {
    var inputPath: String = ""
    var nUp: Int = 1               // 1, 2, or 4
    var sheetsPerBatch: Int = 8    // max physical sheets per batch (anti multi-feed)
    var pageRange: String = ""     // e.g. "32-35" (1-based inclusive, exact)
    var oddFirst: Bool = false     // default: even-first so rear-feed inkjets exit in 1/2, 3/4, 5/6 order
    var orient: String = "auto"    // auto | portrait | landscape  (orientation of the SOURCE pages)
    var makeTest: Bool = false     // generate 2-sheet orientation calibration test PDFs
    var outputDir: String = ""
}

func printUsage() {
    print("""
    mac-manual-duplex — Zero-dependency macOS manual duplex PDF splitter (vector-sharp, anti-multifeed)

    Usage:
      swift manual-duplex.swift <input.pdf> [options]
      swift manual-duplex.swift --test [output_dir]

    Options:
      --nup <1|2|4>       Pages per side: 1 (default), 2, or 4 (2x2 grid)
      --sheets <N>        Max physical sheets per batch (default: 8, prevents inkjet multi-feed jams)
      --range <A-B>       Exact 1-based page range to split (e.g. 32-35 for reprinting ruined pages)
      --orient <mode>     auto (default) | portrait | landscape
                          auto = detect whether the source pages are portrait or landscape
                          and pick the best sheet layout (e.g. landscape slides -> 4-up on a
                          landscape canvas, 2-up stacked top/bottom). Back side is auto-rotated
                          so that long-edge flipping keeps every page upright.
      --odd-first         Label Odd pages as Step 1 instead of Even pages (for face-down printers)
      --out <dir>         Custom output directory
      --test              Generate 2-sheet orientation calibration test PDFs
      -h, --help          Show this help message
    """)
}

func parseArgs() -> Options {
    var opts = Options()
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
        case "--orient":
            i += 1
            if i < args.count, ["auto", "portrait", "landscape"].contains(args[i].lowercased()) {
                opts.orient = args[i].lowercased()
            } else {
                fputs("❌ --orient 仅支持 auto、portrait 或 landscape\n", stderr)
                exit(1)
            }
        case "--range":
            i += 1
            if i < args.count { opts.pageRange = args[i] }
        case "--out":
            i += 1
            if i < args.count { opts.outputDir = args[i] }
        default:
            if !a.hasPrefix("-") && opts.inputPath.isEmpty {
                opts.inputPath = a
            }
        }
        i += 1
    }
    return opts
}

// MARK: - PDF Helpers (100% Vector, Zero Rasterization)

let a4Width: CGFloat = 595.28
let a4Height: CGFloat = 841.89

func makeBlankA4Page() -> PDFPage {
    let data = NSMutableData()
    var rect = CGRect(x: 0, y: 0, width: a4Width, height: a4Height)
    let consumer = CGDataConsumer(data: data as CFMutableData)!
    let ctx = CGContext(consumer: consumer, mediaBox: &rect, nil)!
    ctx.beginPDFPage(nil)
    ctx.endPDFPage()
    ctx.closePDF()
    return PDFDocument(data: data as Data)!.page(at: 0)!
}

/// Displayed size of a page (honours the /Rotate flag).
func effectiveSize(_ page: PDFPage) -> CGSize {
    let b = page.bounds(for: .mediaBox)
    let r = ((page.rotation % 360) + 360) % 360
    return (r == 90 || r == 270) ? CGSize(width: b.height, height: b.width) : b.size
}

func isLandscapePage(_ page: PDFPage) -> Bool {
    let s = effectiveSize(page)
    return s.width > s.height * 1.02
}

/// Draw a PDF page as pure vector into `targetRect`, scaled to fit (aspect preserved) and centred.
func drawVectorPage(_ page: PDFPage, into ctx: CGContext, targetRect: CGRect, drawBorder: Bool) {
    let box = page.bounds(for: .mediaBox)
    let size = effectiveSize(page)
    guard size.width > 0, size.height > 0 else { return }

    ctx.saveGState()
    ctx.clip(to: targetRect)

    let scale = min(targetRect.width / size.width, targetRect.height / size.height)
    let dx = targetRect.minX + (targetRect.width - size.width * scale) / 2.0
    let dy = targetRect.minY + (targetRect.height - size.height * scale) / 2.0

    ctx.translateBy(x: dx, y: dy)
    ctx.scaleBy(x: scale, y: scale)
    if page.rotation % 360 == 0 {
        ctx.translateBy(x: -box.minX, y: -box.minY)
    }
    page.draw(with: .mediaBox, to: ctx)
    ctx.restoreGState()

    if drawBorder {
        ctx.saveGState()
        ctx.setStrokeColor(gray: 0.78, alpha: 1.0)
        ctx.setLineWidth(0.5)
        ctx.stroke(targetRect)
        ctx.restoreGState()
    }
}

// MARK: - Layout (auto orientation)

/// Describes how one physical side is laid out.
struct SheetLayout {
    var canvasLandscape: Bool   // true: draw on a landscape canvas rotated onto the portrait A4 sheet
    var cols: Int
    var rows: Int
    var nUp: Int { return cols * rows }
}

/// Pick the layout that keeps every page as large as possible.
/// - sourceLandscape: pages are wider than tall.
func chooseLayout(nUp: Int, sourceLandscape: Bool) -> SheetLayout {
    switch nUp {
    case 1:
        // landscape page -> landscape canvas so it fills the sheet
        return SheetLayout(canvasLandscape: sourceLandscape, cols: 1, rows: 1)
    case 2:
        // portrait pages  -> landscape canvas, side by side
        // landscape pages -> portrait canvas, stacked top/bottom
        return sourceLandscape
            ? SheetLayout(canvasLandscape: false, cols: 1, rows: 2)
            : SheetLayout(canvasLandscape: true,  cols: 2, rows: 1)
    default:
        // 4-up: 2x2 grid whose canvas matches the page orientation
        return SheetLayout(canvasLandscape: sourceLandscape, cols: 2, rows: 2)
    }
}

/// Render one pass (either all front sides or all back sides) as vector PDF on portrait A4.
/// For landscape canvases the back side is rotated 180° relative to the front, so that
/// flipping the stack along the long edge keeps every page upright.
func renderPass(pages: [PDFPage], sideIndices: [Int], layout: SheetLayout, isBackSide: Bool, outURL: URL) {
    var mediaBox = CGRect(x: 0, y: 0, width: a4Width, height: a4Height)
    guard let ctx = CGContext(outURL as CFURL, mediaBox: &mediaBox, nil) else {
        fputs("❌ 无法创建输出文件：\(outURL.path)\n", stderr)
        exit(1)
    }

    let single = layout.nUp == 1
    let margin: CGFloat = single ? 0 : 18.0
    let gap: CGFloat = single ? 0 : 10.0

    for sideIdx in sideIndices {
        ctx.beginPDFPage(nil)
        ctx.setFillColor(gray: 1.0, alpha: 1.0)
        ctx.fill(mediaBox)

        ctx.saveGState()
        var canvasW = a4Width
        var canvasH = a4Height
        if layout.canvasLandscape {
            canvasW = a4Height
            canvasH = a4Width
            if isBackSide {
                // top of the landscape canvas ends up on the RIGHT edge (matches flipped front)
                ctx.translateBy(x: 0, y: a4Height)
                ctx.rotate(by: -.pi / 2.0)
            } else {
                // top of the landscape canvas sits on the LEFT edge
                ctx.translateBy(x: a4Width, y: 0)
                ctx.rotate(by: .pi / 2.0)
            }
        }

        let cellW = (canvasW - margin * 2 - gap * CGFloat(layout.cols - 1)) / CGFloat(layout.cols)
        let cellH = (canvasH - margin * 2 - gap * CGFloat(layout.rows - 1)) / CGFloat(layout.rows)
        let base = sideIdx * layout.nUp

        for slot in 0..<layout.nUp {
            let pIdx = base + slot
            guard pIdx < pages.count else { continue }
            let col = slot % layout.cols
            let rowFromTop = slot / layout.cols
            let rowFromBottom = layout.rows - 1 - rowFromTop
            let rect = CGRect(
                x: margin + CGFloat(col) * (cellW + gap),
                y: margin + CGFloat(rowFromBottom) * (cellH + gap),
                width: cellW,
                height: cellH
            )
            drawVectorPage(pages[pIdx], into: ctx, targetRect: rect, drawBorder: !single)
        }
        ctx.restoreGState()
        ctx.endPDFPage()
    }
    ctx.closePDF()
}

// MARK: - Orientation Calibration Test Generator

func generateTestSheets(outDir: URL) {
    try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

    func drawTestPDF(pages: [(String, String)], filename: String) {
        let url = outDir.appendingPathComponent(filename)
        var mediaBox = CGRect(x: 0, y: 0, width: a4Width, height: a4Height)
        guard let ctx = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else { return }

        for (bigNum, note) in pages {
            ctx.beginPDFPage(nil)
            ctx.setFillColor(gray: 1.0, alpha: 1.0)
            ctx.fill(mediaBox)

            ctx.setStrokeColor(gray: 0.1, alpha: 1.0)
            ctx.setLineWidth(3.0)
            ctx.stroke(CGRect(x: 36, y: 36, width: a4Width - 72, height: a4Height - 72))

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
    print("✅ 已生成 2 张双面方向测试页：\(outDir.path)")
}

// MARK: - Main Execution

let opts = parseArgs()

if opts.makeTest {
    let custom = !opts.outputDir.isEmpty ? opts.outputDir : opts.inputPath
    let dir = custom.isEmpty
        ? URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("双面方向测试页")
        : URL(fileURLWithPath: custom)
    generateTestSheets(outDir: dir)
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

let totalSrcPages = srcDoc.pageCount
var startPage = 1
var endPage = totalSrcPages

if !opts.pageRange.isEmpty {
    let parts = opts.pageRange.split(separator: "-").map { Int($0.trimmingCharacters(in: .whitespaces)) }
    if parts.count == 2, let s = parts[0], let e = parts[1], s >= 1, e >= s {
        startPage = min(s, totalSrcPages)
        endPage = min(e, totalSrcPages)
    } else if parts.count == 1, let single = parts[0], single >= 1 {
        startPage = min(single, totalSrcPages)
        endPage = startPage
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

// Auto-detect source orientation (majority vote of the selected pages)
let landscapeCount = selectedPages.filter { isLandscapePage($0) }.count
let sourceLandscape: Bool
switch opts.orient {
case "portrait":  sourceLandscape = false
case "landscape": sourceLandscape = true
default:          sourceLandscape = landscapeCount * 2 > selectedPages.count
}
let layout = chooseLayout(nUp: opts.nUp, sourceLandscape: sourceLandscape)
let orientLabel = sourceLandscape ? "横向页" : "竖向页"

let baseName = inputURL.deletingPathExtension().lastPathComponent
let nUpTag = opts.nUp == 1 ? "原版1合一" : "\(opts.nUp)合一"
let outDir: URL = opts.outputDir.isEmpty
    ? inputURL.deletingLastPathComponent().appendingPathComponent("\(baseName)_手动双面_\(nUpTag)")
    : URL(fileURLWithPath: opts.outputDir)
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let totalSidesRaw = Int(ceil(Double(selectedPages.count) / Double(layout.nUp)))
let sidesPerBatch = opts.sheetsPerBatch * 2

print("📄 源文件：\(inputURL.lastPathComponent)（共 \(totalSrcPages) 页）")
print("✂️  范围：第 \(startPage)–\(endPage) 页（共 \(selectedPages.count) 页） | 排版：\(nUpTag) | 每批上限：\(opts.sheetsPerBatch) 张双面")
print("🧭 自动识别：\(orientLabel)（横 \(landscapeCount) / 共 \(selectedPages.count)）→ 版面：\(layout.canvasLandscape ? "横向画布" : "竖向画布") \(layout.cols)×\(layout.rows)")
print("📁 输出目录：\(outDir.path)\n")

var sideCursor = 0
var batchIdx = 1

while sideCursor < totalSidesRaw {
    let batchSideCountRaw = min(sidesPerBatch, totalSidesRaw - sideCursor)
    let batchSideCountEven = (batchSideCountRaw % 2 == 0) ? batchSideCountRaw : batchSideCountRaw + 1
    let batchSheets = batchSideCountEven / 2

    let srcPStart = startPage + sideCursor * layout.nUp
    let srcPEnd = min(endPage, startPage + (sideCursor + batchSideCountRaw) * layout.nUp - 1)
    let tag = String(format: "第%02d批_原%d-%d页", batchIdx, srcPStart, srcPEnd)

    let oddSideIndices  = stride(from: sideCursor, to: sideCursor + batchSideCountEven, by: 2).map { $0 }
    let evenSideIndices = stride(from: sideCursor + 1, to: sideCursor + batchSideCountEven, by: 2).map { $0 }

    let step1Label = opts.oddFirst ? "【第1步先打】奇数面" : "【第1步先打】偶数面"
    let step2Label = opts.oddFirst ? "【第2步再打】偶数面" : "【第2步再打】奇数面"

    let step1URL = outDir.appendingPathComponent("\(tag)_\(step1Label)（\(batchSheets)张）.pdf")
    let step2URL = outDir.appendingPathComponent("\(tag)_\(step2Label)（\(batchSheets)张）.pdf")

    if layout.nUp == 1 && !layout.canvasLandscape {
        // Portrait 1-up: keep the original pages untouched (lossless)
        func writeDirect(_ indices: [Int], to url: URL) {
            let doc = PDFDocument()
            for (k, idx) in indices.enumerated() {
                let page = idx < selectedPages.count ? selectedPages[idx] : makeBlankA4Page()
                doc.insert(page, at: k)
            }
            doc.write(to: url)
        }
        if opts.oddFirst {
            writeDirect(oddSideIndices, to: step1URL)
            writeDirect(evenSideIndices, to: step2URL)
        } else {
            writeDirect(evenSideIndices, to: step1URL)
            writeDirect(oddSideIndices, to: step2URL)
        }
    } else {
        // odd sides (1,3,5..) are fronts, even sides (2,4,6..) are backs
        if opts.oddFirst {
            renderPass(pages: selectedPages, sideIndices: oddSideIndices, layout: layout, isBackSide: false, outURL: step1URL)
            renderPass(pages: selectedPages, sideIndices: evenSideIndices, layout: layout, isBackSide: true, outURL: step2URL)
        } else {
            renderPass(pages: selectedPages, sideIndices: evenSideIndices, layout: layout, isBackSide: true, outURL: step1URL)
            renderPass(pages: selectedPages, sideIndices: oddSideIndices, layout: layout, isBackSide: false, outURL: step2URL)
        }
    }

    print("✅ \(tag) -> \(batchSheets) 张双面（\(nUpTag)）")
    sideCursor += batchSideCountRaw
    batchIdx += 1
}

print("\n🎉 全部拆分完成！每批按【第1步先打】→ 晾1分钟搓松纸 → 翻面塞回 → 【第2步再打】，出纸即为完美正序！")
SWIFT_EOF
}

if [[ "$MODE" == "2" ]]; then
  OUT_TEST="$HOME/Desktop/双面方向测试页"
  run_swift --test "$OUT_TEST"
  open "$OUT_TEST"
  echo ""
  printf "按回车键退出..."
  read -r
  exit 0
fi

echo ""
echo "👉 请直接把要打印的 PDF 拖进这个窗口，然后按回车："
read -r RAW_PATH
PDF_PATH=$(eval echo "$RAW_PATH" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')

if [[ ! -f "$PDF_PATH" ]]; then
  echo "❌ 找不到文件：$PDF_PATH"
  printf "按回车键退出..."
  read -r
  exit 1
fi

echo ""
printf "👉 每面排几页？输入 1（原版）/ 2（2合一省一半纸）/ 4（4合一极速）[默认 1]："
read -r NUP
NUP=${NUP:-1}

echo ""
printf "👉 页面方向？auto（自动识别，推荐）/ portrait（竖）/ landscape（横）[默认 auto]："
read -r ORIENT
ORIENT=${ORIENT:-auto}

echo ""
printf "👉 每批最多几张纸？（防喷墨机粘纸重张，建议 8–10）[默认 8]："
read -r SHEETS
SHEETS=${SHEETS:-8}

echo ""
printf "👉 精准页码范围？（如 32-35 用于局部补打；直接回车拆全部页）："
read -r RANGE

ARGS=("$PDF_PATH" "--nup" "$NUP" "--orient" "$ORIENT" "--sheets" "$SHEETS")
if [[ -n "$RANGE" ]]; then
  ARGS+=("--range" "$RANGE")
fi

echo ""
run_swift "${ARGS[@]}"

echo ""
printf "按回车键退出..."
read -r
