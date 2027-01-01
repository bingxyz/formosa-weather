import Foundation
import Testing
@testable import FormosaWeather

struct DistrictBoundariesTests {
    @Test func mapsPublicReferencePointsIncludingOffshoreDistricts() throws {
        let boundaries = try #require(DistrictBoundaries.bundled)
        for id in ["63000030", "10014020", "10016010", "09007010", "09020010"] {
            let region = try #require(RegionCatalog.region(id: id))
            #expect(boundaries.districtID(containing: region.referencePoint) == id)
        }
        // Public representative point within the NLSC's separate Sanhe enclave polygon.
        let sanhe = GeoPoint(latitude: 22.669400, longitude: 120.689920)
        #expect(boundaries.districtID(containing: sanhe) == "10013280")
    }

    @Test func refusesToGuessADistrictForTheOpenSeaOrAnOverseasCity() throws {
        let boundaries = try #require(DistrictBoundaries.bundled)
        #expect(boundaries.districtID(containing: GeoPoint(latitude: 24, longitude: 122)) == nil)
        #expect(boundaries.districtID(containing: GeoPoint(latitude: 35.68, longitude: 139.69)) == nil)
    }

    @Test func supportsHolesAndReturnsNoDistrictOnASharedBoundary() throws {
        let data = Data("""
        {"enclave":{"id":"enclave","polygons":[]},"districts":[
          {"id":"west","polygons":[[[[0,0],[1,0],[1,2],[0,2],[0,0]],[[0.2,0.2],[0.4,0.2],[0.4,0.4],[0.2,0.4],[0.2,0.2]]]]},
          {"id":"east","polygons":[[[[1,0],[2,0],[2,2],[1,2],[1,0]]]]}
        ]}
        """.utf8)
        let boundaries = try JSONDecoder().decode(DistrictBoundaries.self, from: data)
        #expect(boundaries.districtID(containing: GeoPoint(latitude: 0.3, longitude: 0.3)) == nil)
        #expect(boundaries.districtID(containing: GeoPoint(latitude: 1, longitude: 1)) == nil)
        #expect(boundaries.districtID(containing: GeoPoint(latitude: 1, longitude: 1.1)) == "east")
    }

    @Test func choosesTheStationClosestToTheFixInsteadOfTheDistrictOffice() throws {
        let timestamp = "2027-01-01T14:30:00+08:00"
        let date = try #require(ISO8601DateFormatter().date(from: timestamp))
        let data = Data("""
        {"success":"true","records":{"Station":[
          {"StationId":"office","StationName":"代表點附近","ObsTime":{"DateTime":"\(timestamp)"},
           "GeoInfo":{"Coordinates":[{"CoordinateName":"WGS84","StationLatitude":25.028247,"StationLongitude":121.526401}]},
           "WeatherElement":{"AirTemperature":"14"}},
          {"StationId":"fix","StationName":"目前位置附近","ObsTime":{"DateTime":"\(timestamp)"},
           "GeoInfo":{"Coordinates":[{"CoordinateName":"WGS84","StationLatitude":25.023,"StationLongitude":121.545}]},
           "WeatherElement":{"AirTemperature":"13"}}
        ]}}
        """.utf8)
        let point = GeoPoint(latitude: 25.023, longitude: 121.545)
        #expect(try CWAClient.parse(data, dataset: .tenMinute, now: date, origin: point).stationID == "fix")
        #expect(try CWAClient.parse(data, dataset: .tenMinute, now: date).stationID == "office")
    }
}
