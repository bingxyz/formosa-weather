import Foundation
import Testing
@testable import FormosaWeather

struct WeatherAdvisoryTests {
    private let now = Date(timeIntervalSince1970: 1_798_866_000) // 2027-01-02 13:00 +08:00

    @Test func parsesActiveAdvisoriesMatchingCountyAndFiltersExpiredOrUnrelated() throws {
        let payload: [String: Any] = [
            "success": "true",
            "records": [
                "record": [
                    [
                        "datasetInfo": [
                            "datasetDescription": "低溫特報",
                            "issueTime": "2027-01-02 10:30:00",
                            "validTime": [
                                "startTime": "2027-01-02 10:30:00",
                                "endTime": "2027-01-03 06:00:00"
                            ]
                        ],
                        "contents": [
                            "content": [
                                "contentLanguage": "zh-TW",
                                "contentText": "強烈大陸冷氣團影響，各地氣溫明顯偏低。\n\n請注意保暖。"
                            ]
                        ],
                        "hazardConditions": [
                            "hazards": [
                                "hazard": [
                                    [
                                        "info": [
                                            "phenomena": "低溫",
                                            "significance": "特報",
                                            "affectedAreas": [
                                                "location": [
                                                    ["locationName": "新北市"],
                                                    ["locationName": "台北市"]
                                                ]
                                            ]
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ],
                    [
                        "datasetInfo": [
                            "datasetDescription": "豪雨特報",
                            "issueTime": "2027-01-02T11:00:00+08:00",
                            "validTime": [
                                "startTime": "2027-01-02T11:00:00+08:00",
                                "endTime": "2027-01-02T23:00:00+08:00"
                            ]
                        ],
                        "contents": [
                            "content": [
                                [
                                    "contentLanguage": "zh-TW",
                                    "contentText": "基隆北海岸及臺北市山區有局部大雨或豪雨發生的機率。"
                                ]
                            ]
                        ],
                        "hazardConditions": [
                            "hazards": [
                                [
                                    "info": [
                                        "phenomena": "豪雨",
                                        "significance": "特報",
                                        "affectedAreas": [
                                            "location": [
                                                ["locationName": "基隆北海岸"],
                                                ["locationName": "臺北市山區"]
                                            ]
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ],
                    [
                        "datasetInfo": [
                            "datasetDescription": "濃霧特報",
                            "issueTime": "2027-01-02 05:00:00",
                            "validTime": [
                                "startTime": "2027-01-02 05:00:00",
                                "endTime": "2027-01-02 09:00:00"
                            ]
                        ],
                        "hazardConditions": [
                            "hazards": [
                                [
                                    "info": [
                                        "phenomena": "濃霧",
                                        "significance": "特報",
                                        "affectedAreas": [
                                            "location": [["locationName": "臺北市"]]
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]

        let data = try JSONSerialization.data(withJSONObject: payload)

        let taipei = try CWAClient.parseAdvisories(data, county: "臺北市", now: now)
        #expect(taipei.count == 2)
        #expect(taipei[0].title == "豪雨特報")
        #expect(taipei[0].severity == .warning)
        #expect(taipei[1].title == "低溫特報")
        #expect(taipei[1].content == "強烈大陸冷氣團影響，各地氣溫明顯偏低。\n請注意保暖。")

        let keelung = try CWAClient.parseAdvisories(data, county: "基隆市", now: now)
        #expect(keelung.map(\.title) == ["豪雨特報"])

        let kaohsiung = try CWAClient.parseAdvisories(data, county: "高雄市", now: now)
        #expect(kaohsiung.isEmpty)
    }

    @Test func handlesEmptyRecordsCleanly() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "success": "true",
            "records": ["record": []]
        ])
        let advisories = try CWAClient.parseAdvisories(data, county: "臺北市", now: now)
        #expect(advisories.isEmpty)
    }

    @Test func detectsCountySpecificAlertLampFromHazardsOrContent() throws {
        let payload: [String: Any] = [
            "success": "true",
            "records": [
                "record": [
                    [
                        "datasetInfo": [
                            "datasetDescription": "陸上強風特報",
                            "issueTime": "2027-01-02 10:30:00",
                            "validTime": [
                                "startTime": "2027-01-02 10:30:00",
                                "endTime": "2027-01-03 06:00:00"
                            ]
                        ],
                        "contents": [
                            "content": [
                                "contentLanguage": "zh-TW",
                                "contentText": "橙色燈號：澎湖縣\n黃色燈號：雲林縣、彰化縣"
                            ]
                        ],
                        "hazardConditions": [
                            "hazards": [
                                [
                                    "info": [
                                        "phenomena": "強風",
                                        "significance": "特報",
                                        "affectedAreas": [
                                            "location": [
                                                ["locationName": "澎湖縣"],
                                                ["locationName": "雲林縣"]
                                            ]
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]

        let data = try JSONSerialization.data(withJSONObject: payload)
        let penghu = try CWAClient.parseAdvisories(data, county: "澎湖縣", now: now)
        #expect(penghu.first?.lamp == .orange)

        let yunlin = try CWAClient.parseAdvisories(data, county: "雲林縣", now: now)
        #expect(yunlin.first?.lamp == .yellow)
    }
}
