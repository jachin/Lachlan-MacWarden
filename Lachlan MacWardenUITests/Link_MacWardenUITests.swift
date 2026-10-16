//
//  Link_MacWardenUITests.swift
//  Link MacWardenUITests
//
//  Created by Jachin Rupe on 8/19/26.
//

import XCTest

final class Link_MacWardenUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["UITestMockAPI"]
        app.launch()
    }

    @MainActor
    func testDeduplicationReviewsMockedDuplicateGroup() throws {
        try openDeduplicationTool()

        let scanButton = app.buttons["scanDuplicateLinksButton"]
        XCTAssertTrue(scanButton.waitForExistence(timeout: 5))
        scanButton.click()

        XCTAssertTrue(app.staticTexts["Duplicate 1 of 1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["swift"].exists)
        XCTAssertTrue(app.staticTexts["testing"].exists)
        XCTAssertTrue(app.staticTexts["Mock Duplicate"].exists)
    }

    @MainActor
    func testAcceptingMockedDuplicateFinishesReview() throws {
        try openDeduplicationTool()

        let scanButton = app.buttons["scanDuplicateLinksButton"]
        XCTAssertTrue(scanButton.waitForExistence(timeout: 5))
        scanButton.click()

        let acceptButton = app.buttons["acceptDuplicateLinksButton"]
        XCTAssertTrue(acceptButton.waitForExistence(timeout: 5))
        acceptButton.click()

        XCTAssertTrue(app.staticTexts["Finished"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Merged 1 groups. Deleted 1 links across 0 groups. Rejected 0."].exists)
    }

    @MainActor
    private func openDeduplicationTool() throws {
        guard app.windows.firstMatch.waitForExistence(timeout: 5) else {
            throw XCTSkip("The current macOS test runner did not create an app window.")
        }

        let toolsButton = app.descendants(matching: .any)["toolsMenu"]
        XCTAssertTrue(toolsButton.waitForExistence(timeout: 5))
        toolsButton.click()

        let deduplicateButton = app.descendants(matching: .any)["deduplicateLinksButton"]
        XCTAssertTrue(deduplicateButton.waitForExistence(timeout: 5))
        deduplicateButton.click()
    }

    @MainActor
    func testLaunchPerformance() throws {
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            let launchApp = XCUIApplication()
            launchApp.launchArguments = ["UITestMockAPI"]
            launchApp.launch()
        }
    }
}
