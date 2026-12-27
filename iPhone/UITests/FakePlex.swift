import Foundation
import Network
import UIKit

/// A local stand-in for plex.tv and a Plex server, living in the test runner.
/// It invents a small library and serves short generated tones: no real account,
/// no real server.
final class FakePlex: @unchecked Sendable {
    static let port: UInt16 = 32499
    static var base: String { "http://127.0.0.1:\(port)" }

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "fakeplex")
    private var pinPolls = 0

    struct Album { let id: Int; let artist: Int; let title: String; let genre: String; let year: Int; let songs: [String] }
    let artists = [1: "Lumen Quartet", 2: "Nadia Ferrand", 3: "The Paper Harbours"]
    let albums = [
        Album(id: 11, artist: 1, title: "Glass Rooms", genre: "Jazz", year: 2019,
              songs: ["First Light", "Corridor", "Blue Ceiling", "Stairwell"]),
        Album(id: 12, artist: 2, title: "Marées", genre: "Chanson", year: 2022,
              songs: ["Le quai", "Sel et vent", "La dernière marée"]),
        Album(id: 13, artist: 3, title: "Northern Letters", genre: "Folk", year: 2016,
              songs: ["Ink", "Harbour Town", "Return Address"]),
        Album(id: 14, artist: 3, title: "Small Weather", genre: "Folk", year: 2024,
              songs: ["Drizzle", "Clear Spell"]),
    ]

    func start() throws {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Self.port)!)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: self?.queue ?? .global())
            self?.read(connection, Data())
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    func stop() { listener?.cancel(); listener = nil }

    // MARK: HTTP

    private func read(_ c: NWConnection, _ buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
                self.answer(c, head)
                self.read(c, Data(buffer[end.upperBound...]))
            } else if done || error != nil {
                c.cancel()
            } else {
                self.read(c, buffer)
            }
        }
    }

    private func answer(_ c: NWConnection, _ head: String) {
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines[0].components(separatedBy: " ")
        guard parts.count >= 2, let url = URLComponents(string: parts[1]) else { return c.cancel() }
        let method = parts[0]
        let query = Dictionary((url.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        let range = lines.first { $0.lowercased().hasPrefix("range:") }
        let (status, type, body) = route(method, url.path, query)

        var headers = ["Content-Type: \(type)", "Accept-Ranges: bytes"]
        var payload = body
        var code = status
        if status == 200, let range, let spec = range.components(separatedBy: "bytes=").last {
            let bounds = spec.components(separatedBy: "-")
            let from = Int(bounds[0]) ?? 0
            let to = min(Int(bounds.count > 1 ? bounds[1] : "") ?? (body.count - 1), body.count - 1)
            if from <= to {
                payload = body.subdata(in: from..<(to + 1))
                headers.append("Content-Range: bytes \(from)-\(to)/\(body.count)")
                code = 206
            }
        }
        headers.append("Content-Length: \(payload.count)")
        var out = Data("HTTP/1.1 \(code) \(code < 300 ? "OK" : "Not Found")\r\n\(headers.joined(separator: "\r\n"))\r\n\r\n".utf8)
        if method != "HEAD" { out.append(payload) }
        c.send(content: out, completion: .contentProcessed { _ in })
    }

    private func json(_ object: Any, _ status: Int = 200) -> (Int, String, Data) {
        (status, "application/json", (try? JSONSerialization.data(withJSONObject: object)) ?? Data())
    }

    private func container(_ rows: [[String: Any]], key: String = "Metadata") -> (Int, String, Data) {
        json(["MediaContainer": [key: rows]])
    }

    // MARK: library

    private func artistRow(_ id: Int) -> [String: Any] {
        ["ratingKey": "\(id)", "title": artists[id]!, "type": "artist", "thumb": "/thumb/\(id)"]
    }

    private func albumRow(_ a: Album) -> [String: Any] {
        ["ratingKey": "\(a.id)", "title": a.title, "type": "album", "thumb": "/thumb/\(a.id)",
         "parentTitle": artists[a.artist]!, "parentRatingKey": "\(a.artist)", "year": a.year,
         "addedAt": 1_700_000_000 + a.id * 1000, "leafCount": a.songs.count, "Genre": [["tag": a.genre]]]
    }

    private func trackRows(_ a: Album) -> [[String: Any]] {
        a.songs.enumerated().map { i, title in
            let id = a.id * 100 + i + 1
            return ["ratingKey": "\(id)", "title": title, "type": "track", "index": i + 1, "duration": 45_000,
                    "parentTitle": a.title, "grandparentTitle": artists[a.artist]!,
                    "parentRatingKey": "\(a.id)", "grandparentRatingKey": "\(a.artist)",
                    "thumb": "/thumb/\(a.id)", "addedAt": 1_700_000_000 + a.id * 1000,
                    "Media": [["audioCodec": "pcm", "Part": [["key": "/library/parts/\(id)/file.wav", "container": "wav"]]]]]
        }
    }

    private var allTracks: [[String: Any]] { albums.flatMap(trackRows) }

    private func route(_ method: String, _ path: String, _ query: [String: String]) -> (Int, String, Data) {
        let p = path.split(separator: "/").map(String.init)
        if path == "/api/v2/pins", method == "POST" { pinPolls = 0; return json(["id": 1, "code": "TEST"], 201) }
        if path.hasPrefix("/api/v2/pins/") {
            pinPolls += 1
            return json(["id": 1, "code": "TEST", "authToken": pinPolls > 2 ? "test-token" : ""])
        }
        if path == "/auth" {
            return (200, "text/html", Data("<html><body><h1>Fake plex.tv</h1><p>Approving…</p></body></html>".utf8))
        }
        if path == "/api/v2/resources" {
            return json([["name": "Test server", "clientIdentifier": "fake", "provides": "server", "owned": true,
                          "accessToken": "test-token",
                          "connections": [["uri": Self.base, "address": "127.0.0.1", "port": Int(Self.port),
                                           "local": true, "relay": false]]]])
        }
        if path == "/identity" { return json(["MediaContainer": [:] as [String: Any]]) }
        if path == "/library/sections" {
            return container([["key": "1", "type": "artist", "title": "Music"]], key: "Directory")
        }
        if path == "/library/sections/1/all" {
            let rows: [[String: Any]]
            switch query["type"] {
            case "8": rows = artists.keys.sorted().map(artistRow)
            case "9": rows = albums.map(albumRow)
            default: rows = allTracks
            }
            return container(Array(rows.dropFirst(Int(query["X-Plex-Container-Start"] ?? "") ?? 0)))
        }
        if p.count == 4, p[0] == "library", p[1] == "metadata", let id = Int(p[2]) {
            if p[3] == "children" {
                if let album = albums.first(where: { $0.id == id }) { return container(trackRows(album)) }
                return container(albums.filter { $0.artist == id }.map(albumRow))
            }
            if p[3] == "related" { return json(["MediaContainer": ["Hub": [] as [Any]]]) }
            return container(artists.keys.sorted().filter { $0 != id }.map(artistRow))
        }
        if path == "/playlists", method == "GET" {
            return container([["ratingKey": "900", "title": "Sunday morning", "type": "playlist", "leafCount": 3]])
        }
        if path == "/playlists/900/items" { return container([allTracks[0], allTracks[4], allTracks[7]]) }
        if path.hasPrefix("/playlists") || path.hasPrefix("/:/") { return json([:] as [String: Any]) }
        if path == "/hubs/search" { return json(["MediaContainer": ["Hub": [] as [Any]]]) }
        if path == "/photo/:/transcode" { return (200, "image/png", cover(query["url"] ?? "")) }
        if p.count == 4, p[0] == "library", p[1] == "parts", let id = Int(p[2]) {
            return (200, "audio/wav", tone(220 + Double(id % 10) * 55))
        }
        return json([:] as [String: Any], 404)
    }

    // MARK: media

    private func cover(_ thumb: String) -> Data {
        let n = Int(thumb.split(separator: "/").last ?? "0") ?? 0
        let size = CGSize(width: 300, height: 300)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            let hue = CGFloat((n * 67) % 360) / 360
            UIColor(hue: hue, saturation: 0.55, brightness: 0.75, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(hue: hue, saturation: 0.7, brightness: 0.45, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 60, y: 60, width: 180, height: 180))
        }
    }

    /// 45 s of a quiet sine wave, 8 kHz mono WAV.
    private func tone(_ frequency: Double) -> Data {
        let rate = 8000, samples = rate * 45
        var d = Data(capacity: 44 + samples * 2)
        func le<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: "RIFF".utf8); le(UInt32(36 + samples * 2)); d.append(contentsOf: "WAVEfmt ".utf8)
        le(UInt32(16)); le(UInt16(1)); le(UInt16(1)); le(UInt32(rate)); le(UInt32(rate * 2)); le(UInt16(2)); le(UInt16(16))
        d.append(contentsOf: "data".utf8); le(UInt32(samples * 2))
        for i in 0..<samples { le(Int16(800 * sin(2 * .pi * frequency * Double(i) / Double(rate)))) }
        return d
    }
}
