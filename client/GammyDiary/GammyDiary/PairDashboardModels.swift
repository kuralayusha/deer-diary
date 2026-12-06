import Foundation

/// `GET /api/pairs/{pairId}/dashboard` yanıtı (`keyDecodingStrategy = .convertFromSnakeCase`).
struct PairDashboardSnapshot: Decodable, Equatable {
  let asOf: String
  let timezone: String
  let pulseHintKey: String?
  let pulse: DashboardPulse?
  let currentStreak: DashboardCurrentStreak
  let sharedDays: DashboardSharedDays
  let emotionalSync: DashboardEmotionalSync
  let moodTrends: DashboardMoodTrends
  let thisMonth: DashboardThisMonth
}

struct DashboardPulse: Decodable, Equatable {
  let score: Int
  let weights: DashboardPulseWeights
  let components: DashboardPulseComponents
  let phraseKey: String
}

struct DashboardPulseWeights: Decodable, Equatable {
  let streak: Double
  let participation: Double
  let moodSync: Double
  let activity: Double
}

struct DashboardPulseComponents: Decodable, Equatable {
  let streak: Double
  let participation: Double
  let moodSync: Double
  let activity: Double
}

struct DashboardCurrentStreak: Decodable, Equatable {
  let days: Int
  let includesToday: Bool
}

struct DashboardSharedDays: Decodable, Equatable {
  let total: Int
  let bothWrote: Int
}

struct DashboardEmotionalSync: Decodable, Equatable {
  let allTime: DashboardSyncWindow
  let last30Days: DashboardSyncWindow
}

struct DashboardSyncWindow: Decodable, Equatable {
  let score: Double?
  let percentage: Int?
  let daysCounted: Int
}

struct DashboardMoodTrends: Decodable, Equatable {
  let stressedRelaxed: DashboardAxisTrend
  let sadHappy: DashboardAxisTrend
  let tiredEnergetic: DashboardAxisTrend
}

struct DashboardAxisTrend: Decodable, Equatable {
  let weeklySeries: [DashboardWeeklyTrendPoint]
  let currentPeriodAvg: Double?
  let previousPeriodAvg: Double?
  let delta: Double?
  let direction: String?
}

struct DashboardWeeklyTrendPoint: Decodable, Equatable {
  let weekStart: String
  let value: Double?
  let sampleCount: Int
}

struct DashboardThisMonth: Decodable, Equatable {
  let entriesCount: Int
  let photosCount: Int
  let windowStart: String
  let windowEnd: String
}
