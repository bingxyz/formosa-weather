import Foundation
import Testing
@testable import FormosaWeather

struct RegionCatalogTests {
    @Test func bundlesEveryForecastDistrictWithAUniqueIdentifier() throws {
        let counties = RegionCatalog.counties
        let regions = counties.flatMap { county in county.districts.map(county.region(for:)) }
        #expect(counties.count == 22)
        #expect(regions.count == 368)
        #expect(Set(regions.map(\.id)).count == 368)
        #expect(RegionCatalog.region(id: WeatherRegion.daan.id) == .daan)
        #expect(RegionCatalog.region(id: "65000010")?.dataset == "F-D0047-069")
        #expect(regions.contains { $0.name == "臺中市大安區" && $0.id != WeatherRegion.daan.id })
        #expect(RegionCatalog.region(id: "unknown") == nil)
    }

    @Test func observationMatchingUsesTheSelectedRegionsCoordinates() throws {
        let region = try #require(RegionCatalog.region(id: "65000010"))
        let timestamp = "2027-01-01T14:30:00+08:00"
        let now = try #require(ISO8601DateFormatter().date(from: timestamp))
        let geocodedStations = [region, .daan].map { candidate in
            [
                "StationId": candidate.id, "StationName": candidate.district,
                "ObsTime": ["DateTime": timestamp],
                "GeoInfo": ["Coordinates": [[
                    "CoordinateName": "WGS84", "StationLatitude": candidate.latitude, "StationLongitude": candidate.longitude
                ]]],
                "WeatherElement": ["AirTemperature": "14"]
            ] as [String: Any]
        }
        let data = try JSONSerialization.data(withJSONObject: [
            "success": "true", "records": ["Station": geocodedStations]
        ])
        #expect(try CWAClient.parse(data, dataset: .tenMinute, now: now, region: region).stationID == region.id)
        #expect(try CWAClient.parse(data, dataset: .tenMinute, now: now, region: .daan).stationID == WeatherRegion.daan.id)
    }
}
