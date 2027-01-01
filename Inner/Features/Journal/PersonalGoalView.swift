import SwiftUI
import SwiftData

struct GoalPin: View {
  @Environment(Store.self) private var s
  @State private var editing = false

  var body: some View {
    if let goal = s.profile.pin {
      NavigationLink { GoalPage(goal: goal) } label: {
        HStack(spacing: 12) {
          Image(systemName: "target").font(.title2).foregroundStyle(Color.pine)
          VStack(alignment: .leading, spacing: 3) {
            Text(s.t("My goal")).font(.caption.weight(.semibold)).foregroundStyle(Color.pine)
            Text(goal.title).font(.headline).lineLimit(3).multilineTextAlignment(.leading)
              .accessibilityIdentifier("pinnedTitle")
          }
          Spacer(minLength: 0)
          Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.pine)
        }.padding(.horizontal, 16).padding(.vertical, 12)
          .background(Color.mintWash, in: RoundedRectangle(cornerRadius: 19))
      }.buttonStyle(.plain).accessibilityIdentifier("openGoal")
    } else {
      Button { editing = true } label: {
        Label(s.t("Set a personal goal"), systemImage: "target")
          .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
      }.accessibilityIdentifier("setGoal")
        .sheet(isPresented: $editing) { GoalEditor() }
    }
  }
}

private struct GoalEditor: View {
  @Environment(Store.self) private var s
  @Environment(\.dismiss) private var dismiss
  @State private var title = ""
  @State private var failed = false
  @FocusState private var focus: Bool

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField(s.t("For example, leave work at work"), text: $title, axis: .vertical)
            .lineLimit(2...6).focused($focus).accessibilityIdentifier("goalText")
        } header: {
          Text(s.t("What matters most to you right now?"))
        } footer: {
          Text(s.t("Visible on Capture and Journal. You choose which entries belong to this goal."))
        }
        if failed { Text(s.t("Could not save. Please retry.")) }
      }.navigationTitle(s.t("My goal")).navigationBarTitleDisplayMode(.inline)
        .onAppear { title = s.profile.pin?.title ?? ""; focus = true }
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button(s.t("Cancel")) { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button(s.t("Save")) {
              do { try s.saveGoal(title); dismiss() } catch { failed = true }
            }.disabled(title.cleaned == nil).accessibilityIdentifier("saveGoal")
          }
        }
    }.presentationDetents([.medium, .large])
  }
}

struct GoalPicker: View {
  @Environment(Store.self) private var s
  let goal: PinnedGoal
  @Binding var moment: GoalMoment?

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Label(goal.title, systemImage: "target").font(.subheadline.weight(.medium)).lineLimit(3)
      Picker(s.t("Link to my goal"), selection: $moment) {
        Text(s.t("Not linked")).tag(nil as GoalMoment?)
        ForEach(GoalMoment.allCases, id: \.self) { kind in
          Text(s.t(kind.label)).tag(Optional(kind))
        }
      }.pickerStyle(.menu).accessibilityIdentifier("goalPicker")
      if let moment {
        Text(s.t(moment.question)).font(.footnote).foregroundStyle(.secondary)
      }
    }
  }
}

struct EntryGoal: View {
  @Environment(Store.self) private var s
  let note: JournalEntry

  var body: some View {
    if let goal = s.profile.pin, note.goalID == nil || note.goalID == goal.id {
      if let original = note.goalTitle, original != goal.title {
        Text(s.t("My goal at the time") + " · " + original).font(.subheadline)
      }
      GoalPicker(goal: goal, moment: Binding(get: { note.goalMoment }, set: { choice in
        _ = s.updateDecision(note) { note.attach(choice, to: goal) }
      })).tile(.mintWash)
    } else if let title = note.goalTitle, let moment = note.goalMoment {
      VStack(alignment: .leading, spacing: 6) {
        Label(title, systemImage: "target").font(.headline)
        Text(s.t(moment.label))
        Remove(s.t("Unlink from goal")) {
          _ = s.updateDecision(note) { note.attach(nil, to: nil) }
        }
      }.tile(.mintWash)
    }
  }
}

private struct GoalPage: View {
  @Environment(Store.self) private var s
  @Environment(\.dismiss) private var dismiss
  @Query private var entries: [JournalEntry]
  @State private var editing = false
  @State private var writing = false
  @State private var confirming = false
  @State private var filter: GoalMoment?
  let goal: PinnedGoal

  init(goal: PinnedGoal) {
    self.goal = goal
    let id = goal.id
    _entries = Query(filter: #Predicate<JournalEntry> {
      $0.goalID == id && !$0.draft && ($0.excludeStats == nil || $0.excludeStats == false)
    }, sort: \.created, order: .reverse)
  }

  var body: some View {
    let history = GoalHistory(entries, goal: goal)
    Page {
      Text(s.profile.pin?.title ?? goal.title).font(.title.bold()).accessibilityIdentifier("goalTitle")
      Text(s.t("What helped, what got in the way, and what would you like to try next?"))
        .foregroundStyle(.secondary)
      Button { filter = nil; writing = true } label: {
        Label(s.t("Reflect on my goal"), systemImage: "square.and.pencil").frame(maxWidth: .infinity)
      }.primaryAction().accessibilityIdentifier("reflectGoal")
      if history.notes.isEmpty {
        Text(s.t("Link a new thought here or open an entry in Journal to connect it."))
          .font(.subheadline).foregroundStyle(.secondary)
      } else {
        VStack(alignment: .leading, spacing: 12) {
          Text(String(format: s.t("Linked notes: %d · Days: %d"), history.notes.count, history.days))
            .font(.headline).accessibilityIdentifier("goalCount")
          ForEach(GoalMoment.allCases, id: \.self) { kind in
            Button {
              filter = filter == kind ? nil : kind
            } label: {
              HStack {
                Image(systemName: filter == kind ? "checkmark.circle.fill" : "circle")
                Text(s.t(kind.label))
                Spacer()
                Text("\(history.count(kind))").monospacedDigit()
              }.frame(minHeight: 44)
            }.disabled(history.count(kind) == 0 && filter != kind)
              .accessibilityIdentifier("goalFilter-" + kind.rawValue)
          }
        }.tile(.mintWash)
        ForEach(history.notes.filter { filter == nil || $0.goalMoment == filter }) { item in
          NavigationLink { EntryDetail(j: item) } label: {
            VStack(alignment: .leading, spacing: 6) {
              Text(s.date(item.created) + " · " + s.t(item.goalMoment?.label ?? ""))
                .font(.caption.bold()).foregroundStyle(Color.pine)
              Text(item.bodyText.cleaned ?? item.tags.first ?? s.t(item.audio != nil ? "Voice note" : item.hasPhoto == true ? "Photo" : "Journal"))
                .lineLimit(3)
            }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
          }.buttonStyle(.plain).accessibilityIdentifier("goalSource")
        }
      }
      Text(s.t("The history shows linked entries only. Drafts and entries excluded from observations stay in Journal."))
        .font(.footnote).foregroundStyle(.secondary)
      Button(s.t("Unpin goal"), role: .destructive) { confirming = true }
        .accessibilityIdentifier("unpinGoal")
    }.navigationTitle(s.t("My goal")).navigationBarTitleDisplayMode(.inline)
      .toolbar { Button(s.t("Edit")) { editing = true }.accessibilityIdentifier("editGoal") }
      .sheet(isPresented: $editing) { GoalEditor() }
      .sheet(isPresented: $writing) { PrivateVentSheet(forGoal: true) }
      .onChange(of: history.notes.map(\.id)) { _, _ in
        if let filter, history.count(filter) == 0 { self.filter = nil }
      }
      .confirmationDialog(s.t("Unpin this goal? Linked notes and the original goal text will remain in Journal."),
                          isPresented: $confirming, titleVisibility: .visible) {
        Button(s.t("Unpin goal"), role: .destructive) {
          do { try s.saveGoal(nil); dismiss() }
          catch { s.message = s.t("Could not save. Please retry.") }
        }
      }
  }
}
