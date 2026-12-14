import XCTest
@testable import UploaderCore

final class CoreTests: XCTestCase {
    private var teams: [Team] {
        var a = Team(key: "a")
        a.label = "Fenerbahçe"; a.colors = ["sarı", "lacivert"]; a.keywords = ["Fenerbahçe", "tarfin"]
        a.players = [Player(number: "31", name: "Shavon Shields", qid: "Q1", category: "Shavon Shields"), Player(number: "4", name: "Nicolò Melli", category: "Nicolò Melli")]
        var b = Team(key: "b")
        b.label = "Beşiktaş"; b.colors = ["siyah"]; b.keywords = ["Beşiktaş", "fuzul"]
        b.players = [Player(number: "41", name: "Ante Žižić", category: "Ante Žižić"), Player(number: "4", name: "Lonnie Walker IV", category: "Lonnie Walker")]
        return [a, b]
    }

    private func det(_ number: String, y: Double = 0.5, h: Double = 0.06, hits: Int = 2, _ colors: [String: Double]) -> NumberDetection {
        NumberDetection(number: number, box: NormalizedBox(x0: 0.4, y0: y, x1: 0.46, y1: y + h), hits: hits, heightRatio: h, colors: colors)
    }

    func testColorPicksTeamAndNumberPicksPlayer() {
        let a = PhotoAnalysis(width: 3000, height: 2000, numbers: [det("31", ["lacivert": 0.39, "sarı": 0.33, "beyaz": 0.2]), det("41", y: 0.2, ["siyah": 0.65, "beyaz": 0.28])], texts: [])
        XCTAssertEqual(Matcher.match(a, teams: teams).players.map(\.name).sorted(), ["Ante Žižić", "Shavon Shields"])
    }

    func testSameNumberOnBothTeamsIsSplitByColor() {
        let a = PhotoAnalysis(width: 3000, height: 2000, numbers: [det("4", ["siyah": 0.64, "beyaz": 0.32])], texts: [])
        XCTAssertEqual(Matcher.match(a, teams: teams).players.first?.name, "Lonnie Walker IV")
    }

    func testTinyAndUnknownNumbersAreDropped() {
        let a = PhotoAnalysis(width: 3000, height: 2000, numbers: [det("0", h: 0.0006, ["turuncu": 1]), det("50", ["siyah": 0.7])], texts: [])
        let r = Matcher.match(a, teams: teams)
        XCTAssertTrue(r.players.isEmpty)
        XCTAssertEqual(r.unresolved.map(\.number), ["50"])
    }

    func testJerseyTextDecidesWhenColorIsUnclear() {
        let a = PhotoAnalysis(width: 3000, height: 2000, numbers: [det("41", hits: 1, ["gri": 0.6, "siyah": 0.2])],
                              texts: [TextDetection(text: "BESIKTAS", box: NormalizedBox(x0: 0.38, y0: 0.42, x1: 0.5, y1: 0.47))])
        XCTAssertEqual(Matcher.match(a, teams: teams).players.first?.name, "Ante Žižić")
    }

    func testWeakSingleSightingWithoutJerseyTextIsIgnored() {
        let weak = PhotoAnalysis(width: 3000, height: 2000, numbers: [det("41", h: 0.09, hits: 1, ["siyah": 0.8])], texts: [])
        XCTAssertTrue(Matcher.match(weak, teams: teams).players.isEmpty)
        let withText = PhotoAnalysis(width: 3000, height: 2000, numbers: [det("41", h: 0.0204, hits: 1, ["siyah": 0.8])],
                                     texts: [TextDetection(text: "fuzul", box: NormalizedBox(x0: 0.39, y0: 0.53, x1: 0.47, y1: 0.55))])
        XCTAssertEqual(Matcher.match(withText, teams: teams).players.count, 1)
    }

    func testKeywordMatchingToleratesOCRErrors() {
        XCTAssertTrue(Matcher.keywordHit("BESKTAR", keywords: ["Beşiktaş"]))
        XCTAssertTrue(Matcher.keywordHit("TARfin", keywords: ["tarfin"]))
        XCTAssertFalse(Matcher.keywordHit("umbro", keywords: ["Beşiktaş", "fuzul"]))
    }

    func testTitleAndWikitext() {
        let players = [MatchedPlayer(team: "a", number: "31", name: "Shavon Shields")]
        let template = "{oyuncular} {numaralar} - {maç} ({sıra})"
        XCTAssertEqual(PageBuilder.title(template: template, players: players, matchTitle: "Beşiktaş vs Fenerbahçe 20261122", seq: 7, ext: "jpg"), "Shavon Shields 31 - Beşiktaş vs Fenerbahçe 20261122 (7).jpg")
        XCTAssertEqual(PageBuilder.title(template: template, players: [], matchTitle: "A vs B", seq: 2, ext: "jpg"), "A vs B (2).jpg")
        let w = PageBuilder.wikitext(descriptionTr: PageBuilder.describe(players, matchTitle: "maç", lang: "tr"), descriptionEn: "", date: "2026-11-22 20:28:30", author: "[[User:X|X]]", license: "cc-by-sa-4.0", categories: ["Shavon Shields", "Shavon Shields", "M"])
        XCTAssertTrue(w.contains("{{self|cc-by-sa-4.0}}"))
        XCTAssertEqual(w.components(separatedBy: "[[Category:").count - 1, 2)
        XCTAssertTrue(w.hasPrefix("=={{int:filedesc}}=="))
    }

    func testRosterParsing() {
        let text = "* 31 [[Shavon Shields|Shields]]\n* 10 [[Melih Mahmutoğlu|Mahmutoğlu]] '''(K)'''\n{{TBL oyuncu | num =  0 | nat = TUR| ilk = Shane | son = Larkin| pos = PG}}\n{{player2 | num = 7 | first = Ali | last = Veli | dab = basketball }}"
        let r = Wikidata.parseRoster(text)
        XCTAssertEqual(r.map(\.number), ["0", "7", "10", "31"])
        XCTAssertEqual(r.map(\.name), ["Shane Larkin", "Ali Veli", "Melih Mahmutoğlu", "Shavon Shields"])
        XCTAssertEqual(r[1].title, "Ali Veli (basketball)")
    }

    func testTilesAndColors() {
        let t = ImageAnalyzer.tiles(width: 3000, height: 2000, cols: 3, rows: 2)
        XCTAssertEqual(t.count, 7)
        XCTAssertTrue(t.allSatisfy { $0.minX >= 0 && $0.maxX <= 3000 && $0.maxY <= 2000 })
        XCTAssertEqual(JerseyColor.name(r: 250, g: 230, b: 20), "sarı")
        XCTAssertEqual(JerseyColor.name(r: 15, g: 30, b: 90), "lacivert")
        XCTAssertEqual(JerseyColor.name(r: 10, g: 10, b: 10), "siyah")
    }

    func testNoRepeatNgram() {
        XCTAssertEqual(FlorenceOCR.bannedTokens([5, 6, 7, 9, 5, 6]), [7])
        XCTAssertTrue(FlorenceOCR.bannedTokens([5, 6]).isEmpty)
    }

    func testProjectRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var p = Project()
        p.match.teams = teams
        p.sync(fileNames: ["a.jpg", "b.jpg"])
        p.photos["a.jpg"]?.manual = [ManualPlayer(team: "a", number: "31")]
        try p.save(folder: dir)
        let loaded = try Project.load(folder: dir)
        XCTAssertEqual(loaded.photos.count, 2)
        XCTAssertEqual(loaded.photos["a.jpg"]?.manual, [ManualPlayer(team: "a", number: "31")])
        XCTAssertEqual(loaded.match.teams.map(\.label), ["Fenerbahçe", "Beşiktaş"])
    }

    func testEnglishTemplateFields() {
        let players = [MatchedPlayer(team: "a", number: "31", name: "Shavon Shields")]
        XCTAssertEqual(PageBuilder.title(template: "{players} {numbers} - {match} ({n})", players: players, matchTitle: "A vs B", seq: 3, ext: "jpg"), "Shavon Shields 31 - A vs B (3).jpg")
    }

    func testOAuthRequestAndCallback() throws {
        // RFC 7636 ek B'deki örnek
        XCTAssertEqual(OAuth.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        let request = OAuth.makeRequest(clientID: "abc")
        let query = URLComponents(url: request.url, resolvingAgainstBaseURL: false)!.queryItems!
        XCTAssertEqual(query.first { $0.name == "redirect_uri" }?.value, "tr.tall.commonsdiversifieduploader://oauth/callback")
        XCTAssertEqual(query.first { $0.name == "code_challenge" }?.value, OAuth.challenge(for: request.verifier))
        XCTAssertEqual(query.first { $0.name == "code_challenge_method" }?.value, "S256")
        let ok = URL(string: "\(OAuth.redirectURI)?code=xyz&state=\(request.state)")!
        XCTAssertEqual(try OAuth.code(from: ok, expecting: request), "xyz")
        XCTAssertThrowsError(try OAuth.code(from: URL(string: "\(OAuth.redirectURI)?code=xyz&state=baska")!, expecting: request))
        XCTAssertThrowsError(try OAuth.code(from: URL(string: "\(OAuth.redirectURI)?error=access_denied&state=\(request.state)")!, expecting: request))
    }

    func testStoredCredentialsStayReadable() throws {
        let old = try JSONEncoder().encode(CommonsAuth.oauth2(token: "t"))
        XCTAssertEqual(try JSONDecoder().decode(CommonsAuth.self, from: old), .oauth2(token: "t"))
        let tokens = OAuthTokens(accessToken: "a", refreshToken: "r", expiresAt: Date(timeIntervalSince1970: 1_800_000_000))
        let data = try JSONEncoder().encode(CommonsAuth.oauth(clientID: "c", tokens: tokens))
        XCTAssertEqual(try JSONDecoder().decode(CommonsAuth.self, from: data), .oauth(clientID: "c", tokens: tokens))
        XCTAssertTrue(tokens.needsRefresh == (tokens.expiresAt.timeIntervalSinceNow < 300))
    }

    // MARK: Yükleme hazırlığı

    private func makePhoto(_ ext: String, type: String, gps: Bool) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cdu-test-\(UUID().uuidString).\(ext)")
        let ctx = CGContext(data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        ctx.setFillColor(CGColor(red: 1, green: 0.9, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 10, y: 10, width: 20, height: 20))
        var props: [CFString: Any] = [kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:11:20 19:30:00"]]
        if gps {
            props[kCGImagePropertyGPSDictionary] = [kCGImagePropertyGPSLatitude: 41.0431, kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitude: 29.0061, kCGImagePropertyGPSLongitudeRef: "E"]
        }
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
        CGImageDestinationAddImage(dest, ctx.makeImage()!, props as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    private func pixels(_ url: URL) -> Data? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        return image.dataProvider?.data as Data?
    }

    func testOriginalFileIsUploadedWhenNothingNeedsChanging() throws {
        let url = try makePhoto("jpg", type: "public.jpeg", gps: true)
        defer { try? FileManager.default.removeItem(at: url) }
        let meta = UploadPreparer.metadata(url)
        XCTAssertEqual(meta.date, "2026-11-20 19:30:00")
        XCTAssertEqual(meta.latitude ?? 0, 41.0431, accuracy: 0.0001)
        XCTAssertEqual(meta.longitude ?? 0, 29.0061, accuracy: 0.0001)
        let kept = try UploadPreparer.prepare(url, stripLocation: false)
        XCTAssertEqual(kept.url, url)
        XCTAssertFalse(kept.temporary)
        let plain = try makePhoto("jpg", type: "public.jpeg", gps: false)
        defer { try? FileManager.default.removeItem(at: plain) }
        XCTAssertFalse(try UploadPreparer.prepare(plain, stripLocation: true).temporary)
    }

    func testStrippingLocationKeepsPixelsAndDate() throws {
        let url = try makePhoto("jpg", type: "public.jpeg", gps: true)
        defer { try? FileManager.default.removeItem(at: url) }
        let out = try UploadPreparer.prepare(url, stripLocation: true)
        defer { try? FileManager.default.removeItem(at: out.url) }
        XCTAssertTrue(out.temporary)
        XCTAssertEqual(out.url.pathExtension, "jpg")
        let meta = UploadPreparer.metadata(out.url)
        XCTAssertFalse(meta.hasLocation)
        XCTAssertEqual(meta.date, "2026-11-20 19:30:00")
        XCTAssertEqual(pixels(out.url), pixels(url))
    }

    func testHeicIsConvertedToJpeg() throws {
        let url = try makePhoto("heic", type: "public.heic", gps: true)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(UploadPreparer.uploadExtension(for: "IMG_0001.HEIC"), "jpg")
        XCTAssertEqual(UploadPreparer.uploadExtension(for: "a.JPG"), "jpg")
        XCTAssertEqual(UploadPreparer.uploadExtension(for: "a.png"), "png")
        let kept = try UploadPreparer.prepare(url, stripLocation: false)
        defer { try? FileManager.default.removeItem(at: kept.url) }
        XCTAssertEqual(kept.url.pathExtension, "jpg")
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(kept.url as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetType(src) as String?, "public.jpeg")
        XCTAssertTrue(UploadPreparer.metadata(kept.url).hasLocation)
        XCTAssertEqual(UploadPreparer.metadata(kept.url).date, "2026-11-20 19:30:00")
        let stripped = try UploadPreparer.prepare(url, stripLocation: true)
        defer { try? FileManager.default.removeItem(at: stripped.url) }
        XCTAssertFalse(UploadPreparer.metadata(stripped.url).hasLocation)
    }

    func testStructuredDataDescribesTheFile() throws {
        let claims = StructuredData.depicts(["Q42", "bad"]) + StructuredData.fileFacts(date: "2026-11-20 19:30:00", latitude: 41.0431, longitude: 29.0061, username: "Example User", license: "cc-zero")
        func snak(_ c: [String: Any]) -> [String: Any] { c["mainsnak"] as! [String: Any] }
        XCTAssertEqual(claims.map { snak($0)["property"] as! String }, ["P180", "P571", "P1259", "P7482", "P170", "P6216", "P275"])
        let time = (snak(claims[1])["datavalue"] as! [String: Any])["value"] as! [String: Any]
        XCTAssertEqual(time["time"] as? String, "+2026-11-20T00:00:00Z")
        XCTAssertEqual(time["precision"] as? Int, 11)
        XCTAssertEqual(snak(claims[4])["snaktype"] as? String, "somevalue")
        let quals = claims[4]["qualifiers"] as! [String: [[String: Any]]]
        XCTAssertEqual((quals["P2699"]![0]["datavalue"] as! [String: Any])["value"] as? String, "https://commons.wikimedia.org/wiki/User:Example_User")
        XCTAssertEqual(((snak(claims[5])["datavalue"] as! [String: Any])["value"] as! [String: Any])["id"] as? String, "Q88088423")
        XCTAssertNoThrow(try JSONSerialization.data(withJSONObject: claims))
        // Konum çıkarıldıysa ve tarih yoksa yalnızca kaynak, yaratıcı ve lisans kalır.
        let bare = StructuredData.fileFacts(date: nil, latitude: nil, longitude: nil, username: "A", license: "cc-by-4.0")
        XCTAssertEqual(bare.map { snak($0)["property"] as! String }, ["P7482", "P170", "P6216", "P275"])
    }

    func testOldProjectFilesStillLoad() throws {
        let json = #"{"match":{"title":"A vs B","category":"","createCategory":false,"extraCategories":[],"author":"","license":"cc-by-sa-4.0","titleTemplate":"{n}","teams":[]},"photos":{"a.jpg":{"include":true}}}"#
        let p = try JSONDecoder().decode(Project.self, from: Data(json.utf8))
        XCTAssertNil(p.match.stripLocation)
        XCTAssertNil(p.photos["a.jpg"]?.pending)
        XCTAssertTrue(Project.imageFiles(in: FileManager.default.temporaryDirectory).allSatisfy { !$0.hasPrefix(".") })
    }

    func testLocationTemplateAndResumeRules() {
        let w = PageBuilder.wikitext(descriptionTr: "", descriptionEn: "x", date: nil, author: "a", license: "cc-zero", categories: ["C"], latitude: 41.0431, longitude: 29.0061)
        XCTAssertTrue(w.contains("}}\n{{Location|41.043100|29.006100}}\n\n=={{int:license-header}}=="))
        XCTAssertFalse(PageBuilder.wikitext(descriptionTr: "", descriptionEn: "x", date: nil, author: "a", license: "cc-zero", categories: ["C"]).contains("Location"))
        let partial = PendingUpload(fileKey: "k", offset: 4, size: 10, original: true, stripLocation: false)
        XCTAssertTrue(partial.resumable(original: true, size: 10, stripLocation: false))
        XCTAssertFalse(partial.resumable(original: true, size: 11, stripLocation: false))
        XCTAssertFalse(partial.resumable(original: false, size: 10, stripLocation: false))
        XCTAssertFalse(partial.resumable(original: true, size: 10, stripLocation: true))
        let done = PendingUpload(fileKey: "k", offset: 10, size: 10, original: false, stripLocation: true)
        XCTAssertTrue(done.resumable(original: false, size: 99, stripLocation: true))
        XCTAssertFalse(done.resumable(original: false, size: 99, stripLocation: false))
    }
}
