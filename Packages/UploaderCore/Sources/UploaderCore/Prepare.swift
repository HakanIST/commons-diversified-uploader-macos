import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Dosyadan okunan, yüklemede kullanılan bilgiler.
public struct PhotoMetadata: Equatable, Sendable {
    public var date: String?
    public var latitude: Double?
    public var longitude: Double?
    public var hasLocation: Bool { latitude != nil && longitude != nil }
}

/// Yüklenecek dosyayı hazırlar: Commons'ın kabul etmediği HEIC/HEIF dosyalarını JPEG'e çevirir,
/// istenirse konum (GPS) bilgisini çıkarır. Değişiklik gerekmiyorsa özgün dosya aynen yüklenir.
public enum UploadPreparer {
    public static let convertedExtensions: Set<String> = ["heic", "heif"]

    /// Commons'a gidecek dosya uzantısı.
    public static func uploadExtension(for name: String) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        return convertedExtensions.contains(ext) ? "jpg" : ext
    }

    public static func metadata(_ url: URL) -> PhotoMetadata {
        var out = PhotoMetadata(date: ImageLoader.captureDate(url))
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
              let lat = gps[kCGImagePropertyGPSLatitude] as? Double, let lon = gps[kCGImagePropertyGPSLongitude] as? Double else { return out }
        out.latitude = (gps[kCGImagePropertyGPSLatitudeRef] as? String) == "S" ? -lat : lat
        out.longitude = (gps[kCGImagePropertyGPSLongitudeRef] as? String) == "W" ? -lon : lon
        return out
    }

    public struct Prepared: Sendable {
        public var url: URL
        /// Geçici kopya; yükleme bitince silinmelidir.
        public var temporary: Bool
    }

    public static func prepare(_ url: URL, stripLocation: Bool, tempDirectory: URL = FileManager.default.temporaryDirectory) throws -> Prepared {
        let convert = convertedExtensions.contains(url.pathExtension.lowercased())
        let strip = stripLocation && metadata(url).hasLocation
        guard convert || strip else { return Prepared(url: url, temporary: false) }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let sourceType = CGImageSourceGetType(src) else {
            throw HTTP.Failure(message: L("Görüntü açılamadı: \(url.lastPathComponent)"))
        }
        let type = convert ? UTType.jpeg.identifier as CFString : sourceType
        let out = tempDirectory.appendingPathComponent("cdu-\(UUID().uuidString).\(convert ? "jpg" : url.pathExtension)")
        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, type, 1, nil) else {
            throw HTTP.Failure(message: L("Görüntü açılamadı: \(url.lastPathComponent)"))
        }
        var ok = false
        if convert {
            var options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.95]
            if strip { options[kCGImageMetadataShouldExcludeGPS] = true }
            CGImageDestinationAddImageFromSource(dest, src, 0, options as CFDictionary)
            ok = CGImageDestinationFinalize(dest)
        } else {
            // Görüntü verisi yeniden sıkıştırılmadan, yalnızca üst veri değiştirilerek kopyalanır.
            let options: [CFString: Any] = [kCGImageDestinationMetadata: CGImageMetadataCreateMutable(), kCGImageDestinationMergeMetadata: true, kCGImageMetadataShouldExcludeGPS: true]
            ok = CGImageDestinationCopyImageSource(dest, src, options as CFDictionary, nil)
        }
        guard ok, !(strip && metadata(out).hasLocation) else {
            try? FileManager.default.removeItem(at: out)
            throw HTTP.Failure(message: L("Dosya yükleme için hazırlanamadı: \(url.lastPathComponent)"))
        }
        return Prepared(url: out, temporary: true)
    }
}

/// Commons'ta dosyaya eklenen yapılandırılmış veri (Wikibase "claims").
public enum StructuredData {
    static let licenses: [String: (license: String, status: String)] = [
        "cc-by-sa-4.0": ("Q18199165", "Q50423863"),
        "cc-by-4.0": ("Q20007257", "Q50423863"),
        "cc-zero": ("Q6938433", "Q88088423"),
    ]

    private static func item(_ property: String, _ qid: String) -> [String: Any]? {
        guard qid.hasPrefix("Q"), let n = Int(qid.dropFirst()) else { return nil }
        return ["snaktype": "value", "property": property, "datavalue": ["type": "wikibase-entityid", "value": ["entity-type": "item", "numeric-id": n, "id": qid]]]
    }

    private static func string(_ property: String, _ value: String) -> [String: Any] {
        ["snaktype": "value", "property": property, "datavalue": ["type": "string", "value": value]]
    }

    private static func statement(_ snak: [String: Any], qualifiers: [String: [[String: Any]]] = [:]) -> [String: Any] {
        var s: [String: Any] = ["type": "statement", "rank": "normal", "mainsnak": snak]
        if !qualifiers.isEmpty { s["qualifiers"] = qualifiers; s["qualifiers-order"] = qualifiers.keys.sorted() }
        return s
    }

    /// Görünen kişiler (P180).
    public static func depicts(_ qids: [String]) -> [[String: Any]] {
        qids.compactMap { item("P180", $0) }.map { statement($0) }
    }

    /// Dosyanın kendisine ait veriler: çekim günü (P571), çekim konumu (P1259), yükleyenin kendi çalışması (P7482),
    /// yaratıcı (P170, Wikimedia kullanıcı adıyla), telif durumu (P6216) ve lisans (P275).
    public static func fileFacts(date: String?, latitude: Double?, longitude: Double?, username: String?, license: String) -> [[String: Any]] {
        var out: [[String: Any]] = []
        if let day = date?.prefix(10), day.range(of: "^\\d{4}-\\d{2}-\\d{2}$", options: .regularExpression) != nil, !day.hasPrefix("0000") {
            out.append(statement(["snaktype": "value", "property": "P571", "datavalue": ["type": "time", "value": [
                "time": "+\(day)T00:00:00Z", "timezone": 0, "before": 0, "after": 0, "precision": 11, "calendarmodel": "http://www.wikidata.org/entity/Q1985727",
            ] as [String: Any]]]))
        }
        if let latitude, let longitude, abs(latitude) <= 90, abs(longitude) <= 180 {
            out.append(statement(["snaktype": "value", "property": "P1259", "datavalue": ["type": "globecoordinate", "value": [
                "latitude": latitude, "longitude": longitude, "precision": 0.00001, "globe": "http://www.wikidata.org/entity/Q2",
            ] as [String: Any]]]))
        }
        if let source = item("P7482", "Q66458942") { out.append(statement(source)) }
        if let username, !username.isEmpty {
            let page = "https://commons.wikimedia.org/wiki/User:" + (username.replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? username)
            out.append(statement(["snaktype": "somevalue", "property": "P170"], qualifiers: [
                "P2093": [string("P2093", username)], "P4174": [string("P4174", username)], "P2699": [string("P2699", page)],
            ]))
        }
        if let l = licenses[license], let status = item("P6216", l.status), let lic = item("P275", l.license) {
            out.append(statement(status)); out.append(statement(lic))
        }
        return out
    }
}
