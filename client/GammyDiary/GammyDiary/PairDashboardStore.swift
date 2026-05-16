import Combine
import Foundation
import Supabase
import SwiftUI

struct PairDashboardCacheRow {
  let response: PairDashboardSnapshot
  let fetchedAt: Date
}

@MainActor
final class PairDashboardStore: ObservableObject {
  @Published private(set) var cache: [UUID: PairDashboardCacheRow] = [:]
  @Published private(set) var errors: [UUID: String] = [:]
  @Published private(set) var loadingPairIds: Set<UUID> = []

  var preferCacheMaxAge: TimeInterval = 120

  private var tasks: [UUID: Task<Void, Never>] = [:]

  func snapshot(for pairId: UUID) -> PairDashboardSnapshot? {
    cache[pairId]?.response
  }

  func error(for pairId: UUID) -> String? {
    errors[pairId]
  }

  func isLoading(pairId: UUID) -> Bool {
    loadingPairIds.contains(pairId)
  }

  func loadIfNeeded(session: Session, pairId: UUID) async {
    if let entry = cache[pairId] {
      let age = Date().timeIntervalSince(entry.fetchedAt)
      if age < preferCacheMaxAge { return }
    }
    await fetch(session: session, pairId: pairId)
  }

  func forceRefresh(session: Session, pairId: UUID) async {
    await fetch(session: session, pairId: pairId)
  }

  func clear(pairId: UUID) {
    cache.removeValue(forKey: pairId)
    errors.removeValue(forKey: pairId)
  }

  private func fetch(session: Session, pairId: UUID) async {
    if let running = tasks[pairId] {
      await running.value
      return
    }
    let job = Task {
      loadingPairIds.insert(pairId)
      defer {
        loadingPairIds.remove(pairId)
        tasks.removeValue(forKey: pairId)
      }
      do {
        let response = try await APIClient.fetchDashboard(session: session, pairId: pairId)
        cache[pairId] = PairDashboardCacheRow(response: response, fetchedAt: Date())
        errors.removeValue(forKey: pairId)
      } catch {
        if cache[pairId] == nil {
          errors[pairId] = error.localizedDescription
        }
      }
    }
    tasks[pairId] = job
    await job.value
  }
}
