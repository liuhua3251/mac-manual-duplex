import Foundation
import AppKit
import PDFKit
import CoreGraphics

let args = Array(CommandLine.arguments.dropFirst())
guard args.count >= 2 else {
    fputs("Usage: make-fixture <out.pdf> <pageCount> [--empty]\n", stderr)
    exit(1)
}

let outURL = URL(fileURLWithPath: args[0])
let isEmpty = args.contains("--empty")
let pageCount = isEmpty ? 0 : (Int(args[1]) ?? 0)

let a4Width: CGFloat = 595.28
let a4Height: CGFloat = 841.89

func drawMarkerPage(ctx: CGContext, box: CGRect, pageNumber: Int, note: String) {
    ctx.setFillColor(gray: 1.0, alpha: 1.0)
    ctx.fill(box)

    // Visible frame flush inside the page box to make clipping/offset bugs obvious.
    ctx.setStrokeColor(red: 0.1, green: 0.3, blue: 0.8, alpha: 1.0)
    ctx.setLineWidth(4.0)
    ctx.stroke(box.insetBy(dx: 12, dy: 12))

    // Colored corner squares for orientation check.
    ctx.setFillColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 1.0)
    ctx.fill(CGRect(x: box.minX + 20, y: box.maxY - 56, width: 36, height: 36))
    ctx.setFillColor(red: 0.2, green: 0.7, blue: 0.3, alpha: 1.0)
    ctx.fill(CGRect(x: box.maxX - 56, y: box.minY + 20, width: 36, height: 36))

    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx

    let topAttr: [NSAttributedString.Key: Any] = [
        .font: NSFont.boldSystemFont(ofSize: 28),
        .foregroundColor: NSColor.black
    ]
    let topStr = NSAttributedString(string: "TOP ▲", attributes: topAttr)
    topStr.draw(at: NSPoint(x: box.midX - topStr.size().width / 2, y: box.maxY - 80))

    let numAttr: [NSAttributedString.Key: Any] = [
        .font: NSFont.boldSystemFont(ofSize: 160),
        .foregroundColor: NSColor.black
    ]
    let numStr = NSAttributedString(string: "\(pageNumber)", attributes: numAttr)
    numStr.draw(at: NSPoint(x: box.midX - numStr.size().width / 2, y: box.midY - numStr.size().height / 2 + 10))

    if !note.isEmpty {
        let noteAttr: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 20),
            .foregroundColor: NSColor.darkGray
        ]
        let noteStr = NSAttributedString(string: note, attributes: noteAttr)
        noteStr.draw(at: NSPoint(x: box.midX - noteStr.size().width / 2, y: box.minY + 80))
    }

    NSGraphicsContext.restoreGraphicsState()
}

if isEmpty {
    var mediaBox = CGRect(x: 0, y: 0, width: a4Width, height: a4Height)
    guard let ctx = CGContext(outURL as CFURL, mediaBox: &mediaBox, nil) else {
        fputs("Failed to create PDF context\n", stderr)
        exit(1)
    }
    ctx.closePDF()
    if let doc = PDFDocument(url: outURL), doc.pageCount == 0 {
        exit(0)
    }
    fputs("Warning: PDFKit did not open empty PDF as 0-page document\n", stderr)
    exit(2)
}

let tempURL = outURL.deletingLastPathComponent().appendingPathComponent(".__fixture_tmp_\(ProcessInfo.processInfo.processIdentifier).pdf")
var defaultBox = CGRect(x: 0, y: 0, width: a4Width, height: a4Height)
guard let ctx = CGContext(tempURL as CFURL, mediaBox: &defaultBox, nil) else {
    fputs("Failed to create PDF context\n", stderr)
    exit(1)
}

for p in 1...pageCount {
    var pageBox = (p == 6)
        ? CGRect(x: 60, y: 60, width: a4Width, height: a4Height)
        : CGRect(x: 0, y: 0, width: a4Width, height: a4Height)
    let boxData = Data(bytes: &pageBox, count: MemoryLayout<CGRect>.size) as CFData
    let pageInfo: [CFString: Any] = [kCGPDFContextMediaBox: boxData]
    ctx.beginPDFPage(pageInfo as CFDictionary)

    var note = ""
    if p == 6 { note = "mediaBox origin (60, 60)" }
    if p == 7 { note = "rotation = 90" }
    drawMarkerPage(ctx: ctx, box: pageBox, pageNumber: p, note: note)

    ctx.endPDFPage()
}
ctx.closePDF()

guard let doc = PDFDocument(url: tempURL) else {
    fputs("Failed to reload temporary fixture PDF\n", stderr)
    exit(1)
}
if doc.pageCount >= 7, let page7 = doc.page(at: 6) {
    page7.rotation = 90
}
guard doc.write(to: outURL) else {
    fputs("Failed to write final fixture PDF\n", stderr)
    exit(1)
}
try? FileManager.default.removeItem(at: tempURL)
