import Foundation
import PDFKit

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: pagecount <file.pdf>\n", stderr)
    exit(1)
}
let url = URL(fileURLWithPath: CommandLine.arguments[1])
guard let doc = PDFDocument(url: url) else {
    fputs("Failed to open PDF: \(url.path)\n", stderr)
    exit(1)
}
print(doc.pageCount)
