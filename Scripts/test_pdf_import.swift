import AppKit
import CoreText
import Foundation
import PDFKit

@main
enum PDFImportChecks {
    static func main() throws {
        guard CommandLine.arguments.count == 3 else { fatalError("Expected a PDF path and test case.") }
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        switch CommandLine.arguments[2] {
        case "create-text":
            createTextPDF(at: url)
        case "create-scan":
            createScannedPDF(at: url)
        case "create-short":
            createShortTextPDF(at: url)
        case "text":
            let book = try BookImporter.parse(url)
            guard book.chapters.map(\.title) == ["Page 1", "Page 2", "Page 3"] else {
                fatalError("PDF page navigation was not preserved: \(book.chapters.map(\.title))")
            }
            guard book.chapters.allSatisfy({ !$0.text.contains("Repeated header") }) else {
                fatalError("Repeated page furniture was not removed.")
            }
            guard book.chapters[1].text.contains("second page") else {
                fatalError("Page text was not associated with its source page.")
            }
            guard let coverData = book.coverData, NSImage(data: coverData) != nil else {
                fatalError("The PDF first-page cover thumbnail could not be rendered.")
            }
        case "scan":
            do {
                _ = try BookImporter.parse(url)
                fatalError("Image-only PDF was accepted as readable text.")
            } catch ImportError.scannedPDF {
                break
            }
        case "short":
            let book = try BookImporter.parse(url)
            guard book.chapters.count == 1, book.chapters[0].text.contains("Hi.") else {
                fatalError("A short selectable-text PDF was incorrectly rejected.")
            }
        default:
            fatalError("Unknown PDF fixture case.")
        }
    }

    private static func createTextPDF(at url: URL) {
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else {
            fatalError("Could not create text PDF fixture.")
        }
        let paragraphs = [
            "This first page contains enough text to verify extraction and its original page number.",
            "This second page contains different words and preserves its location as page two.",
            "This third page confirms that repeated page furniture is detected across documents."
        ]
        for paragraph in paragraphs {
            context.beginPDFPage(nil)
            context.saveGState()
            context.translateBy(x: 0, y: mediaBox.height)
            context.scaleBy(x: 1, y: -1)
            let font = CTFontCreateWithName("Georgia" as CFString, 16, nil)
            let text = NSAttributedString(string: "Repeated header\n\n\(paragraph)",
                                          attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
            let framesetter = CTFramesetterCreateWithAttributedString(text)
            let path = CGPath(rect: CGRect(x: 72, y: 72, width: 468, height: 648), transform: nil)
            CTFrameDraw(CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil), context)
            context.restoreGState()
            context.endPDFPage()
        }
        context.closePDF()
    }

    private static func createScannedPDF(at url: URL) {
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(url as CFURL, mediaBox: &mediaBox, nil),
              let bitmap = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                     bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let image = bitmap.makeImage() else {
            fatalError("Could not create image-only PDF fixture.")
        }
        context.beginPDFPage(nil)
        context.draw(image, in: mediaBox.insetBy(dx: 72, dy: 72))
        context.endPDFPage()
        context.closePDF()
    }

    private static func createShortTextPDF(at url: URL) {
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else {
            fatalError("Could not create short text PDF fixture.")
        }
        context.beginPDFPage(nil)
        context.saveGState()
        context.translateBy(x: 0, y: mediaBox.height)
        context.scaleBy(x: 1, y: -1)
        let font = CTFontCreateWithName("Georgia" as CFString, 16, nil)
        let text = NSAttributedString(string: "Hi.",
                                      attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let framesetter = CTFramesetterCreateWithAttributedString(text)
        let path = CGPath(rect: CGRect(x: 72, y: 72, width: 468, height: 648), transform: nil)
        CTFrameDraw(CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil), context)
        context.restoreGState()
        context.endPDFPage()
        context.closePDF()
    }
}
