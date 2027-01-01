import SwiftUI
#if canImport(FoundationModels) && compiler(>=6.2)
import FoundationModels
#endif

// Only eligible interpretations may be selected. The model never handles note
// content, identifiers, denominators or user-visible claims.
enum ReflectionLens: String, CaseIterable {
  case mixed, gaps, repeatable, change
  var question: String {
    switch self {
    case .mixed: return "What was different on the days it helped?"
    case .gaps: return "Is there anything you want to check before rating the other attempts?"
    case .repeatable: return "What would you keep the same next time?"
    case .change: return "Would you change something or leave this idea here?"
    }
  }
  static func supported(by data: Evidence) -> [ReflectionLens] {
    var options: [ReflectionLens] = []
    if data.helped > 0 && data.helped < data.rated { options.append(.mixed) }
    if data.pending > 0 { options.append(.gaps) }
    if data.helped > 0 { options.append(.repeatable) }
    if data.helped < data.rated { options.append(.change) }
    return options
  }
  static func select(for data: Evidence) async -> (ReflectionLens?, Bool) {
    let choices = supported(by: data)
    #if canImport(FoundationModels) && compiler(>=6.2)
    if #available(iOS 26.0,*), choices.count > 1, SystemLanguageModel.default.isAvailable {
      let prompt = """
      Choose the most useful reflection lens for anonymous experiment ratings.
      mixed = explore differences, gaps = clarify uncertain results,
      repeatable = consider repeating, change = consider changing or stopping.
      Helpful: \(data.helped), not helpful: \(data.rated-data.helped), uncertain: \(data.pending).
      Return exactly one of these words: \(choices.map(\.rawValue).joined(separator: ", ")).
      """
      if let answer = try? await LanguageModelSession().respond(to: prompt),
         let lens = ReflectionLens(rawValue: answer.content.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()),
         choices.contains(lens) { return (lens,true) }
    }
    #endif
    return (choices.first,false)
  }
}

struct GroundedReflection: View {
  @Environment(Store.self) var s
  let data: Evidence
  @State private var show = false
  @State private var lens: ReflectionLens?
  @State private var usedModel = false
  var body: some View {
    DisclosureGroup(s.t("A question to consider"), isExpanded: $show) {
      if let lens {
        VStack(alignment: .leading, spacing: 8) {
          Text(s.t(lens.question))
          Text(s.t(usedModel ? "Selected on this device by AI from your ratings" : "Based on your ratings"))
            .font(.footnote).foregroundStyle(.secondary)
        }.padding(.top, 8)
      } else { ProgressView() }
    }.task(id: [show, s.settings.useModel == true]) {
      if s.settings.useModel != true {
        lens = ReflectionLens.supported(by: data).first
        usedModel = false
        return
      }
      guard show, !usedModel else { return }
      let response = await ReflectionLens.select(for: data)
      guard !Task.isCancelled else { return }
      lens = response.0
      usedModel = response.1
    }
  }
}
