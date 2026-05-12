import Combine
import Foundation
import Supabase
import SwiftUI

/// Önbellek satırı: modül içi `internal`; `fileprivate` olsaydı `@Published cache` ile erişim uyumsuz olurdu.
struct PairDiaryTimelineCacheRow {
  let response: DiaryTimelineResponse
  let fetchedAt: Date
}

/// Pair diary timeline için bellek içi önbellek + eşzamanlı istek birleştirme.
/// `NavigationStack` / sekme geri dönüşlerinde liste yeniden çekilmez (TTL içindeyse).
@MainActor
final class PairDiaryTimelineStore: ObservableObject {
  @Published private(set) var cache: [UUID: PairDiaryTimelineCacheRow] = [:]
  @Published private(set) var errors: [UUID: String] = [:]
  @Published private(set) var loadingPairIds: Set<UUID> = []

  /// Bu süreden yeni önbellek varsa `loadIfNeeded` ağ isteği yapmaz.
  var preferCacheMaxAge: TimeInterval = 120

  private var tasks: [UUID: Task<Void, Never>] = [:]

  func timeline(for pairId: UUID) -> DiaryTimelineResponse? {
    cache[pairId]?.response
  }

  func error(for pairId: UUID) -> String? {
    errors[pairId]
  }

  func isLoading(pairId: UUID) -> Bool {
    loadingPairIds.contains(pairId)
  }

  /// İlk yükleme veya TTL dolmuşsa çeker; aksi halde mevcut listeyi korur.
  func loadIfNeeded(session: Session, pairId: UUID) async {
    if let entry = cache[pairId] {
      let age = Date().timeIntervalSince(entry.fetchedAt)
      if age < preferCacheMaxAge { return }
    }
    await fetch(session: session, pairId: pairId)
  }

  /// Root seviyesinde çağrılır; Dear Diary sekmesi açılmadan ilk kartları belleğe alır.
  func prefetchInitialCards(session: Session, pairId: UUID) async {
    await loadIfNeeded(session: session, pairId: pairId)
  }

  /// Çekmece yenileme veya bildirim sonrası: her zaman sunucudan güncelle.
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
        let response = try await APIClient.getPairDiaryTimeline(session: session, pairId: pairId)
        cache[pairId] = PairDiaryTimelineCacheRow(response: response, fetchedAt: Date())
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
