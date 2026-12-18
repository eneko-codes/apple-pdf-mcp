import CoreGraphics
import Foundation

public final class Arguments {
    private final class Sink {
        var notices: [String] = []
    }

    private let values: [String: Value]
    private let context: String
    private let sink: Sink

    public var notices: [String] { sink.notices }

    public init(_ values: [String: Value]?) {
        self.values = values ?? [:]
        self.context = ""
        self.sink = Sink()
    }

    private init(_ values: [String: Value], context: String, sink: Sink) {
        self.values = values
        self.context = context
        self.sink = sink
    }

    private func label(_ name: String) -> String {
        context.isEmpty ? name : "\(context).\(name)"
    }

    private func bad(_ name: String, _ reason: String) -> ToolError {
        ToolError.badArgument(name: label(name), reason: reason)
    }

    public func requireOnly(_ allowed: [String]) throws {
        let unknown = values.keys.filter { !allowed.contains($0) }.sorted()
        guard !unknown.isEmpty else { return }
        throw ToolError.unknownArguments(
            unknown, allowed: allowed, in: context.isEmpty ? nil : context)
    }

    public func has(_ name: String) -> Bool { values[name] != nil }

    public func isExplicitNull(_ name: String) -> Bool { values[name]?.isNull == true }

    public var keys: [String] { values.keys.sorted() }

    public var contextName: String { context.isEmpty ? "arguments" : context }

    private func given(_ name: String) -> Value? {
        guard let raw = values[name], !raw.isNull else { return nil }
        return raw
    }

    public func requiredString(_ name: String) throws -> String {
        guard let text = try optionalString(name) else { throw ToolError.missingArgument(label(name)) }
        return text
    }

    public func optionalString(_ name: String) throws -> String? {
        guard let raw = given(name) else { return nil }
        guard let text = raw.stringValue else { throw bad(name, "text was expected") }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw bad(name, "it is empty") }
        return trimmed
    }

    public func verbatimString(_ name: String) throws -> String? {
        guard let raw = given(name) else { return nil }
        guard let text = raw.stringValue else { throw bad(name, "text was expected") }
        return text
    }

    public func password(_ name: String = "password") throws -> String? {
        guard let text = try verbatimString(name), !text.isEmpty else { return nil }
        return text
    }

    public func bool(_ name: String) throws -> Bool? {
        guard let raw = given(name) else { return nil }
        guard let flag = raw.boolValue else { throw bad(name, "true or false was expected") }
        return flag
    }

    public func bool(_ name: String, default fallback: Bool) throws -> Bool {
        try bool(name) ?? fallback
    }

    private func wholeNumber(_ name: String) throws -> Int? {
        guard let raw = given(name) else { return nil }
        guard let number = raw.intValue else { throw bad(name, "a whole number was expected") }
        return number
    }

    public func int(_ name: String, default fallback: Int, in range: ClosedRange<Int>) throws -> Int {
        guard let number = try wholeNumber(name) else { return fallback }
        return ToolStandard.clamp(number, to: range, argument: label(name), notices: &sink.notices)
    }

    public func double(_ name: String, default fallback: Double, in range: ClosedRange<Double>)
        throws -> Double
    {
        guard let asked = try optionalDouble(name) else { return fallback }
        let used = Swift.min(Swift.max(asked, range.lowerBound), range.upperBound)
        if used != asked {
            sink.notices.append(
                Notice.adjusted(argument: label(name), asked: asked, range: range, used: used))
        }
        return used
    }

    public func optionalIdentifier(_ name: String, in range: ClosedRange<Int>) throws -> Int? {
        guard let number = try wholeNumber(name) else { return nil }
        guard range.contains(number) else {
            throw bad(
                name, "a whole number from \(range.lowerBound) to \(range.upperBound) was expected")
        }
        return number
    }

    public func requiredIdentifier(_ name: String, in range: ClosedRange<Int>) throws -> Int {
        guard let number = try optionalIdentifier(name, in: range) else {
            throw ToolError.missingArgument(label(name))
        }
        return number
    }

    public func page(defaultLimit: Int, limits: ClosedRange<Int>) throws -> (
        limit: Int, offset: Int
    ) {
        (
            try int("limit", default: defaultLimit, in: limits),
            try int("offset", default: 0, in: ToolCatalog.offsetRange)
        )
    }

    public func optionalDouble(_ name: String) throws -> Double? {
        guard let raw = given(name) else { return nil }
        guard let value = raw.doubleValue, value.isFinite else {
            throw bad(name, "a finite number was expected")
        }
        return value
    }

    public func requiredDouble(_ name: String) throws -> Double {
        guard let value = try optionalDouble(name) else { throw ToolError.missingArgument(label(name)) }
        return value
    }

    public func choice(_ name: String, from cases: [String]) throws -> String? {
        guard let raw = given(name) else { return nil }
        guard let text = raw.stringValue, cases.contains(text) else {
            throw bad(name, "one of \(cases.joined(separator: ", ")) was expected")
        }
        return text
    }

    public func requiredChoice(_ name: String, from cases: [String]) throws -> String {
        guard let text = try choice(name, from: cases) else {
            throw ToolError.missingArgument(label(name))
        }
        return text
    }

    public func optionalArray(_ name: String, maximum: Int = ToolCatalog.maximumItems) throws -> [Value]? {
        guard let raw = given(name) else { return nil }
        guard case .array(let array) = raw else { throw bad(name, "a list was expected") }
        guard array.count <= maximum else {
            throw bad(name, "it has \(array.count) entries; at most \(maximum) are accepted")
        }
        return array
    }

    public func requiredArray(_ name: String, maximum: Int = ToolCatalog.maximumItems) throws -> [Value] {
        guard let array = try optionalArray(name, maximum: maximum) else {
            throw ToolError.missingArgument(label(name))
        }
        guard !array.isEmpty else { throw bad(name, "it is empty") }
        return array
    }

    public func wholeNumbers(
        _ name: String, in range: ClosedRange<Int>, maximum: Int = ToolCatalog.maximumItems
    ) throws -> [Int]? {
        guard let array = try optionalArray(name, maximum: maximum) else { return nil }
        return try array.enumerated().map { position, element in
            guard let number = element.intValue, range.contains(number) else {
                throw bad(
                    "\(name)[\(position)]",
                    "a whole number from \(range.lowerBound) to \(range.upperBound) was expected")
            }
            return number
        }
    }

    public func strings(_ name: String, maximum: Int = ToolCatalog.maximumItems) throws -> [String]? {
        guard let array = try optionalArray(name, maximum: maximum) else { return nil }
        return try array.enumerated().map { position, element in
            guard let text = element.stringValue else {
                throw bad("\(name)[\(position)]", "text was expected")
            }
            return text
        }
    }

    public func object(_ name: String) throws -> Arguments? {
        guard let raw = given(name) else { return nil }
        return try Self.reader(raw, context: label(name), sink: sink)
    }

    public func requiredObject(_ name: String) throws -> Arguments {
        guard let reader = try object(name) else { throw ToolError.missingArgument(label(name)) }
        return reader
    }

    public func objects(_ name: String, maximum: Int = ToolCatalog.maximumItems) throws -> [Arguments]? {
        guard let array = try optionalArray(name, maximum: maximum) else { return nil }
        return try array.enumerated().map { position, element in
            try Self.reader(element, context: label("\(name)[\(position)]"), sink: sink)
        }
    }

    public func requiredObjects(_ name: String, maximum: Int = ToolCatalog.maximumItems) throws
        -> [Arguments]
    {
        guard let readers = try objects(name, maximum: maximum) else {
            throw ToolError.missingArgument(label(name))
        }
        guard !readers.isEmpty else { throw bad(name, "it is empty") }
        return readers
    }

    private static func reader(_ value: Value, context: String, sink: Sink) throws -> Arguments {
        guard case .object(let fields) = value else {
            throw ToolError.badArgument(name: context, reason: "an object was expected")
        }
        return Arguments(fields, context: context, sink: sink)
    }

    public func rawObject(_ name: String) throws -> [String: Value]? {
        guard let raw = given(name) else { return nil }
        guard case .object(let fields) = raw else { throw bad(name, "an object was expected") }
        return fields
    }

    public func point(_ name: String) throws -> CGPoint? {
        guard let reader = try object(name) else { return nil }
        try reader.requireOnly(["x", "y"])
        return CGPoint(x: try reader.requiredDouble("x"), y: try reader.requiredDouble("y"))
    }

    public func requiredPoint(_ name: String) throws -> CGPoint {
        guard let value = try point(name) else { throw ToolError.missingArgument(label(name)) }
        return value
    }

    public func rect(_ name: String) throws -> CGRect? {
        guard let reader = try object(name) else { return nil }
        return try reader.rectFields()
    }

    public func requiredRect(_ name: String) throws -> CGRect {
        guard let value = try rect(name) else { throw ToolError.missingArgument(label(name)) }
        return value
    }

    public func rectFields() throws -> CGRect {
        try requireOnly(["x", "y", "width", "height"])
        let rect = CGRect(
            x: try requiredDouble("x"), y: try requiredDouble("y"),
            width: try requiredDouble("width"), height: try requiredDouble("height"))
        guard rect.width >= 0, rect.height >= 0 else {
            throw ToolError.badArgument(
                name: context, reason: "width and height must not be negative")
        }
        return rect
    }

    public func points(_ name: String) throws -> [CGPoint]? {
        guard let array = try optionalArray(name, maximum: ToolCatalog.maximumPoints) else {
            return nil
        }
        return try array.enumerated().map { position, element in
            let reader = try Self.reader(element, context: label("\(name)[\(position)]"), sink: sink)
            try reader.requireOnly(["x", "y"])
            return CGPoint(x: try reader.requiredDouble("x"), y: try reader.requiredDouble("y"))
        }
    }

    public func color(_ name: String) throws -> CGColor? {
        guard let text = try optionalString(name) else { return nil }
        let digits = text.hasPrefix("#") ? String(text.dropFirst()) : text
        guard digits.count == 6 || digits.count == 8, digits.allSatisfy(\.isHexDigit),
            let packed = UInt64(digits, radix: 16)
        else {
            throw bad(name, "a \"#RRGGBB\" or \"#RRGGBBAA\" hex color was expected")
        }
        let hasAlpha = digits.count == 8
        let shift: (Int) -> Double = { position in
            Double((packed >> UInt64(position)) & 0xFF) / 255
        }
        let components =
            hasAlpha
            ? [shift(24), shift(16), shift(8), shift(0)] : [shift(16), shift(8), shift(0), 1.0]
        return CGColor(
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: components.map { CGFloat($0) })
    }
}
