import Foundation
import SwiftData

enum GoalMoment: String, CaseIterable {
  case step, obstacle, thought

  var label: String {
    switch self {
    case .step: return "A step forward"
    case .obstacle: return "An obstacle"
    case .thought: return "A reflection"
    }
  }

  var question: String {
    switch self {
    case .step: return "What moved you closer today?"
    case .obstacle: return "What got in the way?"
    case .thought: return "What are you noticing about this goal?"
    }
  }
}

struct PinnedGoal: Equatable {
  let id: UUID
  let title: String
}

extension UserProfile {
  var pin: PinnedGoal? {
    guard let id = pinnedGoalID, let title = pinnedGoalTitle?.cleaned else { return nil }
    return PinnedGoal(id: id, title: title)
  }
}

extension JournalEntry {
  var goalMoment: GoalMoment? { goalKind.flatMap(GoalMoment.init(rawValue:)) }

  // The title is part of the original journal context, even after a rename.
  func attach(_ moment: GoalMoment?, to goal: PinnedGoal?) {
    guard let goal, let moment else {
      goalID = nil
      goalTitle = nil
      goalKind = nil
      return
    }
    if goalID != goal.id || goalTitle == nil { goalTitle = goal.title }
    goalID = goal.id
    goalKind = moment.rawValue
  }
}

struct GoalHistory {
  let notes: [JournalEntry]
  let days: Int

  init(_ entries: [JournalEntry], goal: PinnedGoal, now: Date = .now) {
    notes = entries.filter {
      $0.goalID == goal.id && $0.goalMoment != nil && !$0.draft && !$0.isPrivateOnly && $0.created <= now
    }.sorted { $0.created > $1.created }
    days = Set(notes.map { $0.created.midnight }).count
  }

  func count(_ kind: GoalMoment) -> Int { notes.filter { $0.goalMoment == kind }.count }
}

extension Store {
  // nil explicitly unpins the goal. Clearing a text field must never do so.
  func saveGoal(_ title: String?) throws {
    let previous = (profile.pinnedGoalID, profile.pinnedGoalTitle)
    if let title {
      guard let text = title.cleaned else { throw CocoaError(.validationMissingMandatoryProperty) }
      profile.pinnedGoalID = profile.pinnedGoalID ?? UUID()
      profile.pinnedGoalTitle = text
    } else {
      profile.pinnedGoalID = nil
      profile.pinnedGoalTitle = nil
    }
    do { try db.save() }
    catch {
      (profile.pinnedGoalID, profile.pinnedGoalTitle) = previous
      throw error
    }
  }
}
