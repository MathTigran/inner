import SwiftData
import SwiftUI

let feelings = ["Rested", "Energized", "Inspired", "Connected", "Organized", "Mentally refreshed"]
let activities = [
  "Enjoy a slow breakfast", "Walk outside", "Visit a new place", "Call a friend",
  "Prepare Monday's desk", "Spend an hour offline", "Read your weekly reflection",
]
let slots = ["Saturday morning", "Saturday afternoon", "Sunday morning", "Sunday evening"]
extension Store {
  func plan(goal: String) -> WeekendPlan {
    let p = WeekendPlan()
    p.goal = goal
    let last = db.all(WeekendPlan.self).max { $0.created < $1.created }
    let tired = db.all(JournalEntry.self).contains {
      !$0.isPrivateOnly && !$0.draft && $0.created > Date().adding(days: -5)
        && ($0.bodyText.localizedCaseInsensitiveContains("tired") || $0.bodyText.contains("устал"))
    }
    let first = feelings.firstIndex(of: goal) ?? 0
    let quiet = tired || last?.feedback == "No" || goal == feelings[0] || goal == feelings[5]
    let personal = quiet ? profile.relaxation : profile.hobbies
    for (i, n) in [first, tired ? 5 : 3, last?.feedback == "No" ? 0 : 1, 6].enumerated() {
      let a = WeekendActivity()
      a.slot = i
      a.title = t(activities[n])
      if i == 1 || i == 2 {
        let ideas = (i == 1 ? personal : profile.favorites)
          .components(separatedBy: CharacterSet(charactersIn: ",;\n"))
          .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
          .filter { !$0.isEmpty }
        if let idea = ideas.first {
          a.title = t(i == 1 ? "Make time for" : "Enjoy") + " · " + idea
        }
      }
      p.activities.append(a)
    }
    return p
  }
}
struct Weekend: View {
  @Environment(Store.self) var s
  @Query(sort: \WeekendPlan.created, order: .reverse) var plans: [WeekendPlan]
  @State private var goal = feelings[0]
  var body: some View {
    Page {
      Text(s.t("How would you like to feel on Monday?")).font(.title2.bold())
      Picker(s.t("Goal"), selection: $goal) {
        ForEach(feelings, id: \.self) { f in Text(s.t(f)).tag(f) }
      }
      Button(s.t("Save new plan")) {
        s.db.insert(s.plan(goal: goal))
        s.save()
      }.primaryAction()
      ForEach(plans) { p in PlanView(plan: p) }
    }.navigationTitle(s.t("Weekend"))
  }
}
struct PlanView: View {
  @Environment(Store.self) var s
  @Bindable var plan: WeekendPlan
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(s.t(plan.goal) + " · " + s.date(plan.created)).font(.headline)
      ForEach(slots.indices, id: \.self) { i in
        HStack {
          Text(s.t(slots[i])).font(.subheadline.bold())
          Spacer()
          Button {
            let a = WeekendActivity()
            a.slot = i
            plan.activities.append(a)
            s.save()
          } label: {
            Image(systemName: "plus.circle")
          }.accessibilityLabel(s.t("Add"))
        }
        ForEach(plan.activities.filter { $0.slot == i }) { item in
          @Bindable var a = item
          Toggle(isOn: $a.done) { TextField(s.t("Activity"), text: $a.title, axis: .vertical) }
          HStack {
            Menu(s.t("Replace")) {
              ForEach(activities, id: \.self) { key in
                Button(s.t(key)) {
                  a.title = s.t(key)
                  a.done = false
                }
              }
            }
            Spacer()
            Remove(s.t("Delete")) {
              plan.activities.removeAll { $0.id == a.id }
              s.db.delete(a)
              s.save()
            }
          }.font(.footnote)
        }
      }
      Text(s.t("Did your weekend help you recover?"))
      Picker("", selection: $plan.feedback) {
        Text("–").tag("")
        Text(s.t("Yes")).tag("Yes")
        Text(s.t("No")).tag("No")
      }.pickerStyle(.segmented)
    }.tile()
  }
}
