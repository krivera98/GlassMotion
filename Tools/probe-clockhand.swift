// Run on a Mac: swift Tools/probe-clockhand.swift
// Finds WidgetKit's clock-hand rotation modifier at runtime and works out the JSON
// it is decoded from, by reading DecodingError messages.
import Foundation
import SwiftUI
import WidgetKit

let name = "9WidgetKit24_ClockHandRotationEffectV"
guard let type = _typeByName(name) else { print("type not found"); exit(1) }
print("type:", type, "ViewModifier:", type is any ViewModifier.Type, "Decodable:", type is any Decodable.Type)
guard let decodable = type as? any Decodable.Type else { exit(1) }

func decode<T: Decodable>(_ t: T.Type, _ data: Data) throws -> Any { try JSONDecoder().decode(t, from: data) }
func encode<T: Encodable>(_ v: T) throws -> Data {
    let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]; return try e.encode(v)
}

func set(_ root: inout Any, _ path: [String], _ value: Any) {
    guard let first = path.first else { root = value; return }
    var dict = (root as? [String: Any]) ?? [:]
    var child: Any = dict[first] ?? [String: Any]()
    set(&child, Array(path.dropFirst()), value)
    dict[first] = child
    root = dict
}

func placeholder(for t: Any.Type) -> Any {
    let s = String(describing: t)
    if s.contains("Double") || s.contains("Float") || s.contains("CGFloat") { return 2.0 }
    if s.contains("Int") { return 2 }
    if s.contains("Bool") { return true }
    if s.contains("String") { return "America/New_York" }
    if s.contains("Array") { return [Any]() }
    return [String: Any]()
}

var json: Any = ["anchor": [0.5, 0.5]] as [String: Any]
var seen = Set<String>()
for attempt in 1...40 {
    let data = try JSONSerialization.data(withJSONObject: json)
    let text = String(data: data, encoding: .utf8)!
    print("try \(attempt):", text)
    if !seen.insert(text).inserted { print("  repeating; stop"); break }
    do {
        let value = try decode(decodable, data)
        print("DECODED"); dump(value)
        if let enc = value as? any Encodable { print("ENCODED:", String(data: try encode(enc), encoding: .utf8)!) }
        exit(0)
    } catch let DecodingError.keyNotFound(key, ctx) {
        print("  keyNotFound", key.stringValue, "at", ctx.codingPath.map(\.stringValue), ctx.debugDescription)
        set(&json, ctx.codingPath.map(\.stringValue) + [key.stringValue], [String: Any]())
    } catch let DecodingError.typeMismatch(t, ctx) {
        print("  typeMismatch", t, "at", ctx.codingPath.map(\.stringValue), ctx.debugDescription)
        set(&json, ctx.codingPath.map(\.stringValue), placeholder(for: t))
    } catch let DecodingError.valueNotFound(t, ctx) {
        print("  valueNotFound", t, "at", ctx.codingPath.map(\.stringValue))
        set(&json, ctx.codingPath.map(\.stringValue), placeholder(for: t))
    } catch let DecodingError.dataCorrupted(ctx) {
        print("  dataCorrupted at", ctx.codingPath.map(\.stringValue), ctx.debugDescription)
        // Probably an enum: try the case names we expect.
        let path = ctx.codingPath.map(\.stringValue)
        set(&json, path, ["custom": ["_0": 2.0]])
        if attempt > 30 { break }
    } catch {
        print("  other error:", error); break
    }
}
