import Foundation
import Testing
@testable import FormosaWeather

struct UpdateCheckerTests {
    @Test func comparesSemanticVersionsAcrossDigitsAndPrefixes() throws {
        let v010 = try #require(AppVersion("v0.1.0"))
        let v020 = try #require(AppVersion("0.2.0"))
        let v0100 = try #require(AppVersion("v0.10.0"))
        let v10 = try #require(AppVersion("v1.0"))
        let v100 = try #require(AppVersion("1.0.0"))

        #expect(v010 < v020)
        #expect(v020 < v0100)
        #expect(v0100 < v10)
        #expect(v10 == v100)
        #expect(AppVersion("invalid") == nil)
        #expect(AppVersion("") == nil)
    }

    @Test @MainActor func parsesValidGitHubReleaseAndRejectsDraftOrInvalidURL() throws {
        let validData = Data("""
        {
          "tag_name": "v0.2.0",
          "html_url": "https://github.com/bingxyz/formosa-weather/releases/tag/v0.2.0",
          "draft": false
        }
        """.utf8)
        let release = try #require(UpdateChecker.parseLatestRelease(validData))
        #expect(release.tagName == "v0.2.0")
        #expect(release.version == AppVersion("0.2.0"))
        #expect(release.url.absoluteString == "https://github.com/bingxyz/formosa-weather/releases/tag/v0.2.0")

        let draftData = Data("""
        {
          "tag_name": "v0.3.0",
          "html_url": "https://github.com/bingxyz/formosa-weather/releases/tag/v0.3.0",
          "draft": true
        }
        """.utf8)
        #expect(UpdateChecker.parseLatestRelease(draftData) == nil)

        let insecureData = Data("""
        {
          "tag_name": "v0.3.0",
          "html_url": "http://example.com/release",
          "draft": false
        }
        """.utf8)
        #expect(UpdateChecker.parseLatestRelease(insecureData) == nil)
    }

    @Test @MainActor func autoCheckPreferenceDefaultsToEnabledAndPersists() throws {
        let name = "formosa-weather-update-tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let checker = UpdateChecker(currentVersionString: "0.5.0", defaults: defaults)
        #expect(checker.automaticallyChecksForUpdates)

        checker.automaticallyChecksForUpdates = false
        checker.checkForUpdates(userInitiated: false)
        #expect(checker.status == .idle)
        #expect(checker.availableRelease == nil)

        let reopened = UpdateChecker(currentVersionString: "0.5.0", defaults: defaults)
        #expect(!reopened.automaticallyChecksForUpdates)
    }
}
