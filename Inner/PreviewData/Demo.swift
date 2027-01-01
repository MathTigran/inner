import SwiftData
import SwiftUI

extension Store {
  func seed() {
    let p = profile
    p.ready = true
    p.name = "Tigran"
    p.pinnedGoalTitle = t("Switch off after work")
    p.pinnedGoalID = UUID()
    p.work = t("Software development")
    p.hobbies = t("Photography, cycling")
    p.relaxation = t("A walk, reading")
    p.favorites = t("Jazz, fresh coffee")
    p.schedule = true
    p.goals = [goals[7], goals[8]]
    p.challenges = [challenges[0], challenges[7]]
    p.interests = ["AI", "Machine learning", "Entrepreneurship"]
    let notes = [
      "I left my phone in the hallway and studied machine learning before work.",
      "After work I was tired. A walk made the evening feel less rushed.",
      "Too many meetings at work. I kept scrolling instead of opening my notebook.",
      "A quiet morning helped me focus on my AI prototype.",
      "I wrote down one business idea and closed the laptop at six.",
      "Breakfast with friends gave me energy. No agenda until noon.",
      "A slow walk and a little reading. I want weekends like this.",
    ]
    var entries = [JournalEntry]()
    for i in 0..<21 {
      let d = Date().midnight.adding(days: i - 20)
      let index = (d.weekday + 5) % 7
      let c = DailyCheckIn()
      c.created = d
      c.day = d.key
      c.walked = [1, 3, 5, 6].contains(index)
      c.values = [
        [4, 3, 2, 4, 3, 5, 4][index], min(5, [3, 2, 1, 3, 2, 4, 4][index] + i / 10),
        [2, 4, 5, 2, 3, 1, 2][index], 2 + i % 4,
      ]
      c.sleep = 6 + Double((i + index) % 6) / 2
      db.insert(c)
      let j = JournalEntry()
      j.created = min(Date(), d.addingTimeInterval(68400))
      j.bodyText = t(notes[index])
      j.tags = [t(index < 5 ? "Work" : "Recovery")]
      if index == 1 || index == 2 { j.attach(index == 1 ? .step : .obstacle, to: p.pin) }
      j.mood = c.values[0]
      if [1, 5, 6].contains(index) { j.broughtJoy = true }
      j.favorite = i % 6 == 0
      j.draft = false
      db.insert(j)
      entries.append(j)
    }
    for index in [1, 3] {
      let m = PersonalMemory()
      m.statement = t(notes[index])
      m.category = index == 1 ? 3 : 8
      m.confirmed = true
      m.sources = entries.filter { $0.bodyText == m.statement }.map(\.id)
      db.insert(m)
    }
    for offset in [14, 2] {
      let x = BehavioralExperiment()
      x.created = Date().midnight.adding(days: -offset)
      x.title = t(offset == 2 ? morning : walk)
      x.detail = x.title
      x.hypothesis = t("I might have more energy.")
      x.decision = offset == 2 ? "" : "Keep it"
      db.insert(x)
      for i in 0..<min(offset, 7) where i != 4 {
        let l = ExperimentLog()
        l.created = x.created.adding(days: i)
        l.day = l.created.key
        l.done = true
        x.logs.append(l)
      }
    }
    let idea = JournalEntry()
    idea.draft = false
    idea.created = Date().midnight.adding(days: -6)
    idea.actionText = t("Walk for ten minutes after work")
    idea.bodyText = idea.actionText ?? ""
    idea.expectation = t("It might be easier to leave work behind.")
    idea.revisit = Date().midnight
    db.insert(idea)
    for (i, outcome) in [Benefit.helped, .unsure, .unhelpful, .helped].enumerated() {
      let attempt = JournalEntry()
      attempt.draft = false
      attempt.created = Date().adding(days: i - 5)
      attempt.followUpTo = idea.id
      attempt.effect = outcome.rawValue
      attempt.bodyText = t(["I felt ready to read.", "I was still thinking about the call.", "The street was too noisy.", "I enjoyed the quiet path home."][i])
      db.insert(attempt)
    }
    for offset in [7, 0] { makeWeek(end: Date().adding(days: -offset)) }
    for card in cards.prefix(2) {
      let item = KnowledgeItem()
      item.kind = "card"
      item.title = card[0]
      db.insert(item)
    }
    db.insert(plan(goal: feelings[1]))
  }
}
