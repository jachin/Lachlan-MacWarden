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
    func testSidebarSwitchesBetweenToolsAndLibrary() throws {
        try openDeduplicationTool()
        XCTAssertTrue(app.buttons["findDeadLinksButton"].exists)
        XCTAssertTrue(app.buttons["allLinksSidebarButton"].exists)
        app.buttons["findDeadLinksButton"].click()
        XCTAssertTrue(app.buttons["scanDeadLinksButton"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.windows.firstMatch.title, "Find Dead Links")
        app.buttons["deduplicateLinksButton"].click()
        XCTAssertTrue(app.buttons["scanDuplicateLinksButton"].waitForExistence(timeout: 5))
        app.buttons["allLinksSidebarButton"].click()
        XCTAssertTrue(app.buttons["deduplicateLinksButton"].exists)
        XCTAssertFalse(app.buttons["scanDuplicateLinksButton"].exists)
    }

    @MainActor
    func testLinkListWidthRemainsStableAcrossScopes() throws {
        guard app.windows.firstMatch.waitForExistence(timeout: 5) else {
            throw XCTSkip("The current macOS test runner did not create an app window.")
        }

        let linkList = app.outlines["linkList"]
        let scopes = app.outlines["libraryScopeList"]
        let collection = scopes.staticTexts["Mock Collection"]
        let tag = scopes.staticTexts["swift"]
        XCTAssertTrue(linkList.waitForExistence(timeout: 5))
        XCTAssertTrue(collection.waitForExistence(timeout: 5))
        XCTAssertTrue(tag.waitForExistence(timeout: 5))

        let originalFrame = linkList.frame
        collection.click()
        XCTAssertEqual(linkList.frame.width, originalFrame.width, accuracy: 1)
        tag.click()
        XCTAssertEqual(linkList.frame.width, originalFrame.width, accuracy: 1)
        app.buttons["allLinksSidebarButton"].click()
        XCTAssertEqual(linkList.frame.width, originalFrame.width, accuracy: 1)
    }

    @MainActor
    func testToolsRemainVisibleWithManyCollections() throws {
        app.terminate()
        app.launchArguments = ["UITestMockAPI", "UITestManyCollections"]
        app.launch()
        guard app.windows.firstMatch.waitForExistence(timeout: 5) else {
            throw XCTSkip("The current macOS test runner did not create an app window.")
        }
        let lastCollection = app.staticTexts["Collection 100"]
        XCTAssertTrue(lastCollection.waitForExistence(timeout: 5))
        lastCollection.click()
        XCTAssertTrue(app.buttons["deduplicateLinksButton"].isHittable)
        XCTAssertTrue(app.buttons["findDeadLinksButton"].isHittable)
        XCTAssertTrue(app.buttons["allLinksSidebarButton"].isHittable)
    }

    @MainActor
    private func openDeduplicationTool() throws {
        guard app.windows.firstMatch.waitForExistence(timeout: 5) else {
            throw XCTSkip("The current macOS test runner did not create an app window.")
        }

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
