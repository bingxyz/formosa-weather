import Foundation
import Testing
@testable import FormosaWeather

struct EarthquakeReportTests {
    @Test func parsesSignificantAndLocalReportsExtractsShortLocationAndMaxIntensity() throws {
        let json = """
        {
          "records": {
            "Earthquake": [
              {
                "EarthquakeNo": 115084,
                "ReportImageURI": "https://scweb.cwa.gov.tw/webdata/OLDEQ/202612/2026123105411942084_H.png",
                "ShakemapImageURI": "https://scweb.cwa.gov.tw/webdata/drawTrace/plotContour/2026/2026084i.png",
                "Web": "https://scweb.cwa.gov.tw/zh-tw/earthquake/details/2026084",
                "EarthquakeInfo": {
                  "OriginTime": "2026-12-31T05:41:19+08:00",
                  "FocalDepth": 11.0,
                  "Epicenter": {
                    "Location": "宜蘭縣政府南南東方  38.3  公里 (位於宜蘭縣近海)"
                  },
                  "EarthquakeMagnitude": {
                    "MagnitudeValue": 4.2
                  }
                },
                "Intensity": {
                  "ShakingArea": [
                    { "AreaIntensity": "3級" },
                    { "AreaIntensity": "5弱" },
                    { "AreaIntensity": "4級" }
                  ]
                }
              }
            ]
          }
        }
        """

        let reports = try EarthquakeParser.parseReports(from: Data(json.utf8), kind: .significant)
        #expect(reports.count == 1)
        let first = try #require(reports.first)
        #expect(first.shortLocation == "宜蘭縣近海")
        #expect(first.magnitude == 4.2)
        #expect(first.depthKm == 11.0)
        #expect(first.maxIntensity == "5弱")
        #expect(first.maxIntensityRank == 5)
        #expect(first.formattedMaxIntensity == "5弱")
        #expect(first.reportImageURL?.absoluteString == "https://scweb.cwa.gov.tw/webdata/OLDEQ/202612/2026123105411942084_H.png")
        #expect(first.shakemapImageURL?.absoluteString == "https://scweb.cwa.gov.tw/webdata/drawTrace/plotContour/2026/2026084i.png")
        #expect(first.imageCandidateURLs.count == 2)
        #expect(first.webURL?.absoluteString == "https://scweb.cwa.gov.tw/zh-tw/earthquake/details/2026084")
    }

    @Test func generatesUniqueIDsForLocalEarthquakesSharingEarthquakeNoAndFiltersUntrustedURLs() throws {
        let json = """
        {
          "records": {
            "Earthquake": [
              {
                "EarthquakeNo": 116000,
                "ReportImageURI": "http://example.com/bad.png",
                "Web": "https://evil.example.com/report",
                "EarthquakeInfo": {
                  "OriginTime": "2027-01-02T04:49:31+08:00",
                  "FocalDepth": 28.4,
                  "Epicenter": {
                    "Location": "花蓮縣政府東北東方 90.7 公里 (位於臺灣東部海域)"
                  },
                  "EarthquakeMagnitude": {
                    "MagnitudeValue": 4.9
                  }
                },
                "Intensity": {
                  "ShakingArea": [
                    { "AreaIntensity": "2級" }
                  ]
                }
              },
              {
                "EarthquakeNo": 116000,
                "ReportImageURI": "https://scweb.cwa.gov.tw/webdata/OLDEQ/202701/second.png",
                "Web": "https://scweb.cwa.gov.tw/zh-tw/earthquake/details/second",
                "EarthquakeInfo": {
                  "OriginTime": "2027-01-01T18:10:00+08:00",
                  "FocalDepth": 15.2,
                  "Epicenter": {
                    "Location": "花蓮縣秀林鄉"
                  },
                  "EarthquakeMagnitude": {
                    "MagnitudeValue": 3.8
                  }
                },
                "Intensity": {
                  "ShakingArea": [
                    { "AreaIntensity": "4級" }
                  ]
                }
              }
            ]
          }
        }
        """

        let reports = try EarthquakeParser.parseReports(from: Data(json.utf8), kind: .local)
        #expect(reports.count == 2)
        #expect(reports[0].id != reports[1].id)
        #expect(reports[0].reportImageURL == nil)
        #expect(reports[0].webURL == nil)
        #expect(reports[0].formattedMaxIntensity == "2 級")
        #expect(reports[1].shortLocation == "花蓮縣秀林鄉")
        #expect(reports[1].formattedMaxIntensity == "4 級")
        #expect(reports[1].reportImageURL?.host == "scweb.cwa.gov.tw")
    }
}
