import Foundation
import Testing

@testable import PDFMCPCore

/// The logic that sits beside PDFKit rather than inside it, driven with plain values.
@Suite("PDF model")
struct PDFModelTests {

    /// A page of text searched the way `findString` searches it: a line break in the text
    /// is a literal "\n", matched only by a "\n" in the query.
    private struct Hit: Equatable {
        let page: Int
        let location: Int
        let length: Int
    }

    private static func search(_ pages: [String]) -> (String) -> [Hit] {
        { needle in
            pages.enumerated().flatMap { page, text -> [Hit] in
                var hits: [Hit] = []
                var from = text.startIndex
                while let found = text.range(of: needle, options: .caseInsensitive, range: from..<text.endIndex) {
                    hits.append(
                        Hit(
                            page: page, location: text.distance(from: text.startIndex, to: found.lowerBound),
                            length: needle.count))
                    from = found.upperBound
                }
                return hits
            }
        }
    }

    private static func find(_ query: String, in pages: [String]) -> [Hit] {
        PhraseSearch.find(query, using: search(pages)) {
            PhraseSearch.Position(page: $0.page, location: $0.location, length: $0.length)
        }
    }

    @Test("Each space of a phrase is also tried as a line break, one at a time")
    func variants() {
        #expect(PhraseSearch.variants(of: "one two three") == ["one two three", "one\ntwo three", "one two\nthree"])
        #expect(PhraseSearch.variants(of: "single") == ["single"])
    }

    /// pdf_search and pdf_highlight_text both go through this: a phrase found on one line
    /// in one place and wrapped in another is found in both, in document order.
    @Test("A phrase is found both where it wraps and where it does not, in document order")
    func wrappedAndDirectHitsCombine() {
        let pages = [
            "Confidential\nInformation is defined below.",
            "Any Confidential Information stays here. Confidential\ninformation again.",
        ]
        let hits = Self.find("confidential information", in: pages)
        #expect(
            hits == [
                Hit(page: 0, location: 0, length: 24),
                Hit(page: 1, location: 4, length: 24),
                Hit(page: 1, location: 41, length: 24),
            ])
    }

    @Test("A place two variants both find is reported once")
    func duplicatesAreDropped() {
        let hits = PhraseSearch.find("a b", using: { _ in [Hit(page: 0, location: 3, length: 3)] }) {
            PhraseSearch.Position(page: $0.page, location: $0.location, length: $0.length)
        }
        #expect(hits == [Hit(page: 0, location: 3, length: 3)])
    }

    @Test("A rotation turns a page from where it is, and two entries for one page both count")
    func rotationsAdd() {
        let current = [1: 90, 2: 0, 3: 270]
        let final = PDFPageRotation.final(
            [
                PDFPageRotation(page: 1, degrees: 90),
                PDFPageRotation(page: 2, degrees: -90),
                PDFPageRotation(page: 3, degrees: 180),
                PDFPageRotation(page: 2, degrees: 180),
            ],
            current: { current[$0] ?? 0 })
        #expect(
            final == [
                PDFPageRotation(page: 1, degrees: 180),
                PDFPageRotation(page: 2, degrees: 90),
                PDFPageRotation(page: 3, degrees: 90),
            ])
    }

    @Test("Each permission brings in every right it implies, through a chain")
    func impliedRightsChain() {
        #expect(
            PDFPermission.closing([.documentChanges])
                == [.documentChanges, .commenting, .formFieldEntry])
        #expect(PDFPermission.closing([]) == [])
    }
}
