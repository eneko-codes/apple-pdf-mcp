import Compression
import Foundation

struct RawPDF {

    struct Object {
        let number: Int
        let body: Data

        init(_ number: Int, _ text: String) {
            self.number = number
            self.body = Data(text.utf8)
        }

        init(_ number: Int, dictionary: String, stream: Data) {
            self.number = number
            var data = Data("<< \(dictionary) /Length \(stream.count) >>\nstream\n".utf8)
            data.append(stream)
            data.append(Data("\nendstream".utf8))
            self.body = data
        }
    }

    private(set) var data = Data("%PDF-1.7\n".utf8)
    private var offsets: [Int: Int] = [:]
    private var previousStart: Int?

    mutating func write(_ objects: [Object]) {
        for object in objects {
            offsets[object.number] = data.count
            data.append(Data("\(object.number) 0 obj\n".utf8))
            data.append(object.body)
            data.append(Data("\nendobj\n".utf8))
        }
    }

    mutating func finish(root: Int, info: Int? = nil, size: Int, changed: [Int]) {
        let start = data.count
        var table = "xref\n"
        let sorted = changed.sorted()
        if previousStart == nil {
            table += "0 \(size)\n0000000000 65535 f \n"
            for number in 1..<size {
                table += String(format: "%010d 00000 n \n", offsets[number] ?? 0)
            }
        } else {
            for number in sorted {
                table += "\(number) 1\n" + String(format: "%010d 00000 n \n", offsets[number] ?? 0)
            }
        }
        var trailer = "trailer\n<< /Size \(size) /Root \(root) 0 R"
        if let info { trailer += " /Info \(info) 0 R" }
        if let previousStart { trailer += " /Prev \(previousStart)" }
        trailer += " >>\nstartxref\n\(start)\n%%EOF\n"
        data.append(Data((table + trailer).utf8))
        previousStart = start
    }
}

enum PDFBytes {

    static func streams(in data: Data) -> [Data] {
        var found: [Data] = []
        let open = Data("stream".utf8)
        let close = Data("endstream".utf8)
        var cursor = data.startIndex
        while let start = data.range(of: open, in: cursor..<data.endIndex) {
            guard !data[max(data.startIndex, start.lowerBound - 3)..<start.lowerBound].elementsEqual(Data("end".utf8))
            else {
                cursor = start.upperBound
                continue
            }
            var bodyStart = start.upperBound
            if data[bodyStart] == 0x0D { bodyStart += 1 }
            if data[bodyStart] == 0x0A { bodyStart += 1 }
            guard let end = data.range(of: close, in: bodyStart..<data.endIndex) else { break }
            found.append(data[bodyStart..<end.lowerBound])
            cursor = end.upperBound
        }
        return found
    }

    static func inflated(_ stream: Data) -> Data? {
        guard stream.count > 6 else { return nil }
        let body = stream.dropFirst(2)
        let capacity = 64 * 1024 * 1024
        let destination = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { destination.deallocate() }
        let written = body.withUnsafeBytes { raw -> Int in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(
                destination, capacity, base, body.count, nil, COMPRESSION_ZLIB)
        }
        return written > 0 ? Data(bytes: destination, count: written) : nil
    }

    static func everyReadableForm(of file: Data) -> [Data] {
        var forms = [file]
        for stream in streams(in: file) {
            forms.append(stream)
            if let plain = inflated(stream) { forms.append(plain) }
        }
        return forms
    }

    static func encodings(of text: String) -> [Data] {
        let ascii = Data(text.utf8)
        var utf16 = Data([0xFE, 0xFF])
        for unit in text.utf16 { utf16.append(contentsOf: [UInt8(unit >> 8), UInt8(unit & 0xFF)]) }
        let utf16WithoutMark = utf16.dropFirst(2)
        func hex(_ data: some Sequence<UInt8>, uppercase: Bool) -> Data {
            Data(data.map { String(format: uppercase ? "%02X" : "%02x", $0) }.joined().utf8)
        }
        var forms = [ascii, utf16, Data(utf16WithoutMark)]
        for uppercase in [true, false] {
            forms += [hex(ascii, uppercase: uppercase), hex(utf16, uppercase: uppercase), hex(utf16WithoutMark, uppercase: uppercase)]
        }
        return forms
    }

    static func holds(_ text: String, in file: Data) -> Bool {
        let needles = encodings(of: text)
        for form in everyReadableForm(of: file) {
            for needle in needles where form.range(of: needle) != nil { return true }
        }
        return false
    }
}

enum RedactionFixture {

    static let secret = "SECRET-ALPHA"
    static let publicText = "Public line stays"
    static let otherPageText = "Other page text stays"
    static let otherPageNote = "Other page note stays"
    static let imagePattern: [UInt8] = [0x11, 0x77, 0xCC, 0x22, 0x88, 0xDD, 0x33, 0x99, 0xEE]
    static let imageSide = 8
    static let imageRectangle = CGRect(x: 72, y: 380, width: 200, height: 200)
    static let textRectangle = CGRect(x: 60, y: 690, width: 400, height: 30)

    static func imageBytes() -> Data {
        var bytes = Data()
        for index in 0..<(imageSide * imageSide * 3) { bytes.append(imagePattern[index % imagePattern.count]) }
        return bytes
    }

    static func pageContent(_ lines: [(String, Int)], image: Bool) -> Data {
        var text = ""
        if image { text += "q 200 0 0 200 72 380 cm /Im1 Do Q\n" }
        for (line, y) in lines { text += "BT /F1 14 Tf 72 \(y) Td (\(line)) Tj ET\n" }
        return Data(text.utf8)
    }

    static func document() -> RawPDF {
        var pdf = RawPDF()
        pdf.write([
            .init(1, "<< /Type /Catalog /Pages 2 0 R /Outlines 20 0 R /Metadata 30 0 R /AcroForm << /Fields [14 0 R] /DA (/Helv 0 Tf 0 g) >> >>"),
            .init(2, "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>"),
            .init(3, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 5 0 R /Resources << /Font << /F1 6 0 R >> /XObject << /Im1 7 0 R >> >> /Annots [8 0 R 9 0 R 14 0 R] >>"),
            .init(4, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 10 0 R /Resources << /Font << /F1 6 0 R >> >> /Annots [11 0 R] >>"),
            .init(5, dictionary: "", stream: pageContent([("Account \(secret)", 700), (publicText, 660)], image: true)),
            .init(6, "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"),
            .init(7, dictionary: "/Type /XObject /Subtype /Image /Width \(imageSide) /Height \(imageSide) /ColorSpace /DeviceRGB /BitsPerComponent 8", stream: imageBytes()),
            .init(8, "<< /Type /Annot /Subtype /Text /Rect [300 700 320 720] /Contents (note \(secret)) /P 3 0 R >>"),
            .init(9, "<< /Type /Annot /Subtype /FreeText /Rect [300 600 500 640] /Contents (free \(secret)) /DA (/Helv 12 Tf 0 g) /P 3 0 R >>"),
            .init(10, dictionary: "", stream: pageContent([(otherPageText, 700)], image: false)),
            .init(11, "<< /Type /Annot /Subtype /Text /Rect [300 700 320 720] /Contents (\(otherPageNote)) /P 4 0 R >>"),
            .init(14, "<< /Type /Annot /Subtype /Widget /FT /Tx /T (account) /V (\(secret)) /Rect [72 300 300 320] /P 3 0 R /DA (/Helv 12 Tf 0 g) >>"),
            .init(20, "<< /Type /Outlines /First 21 0 R /Last 22 0 R /Count 2 >>"),
            .init(21, "<< /Title (Chapter \(secret)) /Parent 20 0 R /Next 22 0 R /Dest [3 0 R /XYZ 0 792 null] >>"),
            .init(22, "<< /Title (Second chapter) /Parent 20 0 R /Prev 21 0 R /Dest [4 0 R /XYZ 0 792 null] >>"),
            .init(30, dictionary: "/Type /Metadata /Subtype /XML", stream: Data("<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\"><rdf:Description xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:title>Report \(secret)</dc:title><dc:description>Long \(secret) text</dc:description></rdf:Description></rdf:RDF></x:xmpmeta>".utf8)),
            .init(31, "<< /Title (Report \(secret)) /Author (Alice Example) /Subject (About \(secret)) /Keywords (\(secret), tax) /CustomField (custom \(secret)) /Creator (Tool \(secret)) /Producer (Made for \(secret)) >>"),
        ])
        pdf.finish(root: 1, info: 31, size: 32, changed: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 14, 20, 21, 22, 30, 31])
        return pdf
    }

    static let earlierRevisionSecret = "OLD-REVISION-SECRET"

    static func documentWithEarlierRevision() -> RawPDF {
        var pdf = RawPDF()
        pdf.write([
            .init(1, "<< /Type /Catalog /Pages 2 0 R >>"),
            .init(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
            .init(3, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>"),
            .init(4, dictionary: "", stream: pageContent([("Draft \(earlierRevisionSecret)", 700)], image: false)),
            .init(5, "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"),
        ])
        pdf.finish(root: 1, size: 6, changed: [1, 2, 3, 4, 5])
        pdf.write([
            .init(4, dictionary: "", stream: pageContent([("Final text", 700)], image: false))
        ])
        pdf.finish(root: 1, size: 6, changed: [4])
        return pdf
    }
}

extension RedactionFixture {

    static func singlePage(rotate: Int, cropBox: String?, includePublicLine: Bool = true) -> RawPDF {
        var pdf = RawPDF()
        let crop = cropBox.map { " /CropBox [\($0)]" } ?? ""
        var text = "BT /F1 40 Tf 120 400 Td (\(secret)) Tj ET\n"
        if includePublicLine { text += "BT /F1 14 Tf 120 300 Td (\(publicText)) Tj ET\n" }
        let content = Data(text.utf8)
        pdf.write([
            .init(1, "<< /Type /Catalog /Pages 2 0 R >>"),
            .init(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
            .init(3, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792]\(crop) /Rotate \(rotate) /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>"),
            .init(4, dictionary: "", stream: content),
            .init(5, "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"),
        ])
        pdf.finish(root: 1, size: 6, changed: [1, 2, 3, 4, 5])
        return pdf
    }
}

enum AnnotatedFixture {

    static func document() -> RawPDF {
        var pdf = RawPDF()
        pdf.write([
            .init(1, "<< /Type /Catalog /Pages 2 0 R >>"),
            .init(2, "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>"),
            .init(3, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 5 0 R /Resources << /Font << /F1 6 0 R >> >> /Annots [10 0 R 11 0 R 12 0 R 13 0 R 14 0 R 15 0 R 16 0 R 17 0 R 18 0 R] >>"),
            .init(4, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 5 0 R /Resources << /Font << /F1 6 0 R >> >> /Annots [19 0 R] >>"),
            .init(5, dictionary: "", stream: RedactionFixture.pageContent([("Annotated page", 700)], image: false)),
            .init(6, "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"),
            .init(10, "<< /Type /Annot /Subtype /Highlight /Rect [72 690 200 710] /QuadPoints [72 710 200 710 72 690 200 690] /C [1 1 0] /P 3 0 R >>"),
            .init(11, "<< /Type /Annot /Subtype /Link /Rect [72 600 200 620] /Border [0 0 0] /A << /S /URI /URI (https://example.com) >> /P 3 0 R >>"),
            .init(12, "<< /Type /Annot /Subtype /Text /Rect [300 600 320 620] /Contents (a note) /P 3 0 R >>"),
            .init(13, "<< /Type /Annot /Subtype /Square /Rect [300 500 400 550] /C [1 0 0] /P 3 0 R >>"),
            .init(14, "<< /Type /Annot /Subtype /FreeText /Rect [300 400 400 450] /Contents (free) /DA (/Helv 12 Tf 0 g) /P 3 0 R >>"),
            .init(15, "<< /Type /Annot /Subtype /Circle /Rect [100 300 150 350] /C [0 0 1] /P 3 0 R >>"),
            .init(16, "<< /Type /Annot /Subtype /Underline /Rect [72 650 200 670] /QuadPoints [72 670 200 670 72 650 200 650] /C [0 1 0] /P 3 0 R >>"),
            .init(17, "<< /Type /Annot /Subtype /StrikeOut /Rect [72 620 200 640] /QuadPoints [72 640 200 640 72 620 200 620] /C [0 1 0] /P 3 0 R >>"),
            .init(18, "<< /Type /Annot /Subtype /Line /Rect [10 10 100 100] /L [10 10 100 100] /C [0 0 0] /P 3 0 R >>"),
            .init(19, "<< /Type /Annot /Subtype /Widget /FT /Tx /T (field) /V (value) /Rect [72 300 300 320] /P 4 0 R /DA (/Helv 12 Tf 0 g) >>"),
        ])
        pdf.finish(root: 1, size: 20, changed: [1, 2, 3, 4, 5, 6, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19])
        return pdf
    }
}

enum LargeFixture {

    static let needle = "needle"

    static func document(pageCount: Int, annotationEvery: Int = 20, outlineEvery: Int = 10, labelPrefix: String? = nil) -> RawPDF {
        var pdf = RawPDF()
        var objects: [RawPDF.Object] = []
        var kids: [String] = []
        var outlineItems: [Int] = []
        let outlineBase = 10 + 3 * pageCount + 10
        for page in 0..<pageCount {
            let pageNumber = 10 + 3 * page
            kids.append("\(pageNumber) 0 R")
            var annotations = ""
            if page % annotationEvery == 0 {
                annotations = " /Annots [\(pageNumber + 2) 0 R]"
                objects.append(.init(pageNumber + 2, "<< /Type /Annot /Subtype /Square /Rect [10 10 60 60] /C [1 0 0] /Contents (note \(page)) /P \(pageNumber) 0 R >>"))
            }
            objects.append(.init(pageNumber, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents \(pageNumber + 1) 0 R /Resources << /Font << /F1 3 0 R >> >>\(annotations) >>"))
            let marker = page % 7 == 0 ? " \(needle)" : ""
            objects.append(
                .init(pageNumber + 1, dictionary: "", stream: RedactionFixture.pageContent([("Page \(page) text line one\(marker)", 700), ("Page \(page) second line", 660)], image: false)))
            if page % outlineEvery == 0 { outlineItems.append(page) }
        }
        let labels = labelPrefix.map { " /PageLabels << /Nums [0 << /S /D /P (\($0)) >>] >>" } ?? ""
        let outlines = outlineItems.isEmpty ? "" : " /Outlines 4 0 R"
        objects.append(.init(1, "<< /Type /Catalog /Pages 2 0 R\(outlines)\(labels) >>"))
        objects.append(.init(2, "<< /Type /Pages /Kids [\(kids.joined(separator: " "))] /Count \(pageCount) >>"))
        objects.append(.init(3, "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"))
        if !outlineItems.isEmpty {
            objects.append(.init(4, "<< /Type /Outlines /First \(outlineBase) 0 R /Last \(outlineBase + outlineItems.count - 1) 0 R /Count \(outlineItems.count) >>"))
            for (position, page) in outlineItems.enumerated() {
                let prev = position > 0 ? " /Prev \(outlineBase + position - 1) 0 R" : ""
                let next = position < outlineItems.count - 1 ? " /Next \(outlineBase + position + 1) 0 R" : ""
                objects.append(.init(outlineBase + position, "<< /Title (Section \(page)) /Parent 4 0 R\(prev)\(next) /Dest [\(10 + 3 * page) 0 R /XYZ 0 792 null] >>"))
            }
        }
        pdf.write(objects.sorted { $0.number < $1.number })
        let size = outlineBase + outlineItems.count + 1
        pdf.finish(root: 1, size: size, changed: [])
        return pdf
    }
}
