import Foundation

struct DistrictBoundaries: Decodable, Sendable {
    private let enclave: District
    private let districts: [District]

    static let bundled: Self? = {
        guard let url = RegionCatalog.resources.url(forResource: "district-boundaries", withExtension: "deflate"),
              let data = try? Data(contentsOf: url),
              let decoded = try? (data as NSData).decompressed(using: .zlib)
        else { return nil }
        return try? JSONDecoder().decode(Self.self, from: decoded as Data)
    }()

    func districtID(containing point: GeoPoint) -> String? {
        if enclave.contains(point) { return enclave.id }

        var match: String?
        for district in districts where district.contains(point) {
            guard match == nil else { return nil }
            match = district.id
        }
        return match
    }

    private struct District: Decodable, Sendable {
        let id: String
        let polygons: [Polygon]

        func contains(_ point: GeoPoint) -> Bool {
            polygons.contains { $0.contains(point) }
        }
    }

    private struct Polygon: Decodable, Sendable {
        let outer: Ring
        let holes: [Ring]

        init(from decoder: any Decoder) throws {
            var values = try decoder.unkeyedContainer()
            outer = try values.decode(Ring.self)
            var holes: [Ring] = []
            while !values.isAtEnd { holes.append(try values.decode(Ring.self)) }
            self.holes = holes
        }

        func contains(_ point: GeoPoint) -> Bool {
            outer.contains(point) && !holes.contains { $0.contains(point) }
        }
    }

    private struct Ring: Decodable, Sendable {
        let points: [GeoPoint]
        let latitudes: ClosedRange<Double>
        let longitudes: ClosedRange<Double>

        init(from decoder: any Decoder) throws {
            let points = try [GeoPoint](from: decoder)
            guard let first = points.first, points.count >= 4 else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid ring"))
            }
            var south = first.latitude
            var north = south
            var west = first.longitude
            var east = west
            for point in points.dropFirst() {
                south = min(south, point.latitude)
                north = max(north, point.latitude)
                west = min(west, point.longitude)
                east = max(east, point.longitude)
            }
            self.points = points
            latitudes = south...north
            longitudes = west...east
        }

        func contains(_ point: GeoPoint) -> Bool {
            guard latitudes.contains(point.latitude), longitudes.contains(point.longitude) else { return false }

            // A ray due east toggles membership at each crossing of the ring.
            var inside = false
            var previous = points[points.count - 1]
            for current in points {
                defer { previous = current }
                let latitudeDelta = current.latitude - previous.latitude
                let longitudeDelta = current.longitude - previous.longitude
                let cross = (point.longitude - previous.longitude) * latitudeDelta
                    - (point.latitude - previous.latitude) * longitudeDelta
                if abs(cross) < 1e-13,
                   (min(previous.latitude, current.latitude)...max(previous.latitude, current.latitude)).contains(point.latitude),
                   (min(previous.longitude, current.longitude)...max(previous.longitude, current.longitude)).contains(point.longitude) {
                    return true
                }
                if (previous.latitude > point.latitude) != (current.latitude > point.latitude) {
                    let crossing = previous.longitude + (point.latitude - previous.latitude) * longitudeDelta / latitudeDelta
                    if point.longitude < crossing { inside.toggle() }
                }
            }
            return inside
        }
    }
}

extension GeoPoint: Decodable {
    init(from decoder: any Decoder) throws {
        var values = try decoder.unkeyedContainer()
        let longitude = try values.decode(Double.self)
        let latitude = try values.decode(Double.self)
        self.init(latitude: latitude, longitude: longitude)
    }
}
