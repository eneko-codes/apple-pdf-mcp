import AppKit
import Foundation
import PDFKit

enum Names {

    static let documentAttributes: [(name: String, key: PDFDocumentAttribute)] = [
        ("title", .titleAttribute), ("author", .authorAttribute), ("subject", .subjectAttribute),
        ("creator", .creatorAttribute), ("producer", .producerAttribute),
        ("creationDate", .creationDateAttribute), ("modificationDate", .modificationDateAttribute),
        ("keywords", .keywordsAttribute),
    ]

    static let accessPermissions: [(name: String, flag: PDFAccessPermissions)] = [
        ("allowsLowQualityPrinting", .allowsLowQualityPrinting),
        ("allowsHighQualityPrinting", .allowsHighQualityPrinting),
        ("allowsDocumentChanges", .allowsDocumentChanges),
        ("allowsDocumentAssembly", .allowsDocumentAssembly),
        ("allowsContentCopying", .allowsContentCopying),
        ("allowsContentAccessibility", .allowsContentAccessibility),
        ("allowsCommenting", .allowsCommenting),
        ("allowsFormFieldEntry", .allowsFormFieldEntry),
    ]

    static let displayBoxes: [(name: String, box: PDFDisplayBox)] = [
        ("mediaBox", .mediaBox), ("cropBox", .cropBox), ("bleedBox", .bleedBox),
        ("trimBox", .trimBox), ("artBox", .artBox),
    ]

    static let findOptions: [(name: String, option: NSString.CompareOptions)] = [
        ("caseInsensitive", .caseInsensitive), ("literal", .literal), ("backwards", .backwards),
        ("diacriticInsensitive", .diacriticInsensitive),
    ]

    static let annotationTypes: [(name: String, subtype: PDFAnnotationSubtype)] = [
        ("Text", .text), ("Link", .link), ("FreeText", .freeText), ("Line", .line),
        ("Square", .square), ("Circle", .circle), ("Highlight", .highlight),
        ("Underline", .underline), ("StrikeOut", .strikeOut), ("Ink", .ink), ("Stamp", .stamp),
        ("Popup", .popup), ("Widget", .widget),
    ]

    static let lineStyles: [(name: String, style: PDFLineStyle)] = [
        ("none", .none), ("square", .square), ("circle", .circle), ("diamond", .diamond),
        ("openArrow", .openArrow), ("closedArrow", .closedArrow),
    ]

    static let iconTypes: [(name: String, icon: PDFTextAnnotationIconType)] = [
        ("comment", .comment), ("key", .key), ("note", .note), ("help", .help),
        ("newParagraph", .newParagraph), ("paragraph", .paragraph), ("insert", .insert),
    ]

    static let markupTypes: [(name: String, markup: PDFMarkupType)] = [
        ("highlight", .highlight), ("strikeOut", .strikeOut), ("underline", .underline),
        ("redact", .redact),
    ]

    static let widgetFieldTypes: [(name: String, type: PDFAnnotationWidgetSubtype)] = [
        ("button", .button), ("choice", .choice), ("signature", .signature), ("text", .text),
    ]

    static let widgetControlTypes: [(name: String, type: PDFWidgetControlType)] = [
        ("unknownControl", .unknownControl), ("pushButtonControl", .pushButtonControl),
        ("radioButtonControl", .radioButtonControl), ("checkBoxControl", .checkBoxControl),
    ]

    static let cellStates: [(name: String, state: PDFWidgetCellState)] = [
        ("mixedState", .mixedState), ("offState", .offState), ("onState", .onState),
    ]

    static let borderStyles: [(name: String, style: PDFBorderStyle)] = [
        ("solid", .solid), ("dashed", .dashed), ("beveled", .beveled), ("inset", .inset),
        ("underline", .underline),
    ]

    static let alignments: [(name: String, alignment: NSTextAlignment)] = [
        ("left", .left), ("right", .right), ("center", .center), ("justified", .justified),
        ("natural", .natural),
    ]

    static let namedActions: [(name: String, action: PDFActionNamedName)] = [
        ("none", .none), ("nextPage", .nextPage), ("previousPage", .previousPage),
        ("firstPage", .firstPage), ("lastPage", .lastPage), ("goBack", .goBack),
        ("goForward", .goForward), ("goToPage", .goToPage), ("find", .find), ("print", .print),
        ("zoomIn", .zoomIn), ("zoomOut", .zoomOut),
    ]
}
