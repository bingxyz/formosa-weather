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

        let metadata = try RadarEchoParser.parseMetadata(from: Data(json.utf8), option: .radarLocal)
        #expect(metadata.option == .radarLocal)
        #expect(metadata.imageURL.absoluteString == "https://cwaopendata.s3.ap-northeast-1.amazonaws.com/Observation/O-A0058-003.png")
        let bounds = try #require(metadata.bounds)
        #expect(bounds == RadarBounds(minLatitude: 20.5, maxLatitude: 26.5, minLongitude: 118.0, maxLongitude: 124.0))

        let daan = try #require(bounds.normalizedPoint(for: WeatherRegion.daan.referencePoint))
        #expect(abs(daan.x - (121.526401 - 118.0) / 6.0) < 0.0001)
        #expect(abs(daan.y - (26.5 - 25.028247) / 6.0) < 0.0001)

        // Out-of-bounds point (Tokyo) must return nil.
        #expect(bounds.normalizedPoint(for: GeoPoint(latitude: 35.68, longitude: 139.77)) == nil)
    }

    @Test func parsesRainfallAndSatelliteMetadataSchemas() throws {
        let rainfallJSON = """
        {
          "cwaopendata": {
            "dataid": "O-A0040-002",
            "dataset": {
              "GeoInfo": {
                "LongitudeRange": "119.188-123.588",
                "LatitudeRange": "21.523-25.938"
              },
              "ObsTime": {
                "DateTime": "2027-01-02T17:30:00+08:00"
              },
              "Resource": {
                "ProductURL": "https://cwaopendata.s3.ap-northeast-1.amazonaws.com/Observation/O-A0040-002.jpg"
              }
            }
          }
        }
        """
        let rainfall = try RadarEchoParser.parseMetadata(from: Data(rainfallJSON.utf8), option: .rainfallFine)
        #expect(rainfall.option == .rainfallFine)
        #expect(rainfall.imageURL.absoluteString.hasSuffix("O-A0040-002.jpg"))
        #expect(!rainfall.option.supportsLocationMarker)

        let satelliteJSON = """
        {
          "cwaopendata": {
            "dataid": "O-B0028-003",
            "dataset": {
              "GeoInfo": {
                "LongitudeRange": "115.9768-126.0230",
                "LatitudeRange": "-10.0-28.299"
              },
              "ObsTime": {
                "Datetime": "2027-01-02T17:40:00+08:00"
              },
              "Resource": {
                "ProductURL": "https://cwaopendata.s3.ap-northeast-1.amazonaws.com/Observation/O-B0028-003.jpg"
              }
            }
          }
        }
        """
        let satellite = try RadarEchoParser.parseMetadata(from: Data(satelliteJSON.utf8), option: .satelliteTaiwan)
        #expect(satellite.option == .satelliteTaiwan)
        #expect(satellite.imageURL.absoluteString.hasSuffix("O-B0028-003.jpg"))
        #expect(satellite.bounds?.minLatitude == -10.0)
        #expect(satellite.bounds?.maxLatitude == 28.299)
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
            try RadarEchoParser.parseMetadata(from: Data(untrusted.utf8), option: .radarLocal)
        }
    }
}
