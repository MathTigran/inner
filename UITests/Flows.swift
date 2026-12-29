import XCTest

final class Flows: XCTestCase {
  let app = XCUIApplication()
  override func setUp() {
    continueAfterFailure = false
    app.launchArguments = ["-isolated", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
  }
  func testOnboardingCheckAndJournal() {
    app.launch()
    for _ in 0..<6 {
      let next = app.buttons["next"]
      XCTAssertTrue(next.waitForExistence(timeout: 8))
      next.tap()
    }
    app.buttons["check"].tap()
    app.buttons["Energy 5"].tap()
    let note = app.descendants(matching: .any)["checkNote"].firstMatch
    app.swipeUp()
    note.tap()
    note.typeText("Finished my project")
    app.buttons["saveCheck"].tap()
    app.buttons["check"].tap()
    app.swipeUp()
    XCTAssertEqual(note.value as? String, "Finished my project")
    app.buttons["saveCheck"].tap()
    app.buttons["write"].firstMatch.tap()
    let field = app.descendants(matching: .any)["body"].firstMatch
    field.tap()
    field.typeText("A quiet walk")
    app.buttons["saveEntry"].tap()
    app.tabBars.buttons["Journal"].tap()
    let entry = app.buttons.containing(NSPredicate(format: "label CONTAINS 'A quiet walk'"))
      .firstMatch
    XCTAssertTrue(entry.waitForExistence(timeout: 5))
    entry.tap()
    app.buttons["Reflect"].tap()
    XCTAssertTrue(app.buttons["Confirm"].waitForExistence(timeout: 5))
    app.buttons["Confirm"].tap()
  }
  func testPrivateVentInDemo() {
    app.launchArguments.append("-demo")
    app.launch()
    XCTAssertTrue(app.tabBars.buttons["Vent"].waitForExistence(timeout: 10))
    app.tabBars.buttons["Vent"].tap()
    let open = app.buttons["privateVent"].firstMatch
    XCTAssertTrue(open.waitForExistence(timeout: 5))
    open.tap()
    let field = app.descendants(matching: .any)["privateVentText"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    XCTAssertFalse(app.staticTexts["ventQuestion"].exists)
    field.typeText("A fictional moment")
    let intent = app.buttons["ventIntent"].firstMatch
    intent.tap()
    app.buttons["Find the words"].firstMatch.tap()
    XCTAssertTrue(app.staticTexts["ventQuestion"].waitForExistence(timeout: 3))
    XCTAssertEqual(field.value as? String, "A fictional moment")
    intent.tap()
    app.buttons["Just let it out"].firstMatch.tap()
    let hidden = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "exists == false"), object: app.staticTexts["ventQuestion"])
    XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 3), .completed)
    let save = app.buttons["savePrivateVent"]
    if !save.isHittable { app.swipeUp() }
    save.tap()
    XCTAssertTrue(app.tabBars.buttons["Journal"].waitForExistence(timeout: 5))
    app.tabBars.buttons["Journal"].tap()
    let entry = app.buttons.containing(NSPredicate(format: "label CONTAINS 'A fictional moment'")).firstMatch
    XCTAssertTrue(entry.waitForExistence(timeout: 5))
  }

  func testRecording() throws {
    try XCTSkipUnless(
      ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] == "Inner12",
      "Requires Inner12 with microphone permission")
    app.launchArguments.append("-demo")
    app.launch()
    app.buttons["record"].firstMatch.tap()
    guard app.buttons["Pause"].waitForExistence(timeout: 8) else {
      XCTAssertTrue(app.buttons["Close"].isHittable)
      app.buttons["Close"].tap()
      XCTAssertTrue(app.buttons["record"].firstMatch.waitForExistence(timeout: 4))
      throw XCTSkip("Simulator input unavailable. Verified that the editor can be closed.")
    }
    app.buttons["Pause"].tap()
    app.buttons["Resume"].tap()
    app.buttons["Finish recording"].tap()
    XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 5))
    app.buttons["play"].tap()
    app.buttons["saveEntry"].tap()
    app.tabBars.buttons["Journal"].tap()
    XCTAssertTrue(
      app.buttons.containing(NSPredicate(format: "label CONTAINS 'Voice note'")).firstMatch
        .waitForExistence(timeout: 5))
  }
  func testSaveEpisode() {
    app.launchArguments.append("-demo")
    app.launchEnvironment["INNER_TAB"] = "3"
    app.launch()
    XCTAssertTrue(app.buttons["Episodes"].waitForExistence(timeout: 8))
    app.buttons["Episodes"].tap()
    let bookmark = app.buttons["episodeBookmark"].firstMatch
    XCTAssertTrue(bookmark.waitForExistence(timeout: 5))
    bookmark.tap()
    app.switches["Saved only"].tap()
    XCTAssertEqual(app.buttons.matching(identifier: "episodeBookmark").count, 1)
  }
  func testDemo() {
    app.launchArguments.append("-demo")
    app.launch()
    for tab in ["Journal", "Insights", "Library", "Today"] {
      let button = app.tabBars.buttons[tab]
      XCTAssertTrue(button.waitForExistence(timeout: 10))
      button.tap()
      let selected = XCTNSPredicateExpectation(
        predicate: NSPredicate(format: "selected == true"), object: button)
      XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed, tab)
    }
    app.buttons["Demo data · Exit"].tap()
    XCTAssertTrue(app.buttons["next"].waitForExistence(timeout: 5))
  }
}
