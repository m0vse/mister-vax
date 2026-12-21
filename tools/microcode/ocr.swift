// Native macOS scan transcription helper. Outputs candidates, never verified ROM.
import Foundation
import PDFKit
import Vision
import AppKit
let args = CommandLine.arguments
if args.count != 5 { fatalError("usage: ocr listing.pdf output-directory first-page last-page") }
let pdf = PDFDocument(url: URL(fileURLWithPath: args[1]))!
let output = URL(fileURLWithPath: args[2])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for pageIndex in (Int(args[3])! - 1)..<Int(args[4])! {
    let destination = output.appendingPathComponent(String(format: "page-%04d.json", pageIndex+1))
    if FileManager.default.fileExists(atPath: destination.path) { continue }
    try autoreleasepool {
        let page = pdf.page(at: pageIndex)!
        let bounds = page.bounds(for: .mediaBox)
        let scale: CGFloat = 3
        let w = Int(bounds.width * scale), h = Int(bounds.height * scale)
        let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x:0,y:0,width:w,height:h))
        context.scaleBy(x:scale,y:scale)
        page.draw(with: .mediaBox, to:context)
        let image = context.makeImage()!.cropping(to:CGRect(x:0,y:0,width:Int(CGFloat(w)*0.34),height:h))!
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        try VNImageRequestHandler(cgImage:image).perform([request])
        let rows: [[String: Any]] = (request.results ?? []).map { observation in
            ["y": Double(observation.boundingBox.midY), "x": Double(observation.boundingBox.minX),
             "candidates": observation.topCandidates(3).map { ["text":$0.string,"confidence":Double($0.confidence)] as [String:Any] }]
        }
        let data = try JSONSerialization.data(withJSONObject:["pdf_page":pageIndex+1,"rows":rows], options:[.prettyPrinted,.sortedKeys])
        try data.write(to:destination)
        if (pageIndex+1) % 25 == 0 { print("OCR page \(pageIndex+1)") }
    }
}
