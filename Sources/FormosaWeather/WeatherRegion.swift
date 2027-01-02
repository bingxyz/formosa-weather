import Foundation

struct GeoPoint: Equatable, Sendable {
    let latitude: Double
    let longitude: Double
}

struct WeatherSelection: Equatable, Sendable {
    let region: WeatherRegion
    var location: GeoPoint? = nil
}

struct WeatherLocationPreference: Equatable {
    let region: WeatherRegion
    let restoresCurrentLocation: Bool

    private static let key = "weatherLocation"

    static func load(from defaults: UserDefaults) -> Self {
        if let stored = defaults.dictionary(forKey: key),
           let id = stored["district"] as? String,
           let region = RegionCatalog.region(id: id) {
            return Self(region: region, restoresCurrentLocation: stored["currentLocation"] as? Bool ?? false)
        }
        let manual = defaults.string(forKey: "selectedDistrict").flatMap(RegionCatalog.region(id:))
        return Self(region: manual ?? .daan, restoresCurrentLocation: false)
    }

    func save(to defaults: UserDefaults) {
        defaults.set(["district": region.id, "currentLocation": restoresCurrentLocation], forKey: Self.key)
    }
}

enum PinnedRegions {
    static let maximumCount = 6
    private static let key = "pinnedDistricts"

    static func load(from defaults: UserDefaults) -> [WeatherRegion] {
        guard let ids = defaults.stringArray(forKey: key) else { return [] }
        return normalized(ids.compactMap(RegionCatalog.region(id:)))
    }

    static func save(_ regions: [WeatherRegion], to defaults: UserDefaults) {
        defaults.set(normalized(regions).map(\.id), forKey: key)
    }

    private static func normalized(_ regions: [WeatherRegion]) -> [WeatherRegion] {
        var seen: Set<String> = []
        var result: [WeatherRegion] = []
        for region in regions where seen.insert(region.id).inserted {
            result.append(region)
            if result.count == maximumCount { break }
        }
        return result
    }
}

struct WeatherRegion: Equatable, Identifiable, Sendable {
    let id: String
    let county: String
    let district: String
    let latitude: Double
    let longitude: Double
    let dataset: String

    var name: String { county + district }
    var weeklyDataset: String {
        // The verified CWA county series pairs each three-day dataset with the one-week dataset two IDs later.
        guard let number = Int(dataset.suffix(3)) else { return dataset }
        return "F-D0047-" + String(format: "%03d", number + 2)
    }
    var referencePoint: GeoPoint { GeoPoint(latitude: latitude, longitude: longitude) }

    static let daan = WeatherRegion(
        id: "63000030", county: "臺北市", district: "大安區",
        latitude: 25.028247, longitude: 121.526401, dataset: "F-D0047-061"
    )
    static let maximumStationDistance = 15_000.0
}

struct WeatherCounty: Decodable, Identifiable, Sendable {
    let name: String
    let dataset: String
    let districts: [District]

    var id: String { dataset }

    func region(for district: District) -> WeatherRegion {
        WeatherRegion(
            id: district.id, county: name, district: district.name,
            latitude: district.latitude, longitude: district.longitude, dataset: dataset
        )
    }

    struct District: Decodable, Identifiable, Sendable {
        let id: String
        let name: String
        let latitude: Double
        let longitude: Double
    }
}

enum RegionCatalog {
    static let resources: Bundle = Bundle.main.url(
        forResource: "FormosaWeather_FormosaWeather", withExtension: "bundle"
    ).flatMap(Bundle.init(url:)) ?? .module

    static let counties: [WeatherCounty] = {
        guard let url = resources.url(forResource: "districts", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let counties = try? JSONDecoder().decode([WeatherCounty].self, from: data)
        else { return [] }
        return counties.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }()

    static func region(id: String) -> WeatherRegion? {
        for county in counties {
            if let district = county.districts.first(where: { $0.id == id }) {
                return county.region(for: district)
            }
        }
        return nil
    }
}
