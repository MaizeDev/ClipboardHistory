import XCTest
@testable import ClipboardHistory

@MainActor
final class SoftwareUpdateCheckerTests: XCTestCase {
    private func response(_ request: URLRequest, _ text: String, status: Int = 200) throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
        return (Data(text.utf8), response)
    }

    func testManualRequestAndNumericVersionComparison() async {
        let checker = SoftwareUpdateChecker(currentVersion: "1.9.9")
        XCTAssertEqual(checker.state, .idle)
        await checker.check { request in
            XCTAssertEqual(request.url?.absoluteString, "https://api.github.com/repos/MaizeDev/ClipboardHistory/releases/latest")
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.httpBody)
            XCTAssertEqual(checker.state, .checking)
            await checker.check { _ in
                XCTFail("Repeated clicks must not start another request")
                throw URLError(.cancelled)
            }
            return try self.response(request, #"{"tag_name":"v1.10.0","prerelease":false,"draft":false,"html_url":"https://example.com/"}"#)
        }
        XCTAssertEqual(checker.state, .available(version: "1.10.0", page: URL(string: "https://github.com/MaizeDev/ClipboardHistory/releases/tag/v1.10.0")!))
    }

    func testEquivalentAndNewerInstalledVersions() async {
        for installed in ["1.2", "1.2.0", "1.2.1", "2.0.0"] {
            let checker = SoftwareUpdateChecker(currentVersion: installed)
            await checker.check { request in
                try self.response(request, #"{"tag_name":"1.2.0","prerelease":false,"draft":false}"#)
            }
            XCTAssertEqual(checker.state, .upToDate)
        }
    }

    func testInvalidReleasesAndServiceErrorsCannotReportSuccess() async {
        let checker = SoftwareUpdateChecker(currentVersion: "1.2.0")
        for body in [
            "not JSON",
            #"{"tag_name":"v2.0.0","prerelease":true,"draft":false}"#,
            #"{"tag_name":"v2.0.0","prerelease":false,"draft":true}"#,
            #"{"tag_name":"v2..1","prerelease":false,"draft":false}"#,
            #"{"tag_name":"v2.0-beta","prerelease":false,"draft":false}"#
        ] {
            await checker.check { try self.response($0, body) }
            guard case .failed = checker.state else { return XCTFail(body) }
        }
        for status in [403, 404, 429, 503] {
            await checker.check { try self.response($0, "", status: status) }
            guard case .failed = checker.state else { return XCTFail("HTTP \(status)") }
        }
    }

    func testRetryAfterOfflineFailure() async {
        let checker = SoftwareUpdateChecker(currentVersion: "1.2.0")
        await checker.check { _ in throw URLError(.notConnectedToInternet) }
        guard case .failed = checker.state else { return XCTFail("Expected offline error") }
        await checker.check { request in
            try self.response(request, #"{"tag_name":"v1.2.1","prerelease":false,"draft":false}"#)
        }
        guard case .available("1.2.1", _) = checker.state else { return XCTFail("Expected patch update") }
    }
}
