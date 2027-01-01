import Foundation
import SwiftData

// Frozen v1 transfer schema. Keep transient permissions, server keys, device lock
// and notification authorization on their own device.
struct JournalSnapshot: Codable {
  let userProfiles: [UserProfileRow]
  let settings: [AppSettingsRow]
  let dailyCheckIns: [DailyCheckInRow]
  let entries: [JournalEntryRow]
  let memories: [PersonalMemoryRow]
  let behavioralExperiments: [BehavioralExperimentRow]
  let weeklyReports: [WeeklyReportRow]
  let podcastEpisodes: [PodcastEpisodeRow]
  let weekendPlans: [WeekendPlanRow]
  let knowledgeItems: [KnowledgeItemRow]

  @MainActor init(_ db: ModelContext) throws {
    userProfiles = try db.fetch(FetchDescriptor<UserProfile>()).map(UserProfileRow.init)
    settings = try db.fetch(FetchDescriptor<AppSettings>()).map(AppSettingsRow.init)
    dailyCheckIns = try db.fetch(FetchDescriptor<DailyCheckIn>()).map(DailyCheckInRow.init)
    entries = try db.fetch(FetchDescriptor<JournalEntry>()).map(JournalEntryRow.init)
    memories = try db.fetch(FetchDescriptor<PersonalMemory>()).map(PersonalMemoryRow.init)
    behavioralExperiments = try db.fetch(FetchDescriptor<BehavioralExperiment>()).map(BehavioralExperimentRow.init)
    weeklyReports = try db.fetch(FetchDescriptor<WeeklyReport>()).map(WeeklyReportRow.init)
    podcastEpisodes = try db.fetch(FetchDescriptor<PodcastEpisode>()).map(PodcastEpisodeRow.init)
    weekendPlans = try db.fetch(FetchDescriptor<WeekendPlan>()).map(WeekendPlanRow.init)
    knowledgeItems = try db.fetch(FetchDescriptor<KnowledgeItem>()).map(KnowledgeItemRow.init)
  }

  struct UserProfileRow: Codable {
    let id: UUID
    let created: Date
    let name: String
    let hobbies: String
    let work: String
    let relaxation: String
    let favorites: String
    let pinnedGoalID: UUID?
    let pinnedGoalTitle: String?
    let goals: [String]
    let challenges: [String]
    let interests: [String]
    let wake: Int
    let bed: Int
    let start: Int
    let end: Int
    let schedule: Bool
    let ready: Bool

    init(_ item: UserProfile) {
      id = item.id
      created = item.created
      name = item.name
      hobbies = item.hobbies
      work = item.work
      relaxation = item.relaxation
      favorites = item.favorites
      pinnedGoalID = item.pinnedGoalID
      pinnedGoalTitle = item.pinnedGoalTitle
      goals = item.goals
      challenges = item.challenges
      interests = item.interests
      wake = item.wake
      bed = item.bed
      start = item.start
      end = item.end
      schedule = item.schedule
      ready = item.ready
    }

    func restore(into item: UserProfile = UserProfile()) -> UserProfile {
      item.id = id
      item.created = created
      item.name = name
      item.hobbies = hobbies
      item.work = work
      item.relaxation = relaxation
      item.favorites = favorites
      item.pinnedGoalID = pinnedGoalID
      item.pinnedGoalTitle = pinnedGoalTitle
      item.goals = goals
      item.challenges = challenges
      item.interests = interests
      item.wake = wake
      item.bed = bed
      item.start = start
      item.end = end
      item.schedule = schedule
      item.ready = ready
      return item
    }
  }

  struct AppSettingsRow: Codable {
    let id: UUID
    let created: Date
    let lang: String
    let theme: Int
    let retain: Bool
    let dismissed: String
    let hideFeed: Bool?
    let useModel: Bool?

    init(_ item: AppSettings) {
      id = item.id
      created = item.created
      lang = item.lang
      theme = item.theme
      retain = item.retain
      dismissed = item.dismissed
      hideFeed = item.hideFeed
      useModel = item.useModel
    }

    func restore(into item: AppSettings = AppSettings()) -> AppSettings {
      item.id = id
      item.created = created
      item.lang = lang
      item.theme = theme
      item.retain = retain
      item.dismissed = dismissed
      item.hideFeed = hideFeed
      item.useModel = useModel
      return item
    }
  }

  struct DailyCheckInRow: Codable {
    let id: UUID
    let created: Date
    let day: String
    let values: [Int]
    let sleep: Double
    let contextNote: String?
    let walked: Bool?

    init(_ item: DailyCheckIn) {
      id = item.id
      created = item.created
      day = item.day
      values = item.values
      sleep = item.sleep
      contextNote = item.contextNote
      walked = item.walked
    }

    func restore(into item: DailyCheckIn = DailyCheckIn()) -> DailyCheckIn {
      item.id = id
      item.created = created
      item.day = day
      item.values = values
      item.sleep = sleep
      item.contextNote = contextNote
      item.walked = walked
      return item
    }
  }

  struct JournalEntryRow: Codable {
    let id: UUID
    let created: Date
    let followUpTo: UUID?
    let situation: Bool?
    let hasPhoto: Bool?
    let actionText: String?
    let expectation: String?
    let originLabel: String?
    let revisit: Date?
    let completedOn: Date?
    let pausedOn: Date?
    let comparison: String?
    let effect: String?
    let excludeStats: Bool?
    let bodyText: String
    let prompt: String
    let tags: [String]
    let mood: Int
    let favorite: Bool
    let goalID: UUID?
    let goalTitle: String?
    let goalKind: String?
    let pastID: UUID?
    let rejectedPast: [UUID]?
    let hidePast: Bool?
    let broughtJoy: Bool?
    let draft: Bool
    let audio: JournalAudioRow?
    let reflection: AIReflectionRow?

    init(_ item: JournalEntry) {
      id = item.id
      created = item.created
      followUpTo = item.followUpTo
      situation = item.situation
      hasPhoto = item.hasPhoto
      actionText = item.actionText
      expectation = item.expectation
      originLabel = item.originLabel
      revisit = item.revisit
      completedOn = item.completedOn
      pausedOn = item.pausedOn
      comparison = item.comparison
      effect = item.effect
      excludeStats = item.excludeStats
      bodyText = item.bodyText
      prompt = item.prompt
      tags = item.tags
      mood = item.mood
      favorite = item.favorite
      goalID = item.goalID
      goalTitle = item.goalTitle
      goalKind = item.goalKind
      pastID = item.pastID
      rejectedPast = item.rejectedPast
      hidePast = item.hidePast
      broughtJoy = item.broughtJoy
      draft = item.draft
      audio = item.audio.map(JournalAudioRow.init)
      reflection = item.reflection.map(AIReflectionRow.init)
    }

    func restore(into item: JournalEntry = JournalEntry()) -> JournalEntry {
      item.id = id
      item.created = created
      item.followUpTo = followUpTo
      item.situation = situation
      item.hasPhoto = hasPhoto
      item.actionText = actionText
      item.expectation = expectation
      item.originLabel = originLabel
      item.revisit = revisit
      item.completedOn = completedOn
      item.pausedOn = pausedOn
      item.comparison = comparison
      item.effect = effect
      item.excludeStats = excludeStats
      item.bodyText = bodyText
      item.prompt = prompt
      item.tags = tags
      item.mood = mood
      item.favorite = favorite
      item.goalID = goalID
      item.goalTitle = goalTitle
      item.goalKind = goalKind
      item.pastID = pastID
      item.rejectedPast = rejectedPast
      item.hidePast = hidePast
      item.broughtJoy = broughtJoy
      item.draft = draft
      item.audio = audio.map { $0.restore() }
      item.reflection = reflection.map { $0.restore() }
      return item
    }
  }

  struct JournalAudioRow: Codable {
    let id: UUID
    let created: Date
    let file: String
    let duration: Double

    init(_ item: JournalAudio) {
      id = item.id
      created = item.created
      file = item.file
      duration = item.duration
    }

    func restore(into item: JournalAudio = JournalAudio()) -> JournalAudio {
      item.id = id
      item.created = created
      item.file = file
      item.duration = duration
      return item
    }
  }

  struct AIReflectionRow: Codable {
    let id: UUID
    let created: Date
    let summary: String
    let observation: String
    let question: String
    let action: String
    let danger: Bool
    let local: Bool

    init(_ item: AIReflection) {
      id = item.id
      created = item.created
      summary = item.summary
      observation = item.observation
      question = item.question
      action = item.action
      danger = item.danger
      local = item.local
    }

    func restore(into item: AIReflection = AIReflection()) -> AIReflection {
      item.id = id
      item.created = created
      item.summary = summary
      item.observation = observation
      item.question = question
      item.action = action
      item.danger = danger
      item.local = local
      return item
    }
  }

  struct PersonalMemoryRow: Codable {
    let id: UUID
    let created: Date
    let statement: String
    let category: Int
    let sources: [UUID]
    let confirmed: Bool
    let updated: Date

    init(_ item: PersonalMemory) {
      id = item.id
      created = item.created
      statement = item.statement
      category = item.category
      sources = item.sources
      confirmed = item.confirmed
      updated = item.updated
    }

    func restore(into item: PersonalMemory = PersonalMemory()) -> PersonalMemory {
      item.id = id
      item.created = created
      item.statement = statement
      item.category = category
      item.sources = sources
      item.confirmed = confirmed
      item.updated = updated
      return item
    }
  }

  struct BehavioralExperimentRow: Codable {
    let id: UUID
    let created: Date
    let title: String
    let detail: String
    let hypothesis: String
    let days: Int
    let metric: Int
    let assessment: String
    let decision: String
    let logs: [ExperimentLogRow]

    init(_ item: BehavioralExperiment) {
      id = item.id
      created = item.created
      title = item.title
      detail = item.detail
      hypothesis = item.hypothesis
      days = item.days
      metric = item.metric
      assessment = item.assessment
      decision = item.decision
      logs = item.logs.map(ExperimentLogRow.init)
    }

    func restore(into item: BehavioralExperiment = BehavioralExperiment()) -> BehavioralExperiment {
      item.id = id
      item.created = created
      item.title = title
      item.detail = detail
      item.hypothesis = hypothesis
      item.days = days
      item.metric = metric
      item.assessment = assessment
      item.decision = decision
      item.logs = logs.map { $0.restore() }
      return item
    }
  }

  struct ExperimentLogRow: Codable {
    let id: UUID
    let created: Date
    let day: String
    let done: Bool
    let note: String

    init(_ item: ExperimentLog) {
      id = item.id
      created = item.created
      day = item.day
      done = item.done
      note = item.note
    }

    func restore(into item: ExperimentLog = ExperimentLog()) -> ExperimentLog {
      item.id = id
      item.created = created
      item.day = day
      item.done = done
      item.note = note
      return item
    }
  }

  struct WeeklyReportRow: Codable {
    let id: UUID
    let created: Date
    let end: Date
    let text: String
    let sources: [UUID]

    init(_ item: WeeklyReport) {
      id = item.id
      created = item.created
      end = item.end
      text = item.text
      sources = item.sources
    }

    func restore(into item: WeeklyReport = WeeklyReport()) -> WeeklyReport {
      item.id = id
      item.created = created
      item.end = end
      item.text = text
      item.sources = sources
      return item
    }
  }

  struct PodcastEpisodeRow: Codable {
    let id: UUID
    let created: Date
    let end: Date
    let script: String
    let lang: String
    let sources: [UUID]

    init(_ item: PodcastEpisode) {
      id = item.id
      created = item.created
      end = item.end
      script = item.script
      lang = item.lang
      sources = item.sources
    }

    func restore(into item: PodcastEpisode = PodcastEpisode()) -> PodcastEpisode {
      item.id = id
      item.created = created
      item.end = end
      item.script = script
      item.lang = lang
      item.sources = sources
      return item
    }
  }

  struct WeekendPlanRow: Codable {
    let id: UUID
    let created: Date
    let goal: String
    let feedback: String
    let activities: [WeekendActivityRow]

    init(_ item: WeekendPlan) {
      id = item.id
      created = item.created
      goal = item.goal
      feedback = item.feedback
      activities = item.activities.map(WeekendActivityRow.init)
    }

    func restore(into item: WeekendPlan = WeekendPlan()) -> WeekendPlan {
      item.id = id
      item.created = created
      item.goal = goal
      item.feedback = feedback
      item.activities = activities.map { $0.restore() }
      return item
    }
  }

  struct WeekendActivityRow: Codable {
    let id: UUID
    let created: Date
    let title: String
    let slot: Int
    let done: Bool

    init(_ item: WeekendActivity) {
      id = item.id
      created = item.created
      title = item.title
      slot = item.slot
      done = item.done
    }

    func restore(into item: WeekendActivity = WeekendActivity()) -> WeekendActivity {
      item.id = id
      item.created = created
      item.title = title
      item.slot = slot
      item.done = done
      return item
    }
  }

  struct KnowledgeItemRow: Codable {
    let id: UUID
    let created: Date
    let title: String
    let content: String
    let url: String
    let kind: String
    let origin: String
    let saved: Bool
    let read: Bool
    let result: String

    init(_ item: KnowledgeItem) {
      id = item.id
      created = item.created
      title = item.title
      content = item.content
      url = item.url
      kind = item.kind
      origin = item.origin
      saved = item.saved
      read = item.read
      result = item.result
    }

    func restore(into item: KnowledgeItem = KnowledgeItem()) -> KnowledgeItem {
      item.id = id
      item.created = created
      item.title = title
      item.content = content
      item.url = url
      item.kind = kind
      item.origin = origin
      item.saved = saved
      item.read = read
      item.result = result
      return item
    }
  }
}
