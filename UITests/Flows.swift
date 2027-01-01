import XCTest

final class Flows: XCTestCase {
  let app = XCUIApplication()
  override func setUp() {
    continueAfterFailure = false
    app.launchArguments = ["-isolated", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
  }
  func testStorePrivacyAndScreens() {
    app.launch()
    XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 12))
    XCTAssertTrue(app.tabBars.buttons["Feed"].exists)
    app.buttons["Settings"].firstMatch.tap()
    let policy = app.buttons["privacyPolicy"].firstMatch
    for _ in 0..<5 where !policy.isHittable { app.swipeUp() }
    XCTAssertTrue(policy.isHittable)
    policy.tap()
    XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'tigran.alvandian@gmail.com'")).firstMatch.waitForExistence(timeout: 5))
    app.terminate()
    for lang in ["en","ru"] {
      let ru = lang == "ru"
      app.launchArguments = ["-isolated","-demo","-AppleLanguages","("+lang+")","-AppleLocale",ru ? "ru_RU" : "en_US"]
      app.launch()
      XCTAssertTrue(app.buttons["recentEntry"].firstMatch.waitForExistence(timeout: 10))
      captureStrategy(lang+"-Home")
      for (label,title) in [(ru ? "Дневник" : "Journal","Journal"), (ru ? "Наблюдения" : "Discover","Discover"), (ru ? "Эксперименты" : "Experiments","Experiments")] {
        app.tabBars.buttons[label].tap()
        captureStrategy(lang+"-"+title)
      }
      app.terminate()
    }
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
    app.tabBars.buttons["Journal"].tap()
    app.buttons["write"].firstMatch.tap()
    let field = app.descendants(matching: .any)["body"].firstMatch
    field.tap()
    field.typeText("A quiet walk")
    app.buttons["saveEntry"].tap()
    let entry = app.buttons.containing(NSPredicate(format: "label CONTAINS 'A quiet walk'"))
      .firstMatch
    XCTAssertTrue(entry.waitForExistence(timeout: 5))
    XCTAssertTrue(entry.label.contains("Saved in Journal"))
    entry.tap()
    app.buttons["Reflect"].tap()
    XCTAssertTrue(app.buttons["Confirm"].waitForExistence(timeout: 5))
    app.buttons["Confirm"].tap()
  }
  func captureStrategy(_ name: String) {
    let image = XCTAttachment(screenshot: app.screenshot())
    image.name = name
    image.lifetime = .keepAlways
    add(image)
  }
  func testDecisionRoundTrip() {
    app.launchEnvironment["INNER_FIXTURE"] = UUID().uuidString
    app.launch()
    func tap(_ id: String) {
      let button = app.buttons[id].firstMatch
      XCTAssertTrue(button.waitForExistence(timeout: 6), id)
      if !button.isHittable { app.swipeUp() }
      button.tap()
    }
    func enter(_ id: String, _ text: String) {
      let field = app.descendants(matching: .any)[id].firstMatch
      XCTAssertTrue(field.waitForExistence(timeout: 5))
      if !field.isHittable { app.swipeUp() }
      field.tap()
      field.typeText(text)
    }
    XCTAssertTrue(app.buttons["startDecision"].waitForExistence(timeout: 9))
    captureStrategy("Capture")
    tap("startDecision")
    enter("privateVentText","Walk before dinner")
    tap("Hide keyboard")
    enter("expectation","More energy")
    captureStrategy("Decision")
    tap("savePrivateVent")
    XCTAssertTrue(app.buttons["revisitDecision"].waitForExistence(timeout: 8))
    app.terminate()
    app.launch()
    tap("Experiments")
    tap("decisionRow")
    XCTAssertEqual(app.staticTexts["savedExpectation"].label,"More energy")
    tap("pauseDecision")
    tap("resumeDecision")
    tap("addResult")
    enter("privateVentText","Ready to read")
    tap("Hide keyboard")
    tap("benefit-helped")
    tap("savePrivateVent")
    XCTAssertTrue(app.staticTexts["Ready to read"].firstMatch.waitForExistence(timeout: 5))
    captureStrategy("Outcome")
    tap("finishDecision")
    tap("Better than expected")
    tap("applyDecision")
    tap("saveLesson")
    enter("lessonText","A walk felt useful")
    tap("applyDecision")
    tap("Discover")
    tap("openManual")
    XCTAssertTrue(app.staticTexts["A walk felt useful"].waitForExistence(timeout: 6))
    tap("Confirm")
    XCTAssertTrue(app.staticTexts["Confirmed"].firstMatch.waitForExistence(timeout: 4))
    captureStrategy("Manual")
    tap("unconfirmLesson")
    XCTAssertTrue(app.staticTexts["A walk felt useful"].exists)
    tap("Confirm")
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.staticTexts["evidenceCount"].firstMatch.waitForExistence(timeout: 6))
    XCTAssertTrue(app.staticTexts["Better than expected in 1 of 1 completed situations"].exists)
    captureStrategy("Discover")
    app.terminate()
    app.launch()
    tap("Discover")
    XCTAssertEqual(app.staticTexts["evidenceCount"].firstMatch.label,"Helpful in 1 of 1 ratings")
  }
  func testTryExistingWordsWithoutExpectation() {
    app.launch()
    let open = app.buttons["privateVent"].firstMatch
    let field = app.descendants(matching: .any)["privateVentText"].firstMatch
    let toggle = app.switches["makeDecision"].firstMatch
    for save in [false,true] {
      XCTAssertTrue(open.waitForExistence(timeout: 10))
      open.tap()
      XCTAssertTrue(field.waitForExistence(timeout: 5))
      field.tap()
      field.typeText("Plan tomorrow before dinner")
      app.buttons["Hide keyboard"].firstMatch.tap()
      XCTAssertTrue(toggle.waitForExistence(timeout: 4))
      toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
      XCTAssertTrue(app.descendants(matching: .any)["expectation"].firstMatch.waitForExistence(timeout: 4))
      if save {
        app.buttons["savePrivateVent"].tap()
      } else {
        app.buttons["Close"].firstMatch.tap()
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["revisitDecision"].exists)
      }
    }
    let revisit = app.buttons["revisitDecision"].firstMatch
    XCTAssertTrue(revisit.waitForExistence(timeout: 5))
    revisit.tap()
    XCTAssertTrue(app.staticTexts["Plan tomorrow before dinner"].firstMatch.waitForExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["savedExpectation"].exists)
  }

  func testExperimentSchedule() {
    app.launchArguments = ["-isolated","-AppleLanguages","(ru)","-AppleLocale","ru_RU"]
    app.launch()
    let tab = app.tabBars.buttons["Эксперименты"]
    XCTAssertTrue(tab.waitForExistence(timeout: 10))
    tab.tap()
    app.buttons["startDecision"].firstMatch.tap()
    let toggle = app.switches["scheduleReturn"].firstMatch
    XCTAssertTrue(toggle.waitForExistence(timeout: 6))
    XCTAssertTrue(toggle.label.contains("Запланировать оценку результата"))
    if !toggle.isHittable { app.swipeUp() }
    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.5)).tap()
    XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5))
    captureStrategy("RU-Schedule")
  }

  func testFirstVisitFeed() {
    app.launch()
    XCTAssertTrue(app.tabBars.buttons["Feed"].waitForExistence(timeout: 10))
    app.tabBars.buttons["Feed"].tap()
    XCTAssertTrue(app.buttons["enterFeed"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Fictional stories · offline"].exists)
    XCTAssertFalse(app.buttons["privateReaction"].exists)
    captureStrategy("FirstFeed")
  }

  func testModeratedFeedOnLoopback() throws {
    #if !targetEnvironment(simulator)
    throw XCTSkip("Local simulator only")
    #else
    let service = URL(string:"http://127.0.0.1:18742/health")!
    let status = try? String(contentsOf:service, encoding:.utf8)
    try XCTSkipUnless(status?.contains("community") == true, "Requires local synthetic server")
    app.launchArguments.append("-local-feed")
    app.launch()
    XCTAssertTrue(app.tabBars.buttons["Feed"].waitForExistence(timeout: 10))
    app.tabBars.buttons["Feed"].tap()
    let enter = app.buttons["enterFeed"]
    XCTAssertTrue(enter.waitForExistence(timeout: 6))
    XCTAssertTrue(enter.isHittable)
    enter.tap()
    let consent = app.buttons["agreeFeed"]
    XCTAssertTrue(consent.waitForExistence(timeout: 6))
    consent.tap()
    let item = app.buttons.containing(NSPredicate(format:"label CONTAINS 'Fictional story'")).firstMatch
    XCTAssertTrue(item.waitForExistence(timeout:10))
    XCTAssertTrue(app.descendants(matching: .any)["feedContact"].firstMatch.isHittable)
    XCTAssertFalse(app.buttons["Refresh"].exists)
    app.swipeDown()
    XCTAssertTrue(item.waitForExistence(timeout: 5))
    captureStrategy("LiveFeed")
    item.tap()
    let reply = app.buttons["publicComposer"].firstMatch
    XCTAssertTrue(reply.waitForExistence(timeout:6))
    let directed = app.buttons["replyToComment"].firstMatch
    XCTAssertTrue(directed.waitForExistence(timeout:5))
    directed.tap()
    let input = app.textViews["publicDraft"].firstMatch
    XCTAssertTrue(input.waitForExistence(timeout:5))
    input.tap()
    input.typeText("@example")
    let submit = app.buttons["submitPost"].firstMatch
    if !submit.isHittable { app.swipeUp() }
    submit.tap()
    XCTAssertTrue(app.staticTexts["feedSubmissionError"].waitForExistence(timeout:8))
    XCTAssertEqual(input.value as? String, "@example")
    input.tap()
    input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "Fictional reply")
    if !submit.isHittable { app.swipeUp() }
    submit.tap()
    XCTAssertTrue(app.staticTexts["Fictional reply"].firstMatch.waitForExistence(timeout:8))
    XCTAssertFalse(app.staticTexts["Awaiting review"].exists)
    XCTAssertTrue(app.staticTexts["You"].firstMatch.exists)
    XCTAssertTrue(app.staticTexts["Anonymous"].firstMatch.exists)
    captureStrategy("InstantReply")
    let flag = app.buttons["Report"].firstMatch
    flag.tap()
    XCTAssertTrue(app.alerts.buttons["Cancel"].waitForExistence(timeout: 4))
    captureStrategy("ConfirmReport")
    app.alerts.buttons["Cancel"].tap()
    XCTAssertTrue(flag.waitForExistence(timeout: 5))
    flag.tap()
    app.buttons["Send report"].firstMatch.tap()
    let undo = app.buttons["withdrawReport"].firstMatch
    XCTAssertTrue(undo.waitForExistence(timeout: 6))
    XCTAssertFalse(flag.exists)
    captureStrategy("Withdraw")
    undo.tap()
    XCTAssertTrue(app.staticTexts["Report withdrawn"].waitForExistence(timeout: 6))
    XCTAssertTrue(flag.waitForExistence(timeout: 6))
    #endif
  }

  func testStoryControls() {
    app.launchArguments.append("-demo")
    app.launch()
    XCTAssertTrue(app.tabBars.buttons["Discover"].waitForExistence(timeout: 10))
    app.tabBars.buttons["Discover"].tap()
    let story = app.buttons["openWeekStory"].firstMatch
    XCTAssertTrue(story.waitForExistence(timeout: 5))
    story.tap()
    let play = app.buttons["storyPlay"].firstMatch
    XCTAssertTrue(play.waitForExistence(timeout: 5))
    captureStrategy("Podcast")
    play.tap()
    let stop = app.buttons["storyStop"].firstMatch
    XCTAssertTrue(stop.waitForExistence(timeout: 6))
    play.tap()
    XCTAssertEqual(play.label,"Resume")
    app.buttons["storyForward"].firstMatch.tap()
    play.tap()
    XCTAssertEqual(play.label,"Pause")
    stop.tap()
    XCTAssertEqual(play.label,"Play")
    let narrator = app.buttons["chooseVoice"].firstMatch
    XCTAssertTrue(narrator.waitForExistence(timeout:5))
    narrator.tap()
    let preview = app.buttons["previewVoice"].firstMatch
    XCTAssertTrue(preview.waitForExistence(timeout:5))
    preview.tap()
    XCTAssertEqual(preview.label, "Stop")
    preview.tap()
  }

  func testQuickReturnWithoutTyping() {
    app.launchArguments = ["-isolated", "-demo", "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
    app.launch()
    let quick = app.buttons["rateDue"].firstMatch
    if !quick.waitForExistence(timeout: 5) || !quick.isHittable { app.swipeUp() }
    XCTAssertTrue(quick.waitForExistence(timeout: 5))
    captureStrategy("Return")
    quick.tap()
    XCTAssertTrue(app.staticTexts["ratingSubject"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["savePrivateVent"].isEnabled)
    app.buttons["benefit-helped"].tap()
    XCTAssertTrue(app.buttons["savePrivateVent"].isEnabled)
    XCTAssertFalse(app.keyboards.firstMatch.exists)
    captureStrategy("QuickRating")
    app.buttons["savePrivateVent"].tap()
    XCTAssertTrue(quick.waitForNonExistence(timeout: 5))
    app.tabBars.buttons["Наблюдения"].tap()
    let summary = app.staticTexts["evidenceCount"].firstMatch
    XCTAssertTrue(summary.waitForExistence(timeout: 5))
    XCTAssertEqual(summary.label, "Помогло в 3 из 4 оценённых случаев")
    captureStrategy("AfterReturn")
  }

  func testFirstSituation() {
    app.launchEnvironment["INNER_FIXTURE"] = UUID().uuidString
    app.launch()
    func tap(_ id: String) {
      let button = app.buttons[id].firstMatch
      XCTAssertTrue(button.waitForExistence(timeout: 8), id)
      if !button.isHittable { app.swipeUp() }
      button.tap()
    }
    func type(_ id: String, _ text: String) {
      let field = app.descendants(matching: .any)[id].firstMatch
      XCTAssertTrue(field.waitForExistence(timeout: 5))
      field.tap()
      field.typeText(text)
      tap("Hide keyboard")
    }
    tap("startSituation")
    type("privateVentText","Team meeting")
    type("expectation","Might run late")
    captureStrategy("Situation")
    tap("savePrivateVent")
    tap("revisitDecision")
    tap("addResult")
    XCTAssertFalse(app.buttons["benefit-helped"].exists)
    tap("outcome-better")
    type("privateVentText","Finished early")
    tap("savePrivateVent")
    XCTAssertTrue(app.staticTexts["Finished early"].firstMatch.waitForExistence(timeout: 5))
    captureStrategy("Compared")
    app.terminate()
    app.launch()
    tap("Discover")
    XCTAssertTrue(app.staticTexts["Better than expected in 1 of 1 completed situations"].waitForExistence(timeout: 6))
    XCTAssertFalse(app.staticTexts["evidenceCount"].exists)
    captureStrategy("LifeReview")
  }

  func testDraftCanBeRecoveredAndExcluded() {
    app.launchEnvironment["INNER_FIXTURE"] = UUID().uuidString
    app.launch()
    let open = app.buttons["privateVent"].firstMatch
    XCTAssertTrue(open.waitForExistence(timeout: 10))
    open.tap()
    let field = app.descendants(matching: .any)["privateVentText"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText("Weekend draft")
    app.buttons["Hide keyboard"].tap()
    let toggle = app.switches["journalOnly"].firstMatch
    XCTAssertTrue(toggle.waitForExistence(timeout: 5))
    if !toggle.isHittable { app.swipeUp() }
    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94,dy: 0.5)).tap()
    app.buttons["Close"].firstMatch.tap()
    app.buttons["Save draft"].firstMatch.tap()
    XCTAssertTrue(app.buttons["recentEntry"].firstMatch.waitForExistence(timeout: 7))
    XCTAssertFalse(app.buttons["recentEntry"].firstMatch.label.contains("Weekend draft"))
    app.terminate()
    app.launch()
    XCTAssertTrue(app.tabBars.buttons["Journal"].waitForExistence(timeout: 10))
    app.tabBars.buttons["Journal"].tap()
    let draft = app.buttons.containing(NSPredicate(format:"label CONTAINS 'Weekend draft'")).firstMatch
    XCTAssertTrue(draft.waitForExistence(timeout: 5))
    draft.tap()
    let commit = app.buttons["saveEntry"].firstMatch
    XCTAssertTrue(commit.waitForExistence(timeout: 7))
    commit.tap()
    XCTAssertTrue(draft.waitForExistence(timeout: 5))
    XCTAssertFalse(draft.label.contains("Draft"))
    app.tabBars.buttons["Discover"].tap()
    XCTAssertTrue(app.staticTexts["Start with one moment"].waitForExistence(timeout: 5))
  }

  func testWeeklyActions() {
    app.launchArguments = ["-isolated","-AppleLanguages","(ru)","-AppleLocale","ru_RU"]
    app.launch()
    func tap(_ id: String) {
      let b = app.buttons[id].firstMatch
      for _ in 0..<4 where !b.isHittable { app.swipeUp() }
      XCTAssertTrue(b.waitForExistence(timeout: 6),id)
      b.tap()
    }
    XCTAssertTrue(app.buttons["privateVent"].firstMatch.waitForExistence(timeout: 10))
    tap("privateVent")
    let field = app.descendants(matching: .any)["privateVentText"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText("Вчера хорошо спала. Работа сегодня шла легко.")
    tap("savePrivateVent")
    XCTAssertTrue(app.buttons["recentEntry"].firstMatch.waitForExistence(timeout: 6))
    app.tabBars.buttons["Наблюдения"].tap()
    tap("openJoyDay")
    XCTAssertTrue(app.buttons["markJoy"].firstMatch.waitForExistence(timeout:6))
    tap("markJoy")
    app.navigationBars.buttons.firstMatch.tap()
    tap("healthReview")
    XCTAssertFalse(app.buttons["Выпуски"].exists)
    captureStrategy("ru-Check")
    tap("insightCheck")
    XCTAssertTrue(app.buttons["saveCheck"].waitForExistence(timeout: 6))
    captureStrategy("ru-Sleep")
    tap("saveCheck")
    tap("generateWeek")
    XCTAssertTrue(app.staticTexts["weekSummary"].firstMatch.waitForExistence(timeout: 7))
    captureStrategy("ru-Weekly")
    tap("addTakeaway")
    let text = app.descendants(matching: .any)["takeawayText"].firstMatch
    XCTAssertTrue(text.waitForExistence(timeout: 6))
    text.tap()
    text.typeText("Попробую лечь пораньше")
    tap("saveTakeaway")
    tap("viewTakeaway")
    XCTAssertTrue(app.staticTexts["Попробую лечь пораньше"].firstMatch.waitForExistence(timeout: 6))
    captureStrategy("ru-Takeaways")
  }

  func testReadableFilters() {
    app.launchArguments = ["-isolated","-demo","-AppleLanguages","(ru)","-AppleLocale","ru_RU"]
    app.launch()
    func tap(_ key: String) {
      let button = app.descendants(matching: .any)[key].firstMatch
      XCTAssertTrue(button.waitForExistence(timeout: 8),key)
      if !button.isHittable { app.swipeUp() }
      button.tap()
    }
    tap("Дневник")
    tap("journalFilters")
    tap("Очень хорошее")
    captureStrategy("ru-Filters")
    tap("Работа")
    tap("filtersDone")
    let active = app.staticTexts["activeFilters"].firstMatch
    XCTAssertTrue(active.waitForExistence(timeout: 6))
    XCTAssertTrue(active.label.contains("Очень хорошее"))
    XCTAssertTrue(active.label.contains("Работа"))
    tap("Сбросить фильтры")
    XCTAssertFalse(active.exists)
  }

  func testFeelingOnly() {
    app.launch()
    XCTAssertTrue(app.buttons["privateVent"].firstMatch.waitForExistence(timeout: 10))
    app.buttons["privateVent"].firstMatch.tap()
    let open = app.buttons["feelings"].firstMatch
    XCTAssertTrue(open.waitForExistence(timeout: 5))
    if !open.isHittable { app.swipeUp() }
    open.tap()
    let tag = app.buttons["Calm"].firstMatch
    XCTAssertTrue(tag.waitForExistence(timeout: 5))
    if !tag.isHittable { app.swipeUp() }
    tag.tap()
    captureStrategy("Feelings")
    app.buttons["savePrivateVent"].tap()
    let journal = app.tabBars.buttons["Journal"]
    XCTAssertTrue(app.buttons["recentEntry"].firstMatch.waitForExistence(timeout: 6))
    journal.tap()
    XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Calm'")).firstMatch.waitForExistence(timeout: 6))
  }

  func testFeedPreferenceSurvivesRelaunch() {
    app.launchEnvironment["INNER_FIXTURE"] = UUID().uuidString
    app.launch()
    let settings = app.buttons["Settings"].firstMatch
    XCTAssertTrue(settings.waitForExistence(timeout: 10))
    XCTAssertTrue(app.tabBars.buttons["Feed"].exists)
    settings.tap()
    let feed = app.switches["Show public feed"].firstMatch
    let model = app.switches["Use on-device AI for questions"].firstMatch
    for _ in 0..<3 where !model.isHittable { app.swipeUp() }
    XCTAssertTrue(feed.isHittable)
    XCTAssertEqual(model.value as? String, "0")
    feed.coordinate(withNormalizedOffset: CGVector(dx: 0.94,dy: 0.5)).tap()
    XCTAssertEqual(feed.value as? String, "0")
    app.terminate()
    app.launch()
    XCTAssertTrue(settings.waitForExistence(timeout: 10))
    XCTAssertTrue(app.tabBars.buttons["Discover"].exists)
    XCTAssertFalse(app.tabBars.buttons["Feed"].exists)
    captureStrategy("PrivateStart")
  }

  func testBackupPage() {
    app.launchArguments = ["-isolated","-AppleLanguages","(ru)","-AppleLocale","ru_RU"]
    app.launch()
    let settings = app.buttons["Настройки"].firstMatch
    XCTAssertTrue(settings.waitForExistence(timeout: 8))
    captureStrategy("RussianStart")
    settings.tap()
    let transfer = app.buttons["backupSettings"].firstMatch
    for _ in 0..<5 where !transfer.isHittable { app.swipeUp() }
    XCTAssertTrue(transfer.isHittable)
    transfer.tap()
    XCTAssertTrue(app.buttons["createKey"].waitForExistence(timeout: 6))
    captureStrategy("Backup")
    app.buttons["createKey"].tap()
    XCTAssertTrue(app.buttons["Скопировать ключ"].waitForExistence(timeout: 5))
  }



  func testGoalAndRecentEntry() {
    app.launchEnvironment["INNER_FIXTURE"] = UUID().uuidString
    app.launch()
    func tap(_ id: String) {
      let b = app.buttons[id].firstMatch
      XCTAssertTrue(b.waitForExistence(timeout: 8),id)
      if !b.isHittable { app.swipeUp() }
      b.tap()
    }
    func type(_ id: String, _ text: String) {
      let f = app.descendants(matching: .any)[id].firstMatch
      XCTAssertTrue(f.waitForExistence(timeout:5))
      f.tap()
      f.typeText(text)
    }
    let journal = app.tabBars.buttons["Journal"]
    XCTAssertTrue(journal.waitForExistence(timeout:10))
    journal.tap()
    XCTAssertTrue(app.buttons["setGoal"].firstMatch.waitForExistence(timeout:5))
    captureStrategy("EmptyJournal8")
    tap("setGoal")
    type("goalText","Walk before dinner")
    tap("saveGoal")
    app.tabBars.buttons["Capture"].tap()
    let pin = app.buttons["openGoal"].firstMatch
    XCTAssertTrue(pin.waitForExistence(timeout:6))
    XCTAssertTrue(pin.label.contains("Walk before dinner"))
    tap("openGoal")
    tap("reflectGoal")
    tap("goalPicker")
    tap("A step forward")
    type("privateVentText","Walked to the river")
    tap("savePrivateVent")
    XCTAssertTrue(app.buttons["goalSource"].firstMatch.waitForExistence(timeout:6))
    captureStrategy("GoalProgress8")
    app.navigationBars.buttons.firstMatch.tap()
    let recent = app.buttons["recentEntry"].firstMatch
    XCTAssertTrue(recent.waitForExistence(timeout:5))
    XCTAssertTrue(recent.label.contains("Walked to the river"))
    XCTAssertTrue(recent.label.contains("Saved in Journal"))
    captureStrategy("Saved8")
    recent.tap()
    XCTAssertTrue(app.buttons["Edit"].firstMatch.waitForExistence(timeout:5))
    app.terminate()
    app.launch()
    XCTAssertTrue(pin.waitForExistence(timeout:10))
    XCTAssertTrue(pin.label.contains("Walk before dinner"))
    journal.tap()
    XCTAssertTrue(app.buttons.containing(NSPredicate(format:"label CONTAINS 'Walked to the river'")).firstMatch.waitForExistence(timeout:5))
    captureStrategy("Journal8")
    tap("openGoal")
    XCTAssertTrue(app.buttons["goalSource"].firstMatch.waitForExistence(timeout:6))
    tap("goalSource")
    XCTAssertTrue(app.buttons["Edit"].firstMatch.waitForExistence(timeout:5))
  }

  func testRussianJournalTab() {
    app.launchArguments = ["-isolated","-demo","-AppleLanguages","(ru)","-AppleLocale","ru_RU"]
    app.launch()
    let journal = app.tabBars.buttons["Дневник"]
    XCTAssertTrue(journal.waitForExistence(timeout:10))
    XCTAssertTrue(app.buttons["recentEntry"].firstMatch.waitForExistence(timeout:5))
    let names = ["Дневник", "Наблюдения", "Запись", "Эксперименты", "Лента"]
    let tabs = names.map { app.tabBars.buttons[$0] }
    XCTAssertTrue(tabs[2].isSelected)
    let positions = tabs.map { $0.frame.midX }
    for i in 1..<positions.count { XCTAssertLessThan(positions[i-1], positions[i]) }
    captureStrategy("RUHome9")
    journal.tap()
    let pin = app.buttons["openGoal"].firstMatch
    XCTAssertTrue(pin.waitForExistence(timeout:5))
    captureStrategy("RUJournal8")
    pin.tap()
    XCTAssertTrue(app.buttons["goalSource"].firstMatch.waitForExistence(timeout:5))
    captureStrategy("RUGoal8")
    app.tabBars.buttons["Наблюдения"].tap()
    let manual = app.buttons["openManual"].firstMatch
    XCTAssertTrue(manual.waitForExistence(timeout:5))
    manual.tap()
    XCTAssertTrue(app.navigationBars["Мои выводы"].waitForExistence(timeout:5))
  }

  func testPersonalRecall() {
    app.launchArguments = ["-isolated","-demo","-AppleLanguages","(ru)","-AppleLocale","ru_RU"]
    app.launch()
    func tap(_ id: String) {
      let b = app.buttons[id].firstMatch
      XCTAssertTrue(b.waitForExistence(timeout: 8), id)
      if !b.isHittable { app.swipeUp() }
      b.tap()
    }
    tap("privateVent")
    let field = app.descendants(matching: .any)["privateVentText"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText("Хочу десять минут прогулки после работы")
    tap("savePrivateVent")
    XCTAssertTrue(app.buttons["openRecall"].firstMatch.waitForExistence(timeout: 6))
    XCTAssertFalse(app.buttons["confirmRecall"].exists)
    tap("openRecall")
    captureStrategy("OpenRecall10")
    let confirm = app.buttons["confirmRecall"].firstMatch
    XCTAssertTrue(confirm.waitForExistence(timeout: 6))
    XCTAssertTrue(app.staticTexts["Что вы записали позже"].exists)
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.79, dy: 0.74))
    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.79, dy: 0.36))
    start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
    captureStrategy("Recall10")
    tap("confirmRecall")
    XCTAssertTrue(app.descendants(matching: .any)["linkedRecall"].firstMatch.waitForExistence(timeout: 4))
    tap("rejectRecall")
    tap("openRecall")
    XCTAssertFalse(app.buttons["confirmRecall"].exists)
  }

  func testDayLoop() {
    app.launchEnvironment["INNER_FIXTURE"] = UUID().uuidString
    app.launch()
    func tap(_ key: String) {
      let b = app.buttons[key].firstMatch
      XCTAssertTrue(b.waitForExistence(timeout: 7), key)
      if !b.isHittable { app.swipeUp() }
      b.tap()
    }
    func enter(_ key: String, _ text: String) {
      let field = app.descendants(matching: .any)[key].firstMatch
      XCTAssertTrue(field.waitForExistence(timeout: 5))
      field.tap()
      field.typeText(text)
    }
    for text in ["Garden before lunch", "Evening garden walk"] {
      tap("privateVent")
      enter("privateVentText", text)
      tap("savePrivateVent")
      XCTAssertTrue(app.buttons["openDay"].firstMatch.waitForExistence(timeout: 6))
    }
    tap("openDay")
    XCTAssertTrue(app.descendants(matching:.any)["dayRepeated"].firstMatch.waitForExistence(timeout:6))
    tap("markJoy")
    XCTAssertTrue(app.buttons["markJoy"].firstMatch.isSelected)
    captureStrategy("DayTogether")
    tap("addToDay")
    XCTAssertTrue(app.buttons["savePrivateVent"].waitForExistence(timeout: 5))
    tap("Close")
    tap("planTomorrow")
    enter("tomorrowText","Try the riverside path")
    tap("saveTomorrow")
    XCTAssertTrue(app.buttons["tomorrowPlan"].firstMatch.waitForExistence(timeout:6))
    app.terminate()
    app.launch()
    tap("openDay")
    XCTAssertTrue(app.buttons["tomorrowPlan"].firstMatch.waitForExistence(timeout:6))
    XCTAssertTrue(app.buttons["markJoy"].firstMatch.isSelected)
    tap("daySource")
    XCTAssertTrue(app.buttons["Edit"].firstMatch.waitForExistence(timeout:5))
    app.tabBars.buttons["Discover"].tap()
    let count = app.staticTexts["joyCount"].firstMatch
    for _ in 0..<3 where !count.exists { app.swipeUp() }
    XCTAssertTrue(count.waitForExistence(timeout:6))
    XCTAssertEqual(count.label,"Moments: 1 · Days: 1")
    captureStrategy("JoyReview")
  }

  func testRussianDay() {
    app.launchArguments = ["-isolated","-demo","-AppleLanguages","(ru)","-AppleLocale","ru_RU"]
    app.launch()
    let button = app.buttons["openDay"].firstMatch
    XCTAssertTrue(button.waitForExistence(timeout:10))
    button.tap()
    XCTAssertTrue(app.buttons["daySource"].firstMatch.waitForExistence(timeout:5))
    captureStrategy("RussianDay")
    app.tabBars.buttons["Наблюдения"].tap()
    let count = app.staticTexts["joyCount"].firstMatch
    for _ in 0..<4 where !count.exists { app.swipeUp() }
    XCTAssertTrue(count.waitForExistence(timeout:5))
    if !count.isHittable { app.swipeUp() }
    captureStrategy("RussianJoy")
    let progress = app.buttons["healthReview"].firstMatch
    for _ in 0..<4 where !progress.isHittable { app.swipeUp() }
    XCTAssertTrue(progress.isHittable)
    progress.tap()
    let mood = app.staticTexts["Как менялось настроение"].firstMatch
    for _ in 0..<3 where !mood.isHittable { app.swipeUp() }
    XCTAssertTrue(mood.waitForExistence(timeout: 5))
    app.swipeUp()
    captureStrategy("MoodProgress")
    let daily = app.buttons["Оценки по дням"].firstMatch
    XCTAssertTrue(daily.waitForExistence(timeout: 5))
    daily.tap()
    XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS '/5'")).firstMatch.waitForExistence(timeout: 5))
    daily.tap()
    app.swipeDown()
    XCTAssertTrue(app.navigationBars["Обзор"].waitForExistence(timeout:5))
  }

  func testSeventhDayUnlocksAfterSave() {
    app.launchEnvironment["INNER_FIXTURE"] = UUID().uuidString
    app.launchEnvironment["INNER_SIX_WRITING_DAYS"] = "1"
    app.launch()
    let open = app.buttons["privateVent"].firstMatch
    let invite = app.buttons["wordInvite"].firstMatch
    XCTAssertTrue(open.waitForExistence(timeout: 10))
    XCTAssertFalse(invite.exists)
    app.tabBars.buttons["Discover"].tap()
    let progress = app.staticTexts["wordProgress"].firstMatch
    XCTAssertTrue(progress.waitForExistence(timeout: 6))
    XCTAssertTrue(progress.label.contains("6 of 7"))
    captureStrategy("WordProgress")
    app.tabBars.buttons["Capture"].tap()
    open.tap()
    let field = app.descendants(matching: .any)["privateVentText"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 6))
    field.tap()
    field.typeText("The garden was quiet. Garden.")
    app.buttons["savePrivateVent"].tap()
    XCTAssertTrue(invite.waitForExistence(timeout: 8))
    invite.tap()
    let word = app.staticTexts["leadingWord"].firstMatch
    XCTAssertTrue(word.waitForExistence(timeout: 6))
    XCTAssertEqual(word.label,"garden")
    XCTAssertEqual(app.staticTexts["wordCount"].label,"Mentions: 8 · Entries: 7 · Days: 7 of 7")
    captureStrategy("SeventhDay")
    app.buttons["Close"].firstMatch.tap()
    XCTAssertTrue(open.waitForExistence(timeout: 5))
    app.terminate()
    app.launch()
    XCTAssertTrue(open.waitForExistence(timeout: 10))
    XCTAssertFalse(invite.exists)
    app.tabBars.buttons["Discover"].tap()
    XCTAssertTrue(app.buttons["wordReview"].waitForExistence(timeout: 6))
  }

  func testWordInsight() {
    app.launchArguments = ["-isolated","-demo","-AppleLanguages","(ru)","-AppleLocale","ru_RU"]
    app.launch()
    let invite = app.buttons["wordInvite"].firstMatch
    XCTAssertTrue(invite.waitForExistence(timeout: 10))
    captureStrategy("WordInvite")
    invite.tap()
    let word = app.staticTexts["leadingWord"].firstMatch
    XCTAssertTrue(word.waitForExistence(timeout: 6))
    XCTAssertTrue(app.staticTexts["wordCount"].exists)
    captureStrategy("WordWeek")
    let source = app.buttons["wordSource"].firstMatch
    XCTAssertTrue(source.waitForExistence(timeout: 5))
    if !source.isHittable { app.swipeUp() }
    source.tap()
    XCTAssertTrue(app.buttons["Изменить"].firstMatch.waitForExistence(timeout: 6))
    captureStrategy("WordEntry")
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(word.waitForExistence(timeout: 5))
    app.buttons["Закрыть"].firstMatch.tap()
    XCTAssertTrue(app.buttons["privateVent"].firstMatch.waitForExistence(timeout: 5))
    XCTAssertFalse(invite.exists)
    app.tabBars.buttons["Наблюдения"].tap()
    let link = app.buttons["wordReview"].firstMatch
    XCTAssertTrue(link.waitForExistence(timeout: 5))
    captureStrategy("WordDiscover")
    link.tap()
    XCTAssertTrue(word.waitForExistence(timeout: 5))
  }

  func testEnglishWords() {
    app.launchArguments.append("-demo")
    app.launch()
    XCTAssertTrue(app.buttons["wordInvite"].waitForExistence(timeout: 10))
    app.buttons["wordInvite"].tap()
    let word = app.staticTexts["leadingWord"].firstMatch
    XCTAssertTrue(word.waitForExistence(timeout: 6))
    XCTAssertEqual(word.label,"work")
    captureStrategy("EnglishWord")
    app.buttons["write"].firstMatch.tap()
    XCTAssertTrue(app.buttons["saveEntry"].firstMatch.waitForExistence(timeout: 5))
  }

  func testRussianTour() {
    app.launchArguments = ["-isolated", "-demo", "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
    app.launch()
    XCTAssertTrue(app.buttons["startDecision"].waitForExistence(timeout: 10))
    captureStrategy("RU-Capture")
    app.tabBars.buttons["Лента"].tap()
    XCTAssertTrue(app.staticTexts["Вымышленные истории · офлайн"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["enterFeed"].exists)
    captureStrategy("RU-Feed")
    app.tabBars.buttons["Наблюдения"].tap()
    app.buttons["openManual"].firstMatch.tap()
    XCTAssertTrue(app.navigationBars["Мои выводы"].waitForExistence(timeout:5))
    captureStrategy("RU-Manual")
    app.tabBars.buttons["Эксперименты"].tap()
    let row = app.buttons["decisionRow"].firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    row.tap()
    XCTAssertTrue(app.staticTexts["savedExpectation"].firstMatch.waitForExistence(timeout: 5))
    captureStrategy("RU-Outcome")
  }

  func testRussianReview() {
    app.launchArguments = ["-isolated","-demo","-AppleLanguages","(ru)","-AppleLocale","ru_RU"]
    app.launch()
    let tab = app.tabBars.buttons["Наблюдения"]
    XCTAssertTrue(tab.waitForExistence(timeout: 10))
    tab.tap()
    let value = app.staticTexts["evidenceCount"].firstMatch
    XCTAssertTrue(value.waitForExistence(timeout: 5))
    XCTAssertEqual(value.label, "Помогло в 2 из 3 оценённых случаев")
    captureStrategy("RU-Discover")
    app.tabBars.buttons["Эксперименты"].tap()
    XCTAssertTrue(app.buttons["decisionRow"].firstMatch.waitForExistence(timeout: 5))
    captureStrategy("RU-Experiments")
    tab.tap()
    app.buttons["openWeekStory"].firstMatch.tap()
    XCTAssertTrue(app.buttons["storyPlay"].firstMatch.waitForExistence(timeout: 5))
    captureStrategy("RU-Podcast")
  }
  func testFirstNoteWithoutProfile() {
    app.launchEnvironment["INNER_FIXTURE"] = UUID().uuidString
    app.launch()
    let open = app.buttons["privateVent"].firstMatch
    let journal = app.tabBars.buttons["Journal"]
    let field = app.descendants(matching: .any)["privateVentText"].firstMatch
    let save = app.buttons["savePrivateVent"]
    func capture(_ name: String) {
      let shot = XCTAttachment(screenshot: app.screenshot())
      shot.name = name
      shot.lifetime = .keepAlways
      add(shot)
    }
    XCTAssertTrue(open.waitForExistence(timeout: 10))
    XCTAssertTrue(journal.exists)
    XCTAssertFalse(app.buttons["recentEntry"].firstMatch.exists)
    capture("First-screen")
    open.tap()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertFalse(save.isEnabled)
    field.tap()
    field.typeText("Unsaved sample")
    app.buttons["Close"].firstMatch.tap()
    app.buttons["Delete"].firstMatch.tap()
    XCTAssertTrue(open.waitForExistence(timeout: 5))
    XCTAssertTrue(journal.exists)
    XCTAssertFalse(app.buttons["recentEntry"].firstMatch.exists)
    open.tap()
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    XCTAssertFalse(save.isEnabled)
    field.tap()
    field.typeText("A fictional evening walk")
    capture("Private-editor")
    save.tap()
    XCTAssertTrue(app.buttons["recentEntry"].firstMatch.waitForExistence(timeout: 6))
    XCTAssertTrue(journal.waitForExistence(timeout: 5))
    app.terminate()
    app.launch()
    XCTAssertTrue(journal.waitForExistence(timeout: 10))
    journal.tap()
    let entry = app.buttons.containing(NSPredicate(format: "label CONTAINS 'A fictional evening walk'")).firstMatch
    XCTAssertTrue(entry.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Unsaved sample'")).firstMatch.exists)
    capture("Saved-journal")
    entry.tap()
    XCTAssertTrue(app.buttons["Reflect"].waitForExistence(timeout: 5))
  }

  func testPrivateVentInDemo() {
    app.launchArguments.append("-demo")
    app.launch()
    XCTAssertTrue(app.tabBars.buttons["Capture"].waitForExistence(timeout: 10))
    app.tabBars.buttons["Capture"].tap()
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

  func testPrivateVentEditorAppearance() {
    for (language, locale, tab) in [("en", "en_US", "Capture"), ("ru", "ru_RU", "Запись")] {
      for theme in ["Light", "Dark"] {
        app.launchArguments = [
          "-isolated", "-demo", "-AppleLanguages", "(\(language))", "-AppleLocale", locale,
          "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"
        ]
        app.launch()
        let settings = app.buttons[language == "ru" ? "Настройки" : "Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let appearance = language == "ru" ? "Оформление" : "Appearance"
        let picker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", appearance)).firstMatch
        let form = app.collectionViews.firstMatch
        for _ in 0..<4 where !picker.isHittable { form.swipeUp() }
        XCTAssertTrue(picker.isHittable)
        picker.tap()
        let choice = language == "ru" ? (theme == "Dark" ? "Тёмное" : "Светлое") : theme
        app.buttons[choice].tap()
        let selected = XCTNSPredicateExpectation(
          predicate: NSPredicate(format: "value == %@ OR label CONTAINS %@", choice, choice),
          object: picker)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed)
        let vent = app.tabBars.buttons[tab]
        XCTAssertTrue(vent.waitForExistence(timeout: 10))
        vent.tap()
        app.buttons["privateVent"].firstMatch.tap()
        let field = app.descendants(matching: .any)["privateVentText"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        func capture(_ state: String) {
          let attachment = XCTAttachment(screenshot: app.screenshot())
          attachment.name = "\(language)-\(theme)-\(state)"
          attachment.lifetime = .keepAlways
          add(attachment)
        }
        capture("placeholder")
        field.tap()
        field.typeText("Test 42")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        XCTAssertEqual(field.value as? String, "Test 42")
        capture("typing")
        let save = app.buttons["savePrivateVent"]
        for _ in 0..<3 where !save.isHittable { app.swipeUp() }
        capture("actions")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        XCTAssertTrue(save.isHittable)
        app.terminate()
      }
    }
  }

  private func openCaptureTools() {
    let tools = app.buttons["moreTools"].firstMatch
    XCTAssertTrue(app.tabBars.buttons.firstMatch.waitForExistence(timeout: 10))
    for _ in 0..<6 where !tools.isHittable { app.swipeUp() }
    XCTAssertTrue(tools.isHittable)
    tools.tap()
    XCTAssertTrue(app.buttons["record"].firstMatch.waitForExistence(timeout: 6))
    XCTAssertTrue(app.buttons["record"].firstMatch.isHittable)
  }

  func testRussianCaptureTools() {
    app.launchArguments = ["-isolated","-demo","-AppleLanguages","(ru)","-AppleLocale","ru_RU"]
    app.launch()
    openCaptureTools()
    XCTAssertTrue(app.navigationBars["Другие инструменты"].exists)
    XCTAssertTrue(app.buttons["write"].firstMatch.isHittable)
    XCTAssertTrue(app.buttons["quickStart"].firstMatch.exists)
    captureStrategy("ru-Tools")
    let plan = app.buttons["План выходных"].firstMatch
    for _ in 0..<3 where !plan.isHittable { app.swipeUp() }
    plan.tap()
    XCTAssertTrue(app.navigationBars["Выходные"].waitForExistence(timeout: 6))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.buttons["write"].firstMatch.waitForExistence(timeout: 6))
    app.buttons["write"].firstMatch.tap()
    XCTAssertTrue(app.buttons["saveEntry"].firstMatch.waitForExistence(timeout: 6))
  }

  func testRecording() throws {
    try XCTSkipUnless(
      ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] == "Inner12",
      "Requires Inner12 with microphone permission")
    app.launchArguments.append("-demo")
    app.launch()
    openCaptureTools()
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
    app.launch()
    openCaptureTools()
    app.buttons["Library"].firstMatch.tap()
    XCTAssertTrue(app.buttons["Episodes"].waitForExistence(timeout: 8))
    app.buttons["Episodes"].tap()
    let bookmark = app.buttons["episodeBookmark"].firstMatch
    XCTAssertTrue(bookmark.waitForExistence(timeout: 5))
    bookmark.tap()
    let saved = app.switches["Saved only"].firstMatch
    saved.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
    let filtered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"),
      object: app.buttons.matching(identifier: "episodeBookmark"))
    XCTAssertEqual(XCTWaiter.wait(for: [filtered], timeout: 5), .completed)
    XCTAssertEqual(app.buttons.matching(identifier: "episodeBookmark").count, 1)
  }
  func testDemo() {
    app.launchArguments.append("-demo")
    app.launch()
    for tab in ["Capture", "Journal", "Discover", "Experiments"] {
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
