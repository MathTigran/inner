import SwiftData
import SwiftUI

struct DayLink: View {
  @Environment(Store.self) private var s
  @Query private var entries: [JournalEntry]
  let day: Date
  init(day: Date, allowYesterday: Bool = false) {
    self.day = day.midnight
    let start = day.midnight.adding(days: allowYesterday ? -1 : 0), end = day.midnight.adding(days: 1)
    _entries = Query(filter: #Predicate<JournalEntry> {
      !$0.draft && ($0.excludeStats == nil || $0.excludeStats == false) && $0.created >= start && $0.created < end
    })
  }
  var body: some View {
    if let latest = entries.map(\.created).max() {
      let date = latest.midnight
      let count = entries.filter { $0.created.midnight == date }.count
      NavigationLink { DayPage(day: date) } label: {
        HStack(spacing: 12) {
          Image(systemName: "sun.horizon.fill").font(.title2).foregroundStyle(Color.pine)
          VStack(alignment: .leading, spacing: 4) {
            Text(s.t(date == day ? "My day" : "Yesterday in review")).font(.headline)
            Text(String(format: s.t("Entries together · %d"), count))
              .font(.subheadline).foregroundStyle(.secondary)
          }
          Spacer()
          Image(systemName: "chevron.right").font(.footnote.bold())
        }.tile(.apricot)
      }.buttonStyle(.plain).accessibilityIdentifier("openDay")
    }
  }
}

struct DayPage: View {
  @Environment(Store.self) private var s
  @State var day: Date
  @State private var adding = false
  var body: some View {
    Page {
      HStack {
        Button { day = day.midnight.adding(days: -1) } label: {
          Image(systemName: "chevron.left").frame(width: 44, height: 44)
        }.accessibilityLabel(s.t("Previous day"))
        Spacer()
        DatePicker(s.t("Date"), selection: $day, in: ...Date(), displayedComponents: .date)
          .labelsHidden().environment(\.locale, s.locale)
        Spacer()
        Button { day = day.midnight.adding(days: 1) } label: {
          Image(systemName: "chevron.right").frame(width: 44, height: 44)
        }.accessibilityLabel(s.t("Next day")).disabled(day.midnight >= Date().midnight)
      }
      DayContent(day: day.midnight).id(day.midnight)
    }.navigationTitle(s.t("My day")).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if cal.isDateInToday(day) {
          ToolbarItem(placement: .primaryAction) {
            Button { adding = true } label: { Image(systemName: "square.and.pencil") }
              .accessibilityLabel(s.t("Private note")).accessibilityIdentifier("addToDay")
          }
        }
      }
      .sheet(isPresented: $adding) { PrivateVentSheet() }
  }
}

private struct DayContent: View {
  @Environment(Store.self) private var s
  @Query private var entries: [JournalEntry]
  @Query private var checkIns: [DailyCheckIn]
  let day: Date
  @State private var planning = false
  @State private var idea = ""
  @State private var failed = false

  init(day: Date) {
    self.day = day
    let week = day.adding(days: -7), end = day.adding(days: 1), cut = day.adding(days: 2)
    let absent = Date.distantPast
    let key = day.key, previous = day.adding(days: -1).key
    _entries = Query(filter: #Predicate<JournalEntry> {
      !$0.draft && ($0.excludeStats == nil || $0.excludeStats == false) &&
      (($0.created >= week && $0.created < end) || (($0.revisit ?? absent) >= end && ($0.revisit ?? absent) < cut))
    })
    _checkIns = Query(filter: #Predicate<DailyCheckIn> { $0.day == key || $0.day == previous })
  }

  private func quote(_ note: JournalEntry) -> String {
    if let text = note.bodyText.cleaned { return String(text.prefix(160)) }
    if let rating = note.benefit { return s.t(rating.label) }
    if let result = note.difference { return s.t(result.label) }
    return note.tags.first ?? s.t(note.hasPhoto == true ? "Photo" : "Voice note")
  }

  private func link(_ note: JournalEntry) -> some View {
    NavigationLink { EntryDetail(j: note) } label: {
      Text(quote(note)).lineLimit(2).multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
  }

  @ViewBuilder private func recap(_ review: DayReview, _ check: DailyCheckIn?) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      if let current = check?.values.first,
         let previous = checkIns.first(where: { $0.day != day.key })?.values.first {
        Label(s.t("Mood · previous day → this day"), systemImage: "circle.lefthalf.filled").font(.headline)
        Text(s.moodName(previous) + " → " + s.moodName(current)).font(.title3.bold().monospacedDigit())
      } else if let mood = check?.values.first {
        Label(s.t("Mood") + " · " + s.moodName(mood), systemImage: "circle.lefthalf.filled").font(.headline)
      } else if let first = review.notes.first {
        Label(s.t("First moment"), systemImage: "sunrise").font(.headline)
        link(first)
      }
      if let word = review.recurring {
        Divider()
        DisclosureGroup {
          ForEach(review.mentions) { item in link(item) }
          if !review.earlier.isEmpty {
            Text(s.t("Same word in the previous seven days")).font(.caption).foregroundStyle(.secondary)
            ForEach(review.earlier) { item in
              Text(s.date(item.created)).font(.caption.bold())
              link(item)
            }
          }
        } label: {
          Label(String(format: s.t("“%@” in %d entries"), word, review.mentions.count),
                systemImage: "text.quote").font(.headline)
        }.accessibilityIdentifier("dayRepeated")
      } else if let last = review.highlight ?? review.notes.last, review.notes.count > 1 || check != nil {
        Divider()
        Label(s.t(last.broughtJoy == true ? "A moment of joy" : "Latest moment"), systemImage: "bookmark")
          .font(.headline)
        link(last)
      }
      if cal.isDateInToday(day) {
        Divider()
        if let plan = review.tomorrow {
          Label(s.t("Revisit tomorrow"), systemImage: "calendar").font(.headline)
          link(plan).accessibilityIdentifier("tomorrowPlan")
        } else {
          Button { planning = true } label: {
            Label(s.t("One thing to try tomorrow"), systemImage: "plus.circle").font(.headline)
              .frame(minHeight: 44)
          }.accessibilityIdentifier("planTomorrow")
        }
      }
    }.tile(.mintWash)
  }

  var body: some View {
    let report = DayReview(entries: entries, day: day)
    let check = checkIns.first { $0.day == day.key }
    if report.notes.isEmpty && check == nil {
      ContentUnavailableView(s.t("A quiet day"), systemImage: "sun.horizon",
                             description: Text(s.t("No need to fill in the gaps.")))
    } else {
      recap(report, check)
        .sheet(isPresented: $planning) {
          NavigationStack {
            Form {
              Section {
                TextField(s.t("One small step"), text: $idea, axis: .vertical)
                  .lineLimit(2...5).accessibilityIdentifier("tomorrowText")
              } footer: {
                Text(s.t("Saved as an experiment to revisit tomorrow at 18:00. No notification."))
              }
              if failed { Text(s.t("Could not save. Please retry.")) }
            }.navigationTitle(s.t("Tomorrow")).navigationBarTitleDisplayMode(.inline)
              .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(s.t("Cancel")) { planning = false } }
                ToolbarItem(placement: .confirmationAction) {
                  Button(s.t("Save")) {
                    do { try s.planTomorrow(idea); idea = ""; planning = false }
                    catch { failed = true }
                  }.disabled(idea.cleaned == nil).accessibilityIdentifier("saveTomorrow")
                }
              }
          }.presentationDetents([.medium, .large])
        }
      if let note = check?.contextNote {
        VStack(alignment: .leading, spacing: 6) {
          Text(s.t("Daily check-in")).font(.headline)
          Text(note)
        }
      }
      if !report.notes.isEmpty {
        Text(s.t("In your own words")).font(.title2.bold())
        Text(s.t("Tap the sun on a moment that brought you joy.")).font(.subheadline).foregroundStyle(Color.pine)
        ForEach(report.notes) { item in
          HStack(alignment: .top) {
            NavigationLink { EntryDetail(j: item) } label: {
              VStack(alignment: .leading, spacing: 6) {
                HStack {
                  Text(item.created, style: .time)
                  if item.audio != nil { Image(systemName: "waveform") }
                  if item.hasPhoto == true { Image(systemName: "photo") }
                  if item.mood > 0 { Text(s.t("Mood") + " · " + s.moodName(item.mood)) }
                }.font(.caption.bold()).foregroundStyle(Color.pine)
                Text(quote(item)).lineLimit(5)
                if !item.tags.isEmpty { Text(item.tags.joined(separator: " · ")).font(.caption) }
              }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("daySource")
            JoyButton(entry: item)
          }
          Divider()
        }
      }
    }
  }
}

struct JoyButton: View {
  @Environment(Store.self) private var s
  let entry: JournalEntry
  var body: some View {
    let marked = entry.broughtJoy == true
    Button {
      _ = s.updateDecision(entry) { entry.broughtJoy = marked ? nil : true }
    } label: {
      Image(systemName: marked ? "sun.max.fill" : "sun.max").font(.title2)
        .foregroundStyle(marked ? Color.ink : Color.pine)
        .frame(width: 44, height: 44).background(marked ? Color.apricot : Color.clear, in: Circle())
    }.accessibilityLabel(s.t(marked ? "Remove joy mark" : "This brought me joy"))
      .accessibilityAddTraits(marked ? .isSelected : []).accessibilityIdentifier("markJoy")
  }
}
