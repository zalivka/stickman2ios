import CoreGraphics
import Foundation

enum XMLWrite {
    static let header = "<?xml version='1.0' encoding='UTF-8' standalone='yes' ?>\n"

    static func attr(_ name: String, _ value: String) -> String {
        " \(name)=\"\(escape(value))\""
    }

    static func rotationLimits(_ limits: RotationLimits?) -> String {
        var xml = ""
        if let minimum = limits?.minimum { xml += attr("minRotation", String(Double(minimum))) }
        if let maximum = limits?.maximum { xml += attr("maxRotation", String(Double(maximum))) }
        return xml
    }

    static func escape(_ value: String) -> String {
        var out = ""
        out.reserveCapacity(value.count)
        for ch in value {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            default: out.append(ch)
            }
        }
        return out
    }

    static func float(_ value: CGFloat) -> String {
        let f = Float(value)
        if f.isFinite, f.rounded(.towardZero) == f, abs(f) < 1_000_000 {
            return String(Int(f))
        }
        return String(f)
    }

    static func versionCode() -> String {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String, !value.isEmpty else {
            // Info.plist: a failure here ships broken, fires on first debug run
            fatalError("XMLWrite missing CFBundleVersion")
        }
        return value
    }

    static func data(_ xml: String) throws -> Data {
        guard let data = xml.data(using: .utf8) else {
            throw SceneLoadError(message: "XMLWrite could not encode \(xml.count) characters as UTF-8")
        }
        return data
    }
}
