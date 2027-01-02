import CoreGraphics
import Foundation
import Testing
@testable import FormosaWeather

struct RadarEchoTests {
    @Test func parsesLocalAndWideRadarMetadataAndMapsCoordinates() throws {
        let json = """
        {
          "cwaopendata": {
            "dataid": "O-A0058-003",
            "dataset": {
              "datasetInfo": {
                "parameterSet": {
                  "LongitudeRange": "118.0-124.0",
                  "LatitudeRange": "20.5-26.5",
                  "ImageDimension": "3600x3600"
                }
              },
              "resource": {
                "resourceDesc": "雷達整合回波圖-臺灣(鄰近地區)_無地形",
                "mimeType": "image/png",
                "ProductURL": "https://cwaopendata.s3.ap-northeast-1.amazonaws.com/Observation/O-A0058-003.png"
              },
              "DateTime": "2027-01-02T17:10:00+08:00"
            }
          }
        }
        """

        let metadata = try RadarEchoParser.parseMetadata(from: Data(json.utf8), scope: .local)
        #expect(metadata.scope == .local)
        #expect(metadata.imageURL.absoluteString == "https://cwaopendata.s3.ap-northeast-1.amazonaws.com/Observation/O-A0058-003.png")
        #expect(metadata.bounds == RadarBounds(minLatitude: 20.5, maxLatitude: 26.5, minLongitude: 118.0, maxLongitude: 124.0))

        let daan = try #require(metadata.bounds.normalizedPoint(for: WeatherRegion.daan.referencePoint))
        #expect(abs(daan.x - (121.526401 - 118.0) / 6.0) < 0.0001)
        #expect(abs(daan.y - (26.5 - 25.028247) / 6.0) < 0.0001)

        // Out-of-bounds point (Tokyo) must return nil.
        #expect(metadata.bounds.normalizedPoint(for: GeoPoint(latitude: 35.68, longitude: 139.77)) == nil)
    }

    @Test func rejectsUntrustedOrNonHTTPSProductURL() {
        let untrusted = """
        {
          "cwaopendata": {
            "dataset": {
              "resource": {
                "ProductURL": "http://example.com/radar.png"
              },
              "DateTime": "2027-01-02T17:10:00+08:00"
            }
          }
        }
        """
        #expect(throws: WeatherError.invalidResponse) {
            try RadarEchoParser.parseMetadata(from: Data(untrusted.utf8), scope: .local)
        }
    }
}
