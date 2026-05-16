import Foundation
import Supabase

enum APIClientError: LocalizedError {
  case invalidURL
  case http(Int, String?)

  var errorDescription: String? {
    switch self {
    case .invalidURL: return "Invalid API URL"
    case let .http(code, body): return "HTTP \(code): \(body ?? "")"
    }
  }
}

extension Notification.Name {
  /// API 401 veya geçersiz JWT (kullanıcı silinmiş vb.); `AuthViewModel` dinleyip çıkış yapar.
  static let gammySessionInvalid = Notification.Name("gammySessionInvalid")
  static let gammyTimelineNeedsRefresh = Notification.Name("gammyTimelineNeedsRefresh")
  /// `userInfo`: `entryDate` (`yyyy-MM-dd`), isteğe bağlı `viewerIanaTimezone` — karttan Create akışı.
  static let gammyOpenDiaryCreation = Notification.Name("gammyOpenDiaryCreation")
  /// Ardışık `/api/me` hatası veya benzeri; çıkış + girişte bilgilendirme modalı.
  static let gammyReloginRequired = Notification.Name("gammyReloginRequired")
}

enum GammyNotificationUserInfoKey {
  static let entryDate = "entryDate"
  static let viewerIanaTimezone = "viewerIanaTimezone"
}

struct MeResponse: Decodable {
  struct UserDTO: Decodable {
    let id: UUID?
    let email: String?
  }

  struct ProfileSettingsDTO: Decodable {
    let displayName: String?
    let language: String?
    let onboardingCompletedAt: String?
    let avatarUrl: String?
  }

  struct DiarySettingsForPairDTO: Decodable {
    let pairId: UUID?
    let defaultTimezone: String?
    let ownerMilestonesCompletedAt: String?
    let ownerDiaryPrefsCompletedAt: String?
  }

  struct ActivePairDTO: Decodable {
    let id: UUID
    let userAId: UUID
    let userBId: UUID
    let inviterUserId: UUID?
    let createdAt: String
    let isOwner: Bool
    let displayNameA: String?
    let displayNameB: String?
    let relationshipStartOn: String?
    let spotifyPlaylistName: String?
    let diarySettings: DiarySettingsForPairDTO?
    let pairSetupComplete: Bool
    let ownerMilestonesCompleted: Bool
    let ownerDiaryPrefsCompleted: Bool
  }

  let user: UserDTO?
  let profileSettings: ProfileSettingsDTO?
  let activePair: ActivePairDTO?
}

struct DiaryTimelineResponse: Decodable {
  let segments: [TimelineSegmentDTO]
  let viewerUserId: UUID
  let userAId: UUID
  let userBId: UUID
  let viewerIanaTimezone: String?
}

struct DiaryEntryDTO: Decodable {
  let id: UUID
  let pairId: UUID
  let entryDate: String
  let authorUserId: UUID
  let moodStressedRelaxed: Int
  let moodSadHappy: Int
  let moodTiredEnergetic: Int
  let photoDailyUrls: [String]
  let photoFoodUrls: [String]
  let photoOutfitUrls: [String]
  let journalHighlight: String?
  let journalLowlight: String?
  let journalDaily: String?
  let spotifyTrackUrl: String?
  let spotifyTrack: APIClient.SpotifyTrackSearchResult?
  let spotifyTrackTitle: String?
  let spotifyTrackArtist: String?
  let spotifyTrackAlbumName: String?
  let spotifyTrackArtworkUrl: String?
  let submittedAt: String
  let createdAt: String
  let updatedAt: String
}

struct DiaryEntriesListResponse: Decodable {
  let diaryEntries: [DiaryEntryDTO]
}

struct DiaryEntryResponse: Decodable {
  let diaryEntry: DiaryEntryDTO
}

struct DiaryEntryDetailResponse: Decodable {
  let date: String
  let canOpen: Bool
  let canViewPartnerContent: Bool
  let lockReason: String?
  let countdownSeconds: Int?
  let viewerUserId: UUID
  let partnerUserId: UUID
  let viewerDisplayName: String?
  let partnerDisplayName: String?
  let spotifyPlaylistId: String?
  let viewerEntry: DiaryEntryDTO?
  let partnerEntry: DiaryEntryDTO?
}

struct DiaryUploadSignResponse: Decodable {
  let bucket: String
  let objectPath: String
  let signedUploadUrl: String
  let token: String?
  let contentType: String
}

struct DiaryUploadResponse: Decodable {
  let bucket: String
  let objectPath: String
  let contentType: String
  let sizeBytes: Int
}

struct TimelineSegmentDTO: Decodable {
  let kind: String
  let date: String?
  let fromDate: String?
  let toDate: String?
  let gapDays: Int?
  let sideASubmitted: Bool?
  let sideBSubmitted: Bool?
  let submittedAtA: String?
  let submittedAtB: String?
  let unlockAt: String?
  let countdownSeconds: Int?
  let canOpen: Bool?
  let canViewPartnerContent: Bool?
  let lockReason: String?

  var segmentId: String {
    switch kind {
    case "day":
      return [
        "day",
        date ?? "",
        sideASubmitted == true ? "a1" : "a0",
        sideBSubmitted == true ? "b1" : "b0",
        canOpen == true ? "open1" : "open0",
        lockReason ?? "none",
        countdownSeconds.map(String.init) ?? "nocountdown",
      ].joined(separator: "-")
    case "gap": return "gap-\(fromDate ?? "")-\(toDate ?? "")"
    case "gap_collapsed":
      return "gap-collapsed-\(fromDate ?? "")-\(toDate ?? "")-\(gapDays.map(String.init) ?? "0")"
    default: return "\(kind)-\(date ?? fromDate ?? "")"
    }
  }
}

struct InvitePreviewResponse: Decodable {
  let valid: Bool
  let inviterDisplayName: String?
  let inviteeHasActivePair: Bool
}

struct PairInviteCreateResponse: Decodable {
  struct PairInviteDTO: Decodable {
    let inviteCode: String
  }

  let pairInvite: PairInviteDTO
}

/// Minimal REST helper for the Next.js `/api` routes using the Supabase access token.
enum APIClient {
  private static let jsonDecoder: JSONDecoder = {
    let d = JSONDecoder()
    d.keyDecodingStrategy = .convertFromSnakeCase
    return d
  }()

  private static let jsonEncoder: JSONEncoder = {
    let e = JSONEncoder()
    e.keyEncodingStrategy = .convertToSnakeCase
    return e
  }()

  static func bootstrapProfile(session: Session) async throws {
    _ = try await request(
      path: "/api/me/bootstrap",
      method: "POST",
      session: session,
      body: Data()
    )
  }

  static func patchIanaTimezone(session: Session, ianaTimezone: String) async throws {
    let body = try JSONSerialization.data(withJSONObject: ["iana_timezone": ianaTimezone])
    _ = try await request(
      path: "/api/me/settings",
      method: "PATCH",
      session: session,
      body: body
    )
  }

  static func getMe(session: Session) async throws -> MeResponse {
    let data = try await request(path: "/api/me", method: "GET", session: session, body: nil)
    return try jsonDecoder.decode(MeResponse.self, from: data)
  }

  static func patchSettings(session: Session, body: some Encodable) async throws {
    let data = try jsonEncoder.encode(body)
    _ = try await request(
      path: "/api/me/settings",
      method: "PATCH",
      session: session,
      body: data
    )
  }

  static func createPairInvite(session: Session) async throws -> String {
    let data = try await request(
      path: "/api/pair-invites",
      method: "POST",
      session: session,
      body: Data("{}".utf8)
    )
    let decoded = try jsonDecoder.decode(PairInviteCreateResponse.self, from: data)
    return decoded.pairInvite.inviteCode
  }

  static func previewInvite(session: Session, code: String) async throws -> InvitePreviewResponse {
    let encoded = code.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? code
    let data = try await request(
      path: "/api/pair-invites/preview?code=\(encoded)",
      method: "GET",
      session: session,
      body: nil
    )
    return try jsonDecoder.decode(InvitePreviewResponse.self, from: data)
  }

  static func acceptInvite(session: Session, code: String, confirmReplacePair: Bool) async throws {
    let payload = AcceptInviteBody(inviteCode: code, confirmReplacePair: confirmReplacePair)
    let data = try jsonEncoder.encode(payload)
    _ = try await request(
      path: "/api/pair-invites/accept",
      method: "POST",
      session: session,
      body: data
    )
  }

  static func postPairMilestonesSetup(session: Session, pairId: UUID, milestones: [MilestoneInput]) async throws {
    let body = try jsonEncoder.encode(MilestonesSetupBody(milestones: milestones))
    _ = try await request(
      path: "/api/pairs/\(pairId.uuidString.lowercased())/milestones/setup",
      method: "POST",
      session: session,
      body: body
    )
  }

  static func patchPairDiarySettings(
    session: Session,
    pairId: UUID,
    defaultTimezone: String?,
    revealTiming: String?,
    revealDelayDays: Int?,
    completePrefs: Bool
  ) async throws {
    let payload = DiarySettingsPatchBody(
      defaultTimezone: defaultTimezone,
      revealTiming: revealTiming,
      revealDelayDays: revealDelayDays,
      completePrefs: completePrefs
    )
    let data = try jsonEncoder.encode(payload)
    _ = try await request(
      path: "/api/pairs/\(pairId.uuidString.lowercased())/diary-settings",
      method: "PATCH",
      session: session,
      body: data
    )
  }

  static func getPairDiaryTimeline(session: Session, pairId: UUID) async throws -> DiaryTimelineResponse {
    let data = try await request(
      path: "/api/pairs/\(pairId.uuidString.lowercased())/diary-timeline",
      method: "GET",
      session: session,
      body: nil
    )
    return try jsonDecoder.decode(DiaryTimelineResponse.self, from: data)
  }

  static func fetchDashboard(session: Session, pairId: UUID) async throws -> PairDashboardSnapshot {
    let data = try await request(
      path: "/api/pairs/\(pairId.uuidString.lowercased())/dashboard",
      method: "GET",
      session: session,
      body: nil
    )
    return try jsonDecoder.decode(PairDashboardSnapshot.self, from: data)
  }

  static func getDiaryEntries(
    session: Session,
    pairId: UUID,
    from: String?,
    to: String?
  ) async throws -> [DiaryEntryDTO] {
    var query: [String] = []
    if let from, !from.isEmpty { query.append("from=\(from)") }
    if let to, !to.isEmpty { query.append("to=\(to)") }
    let qs = query.isEmpty ? "" : "?\(query.joined(separator: "&"))"
    let data = try await request(
      path: "/api/pairs/\(pairId.uuidString.lowercased())/diary-entries\(qs)",
      method: "GET",
      session: session,
      body: nil
    )
    let decoded = try jsonDecoder.decode(DiaryEntriesListResponse.self, from: data)
    return decoded.diaryEntries
  }

  static func getDiaryEntryDetail(
    session: Session,
    pairId: UUID,
    date: String
  ) async throws -> DiaryEntryDetailResponse {
    let encodedDate = date.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? date
    let data = try await request(
      path: "/api/pairs/\(pairId.uuidString.lowercased())/diary-entry-detail?date=\(encodedDate)",
      method: "GET",
      session: session,
      body: nil
    )
    return try jsonDecoder.decode(DiaryEntryDetailResponse.self, from: data)
  }

  static func createDiaryEntry(
    session: Session,
    pairId: UUID,
    body: DiaryEntryUpsertBody
  ) async throws -> DiaryEntryDTO {
    let data = try jsonEncoder.encode(body)
    let response = try await request(
      path: "/api/pairs/\(pairId.uuidString.lowercased())/diary-entries",
      method: "POST",
      session: session,
      body: data
    )
    return try jsonDecoder.decode(DiaryEntryResponse.self, from: response).diaryEntry
  }

  static func patchDiaryEntry(
    session: Session,
    pairId: UUID,
    entryId: UUID,
    body: DiaryEntryUpsertBody
  ) async throws -> DiaryEntryDTO {
    let data = try jsonEncoder.encode(body)
    let response = try await request(
      path: "/api/pairs/\(pairId.uuidString.lowercased())/diary-entries/\(entryId.uuidString.lowercased())",
      method: "PATCH",
      session: session,
      body: data
    )
    return try jsonDecoder.decode(DiaryEntryResponse.self, from: response).diaryEntry
  }

  struct SpotifyTrackSearchResult: Decodable, Identifiable {
    struct Artist: Decodable {
      let name: String
    }

    struct AlbumImage: Decodable {
      let url: String
      let height: Int?
      let width: Int?
    }

    struct Album: Decodable {
      let name: String
      let images: [AlbumImage]

      init(name: String, images: [AlbumImage]) {
        self.name = name
        self.images = images
      }

      init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        images = try c.decodeIfPresent([AlbumImage].self, forKey: .images) ?? []
      }

      enum CodingKeys: String, CodingKey {
        case name
        case images
      }
    }

    struct ExternalUrls: Decodable {
      let spotify: String?
    }

    let id: String
    let name: String
    let artists: [Artist]
    let uri: String
    let previewUrl: String?
    let externalUrls: ExternalUrls?
    let durationMs: Int
    let album: Album

    enum CodingKeys: String, CodingKey {
      case id, name, artists, uri, album
      case previewUrl = "preview_url"
      case externalUrls = "external_urls"
      case durationMs = "duration_ms"
    }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      id = try c.decode(String.self, forKey: .id)
      name = try c.decode(String.self, forKey: .name)
      artists = try c.decode([Artist].self, forKey: .artists)
      uri = try c.decode(String.self, forKey: .uri)
      previewUrl = try c.decodeIfPresent(String.self, forKey: .previewUrl)
      externalUrls = try c.decodeIfPresent(ExternalUrls.self, forKey: .externalUrls)
      durationMs = try c.decodeIfPresent(Int.self, forKey: .durationMs) ?? 0
      album = try c.decodeIfPresent(Album.self, forKey: .album)
        ?? Album(name: "", images: [])
    }

    var artistsDisplayLine: String {
      artists.map(\.name).filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var preferredArtworkURL: URL? {
      let imgs = album.images
      guard !imgs.isEmpty else { return nil }
      let sorted = imgs.sorted { ($0.width ?? 0) > ($1.width ?? 0) }
      if let mid = sorted.first(where: {
        let w = $0.width ?? 0
        return w <= 320 && w >= 160
      }) {
        return URL(string: mid.url)
      }
      return URL(string: sorted[0].url)
    }

    static func formatDuration(ms: Int) -> String {
      guard ms > 0 else { return "—" }
      let s = ms / 1000
      let m = s / 60
      let r = s % 60
      return String(format: "%d:%02d", m, r)
    }
  }

  private struct SpotifySearchTracksResponse: Decodable {
    let tracks: [SpotifyTrackSearchResult]
  }

  private struct SpotifyTrackResponse: Decodable {
    let track: SpotifyTrackSearchResult
  }

  static func searchSpotifyTracks(session: Session, query: String) async throws -> [SpotifyTrackSearchResult] {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.count >= 3 else { return [] }
    let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
    let data = try await request(
      path: "/api/spotify/search?q=\(encoded)",
      method: "GET",
      session: session,
      body: nil
    )
    return try jsonDecoder.decode(SpotifySearchTracksResponse.self, from: data).tracks
  }

  static func getSpotifyTrack(session: Session, uri: String) async throws -> SpotifyTrackSearchResult {
    let trimmed = uri.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { throw APIClientError.invalidURL }
    let queryName: String
    let queryValue: String
    if let id = spotifyTrackId(from: trimmed) {
      queryName = "id"
      queryValue = id
    } else {
      queryName = "uri"
      queryValue = trimmed
    }
    let encoded = queryValue.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? queryValue
    let data = try await request(
      path: "/api/spotify/track?\(queryName)=\(encoded)",
      method: "GET",
      session: session,
      body: nil
    )
    return try jsonDecoder.decode(SpotifyTrackResponse.self, from: data).track
  }

  private static func spotifyTrackId(from value: String) -> String? {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.range(of: #"^[A-Za-z0-9]+$"#, options: .regularExpression) != nil {
      return trimmed
    }
    if trimmed.hasPrefix("spotify:track:") {
      let id = String(trimmed.dropFirst("spotify:track:".count))
      return id.range(of: #"^[A-Za-z0-9]+$"#, options: .regularExpression) != nil ? id : nil
    }
    guard
      let url = URL(string: trimmed),
      url.host?.contains("open.spotify.com") == true
    else { return nil }
    let components = url.pathComponents
    guard let trackIndex = components.firstIndex(of: "track"), components.indices.contains(trackIndex + 1) else {
      return nil
    }
    let id = components[trackIndex + 1]
    return id.range(of: #"^[A-Za-z0-9]+$"#, options: .regularExpression) != nil ? id : nil
  }

  static func signDiaryUpload(
    session: Session,
    pairId: UUID,
    kind: String,
    contentType: String,
    fileExt: String,
    entryDate: String
  ) async throws -> DiaryUploadSignResponse {
    let payload = DiaryUploadSignBody(
      kind: kind,
      contentType: contentType,
      fileExt: fileExt,
      entryDate: entryDate
    )
    let data = try jsonEncoder.encode(payload)
    let response = try await request(
      path: "/api/pairs/\(pairId.uuidString.lowercased())/diary-uploads/sign",
      method: "POST",
      session: session,
      body: data
    )
    return try jsonDecoder.decode(DiaryUploadSignResponse.self, from: response)
  }

  static func uploadDiaryImage(
    session: Session,
    pairId: UUID,
    kind: String,
    entryDate: String,
    data: Data,
    fileName: String = "upload.jpg",
    contentType: String = "image/jpeg"
  ) async throws -> DiaryUploadResponse {
    let base = AppConfig.apiBaseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard let url = URL(
      string: "\(base)/api/pairs/\(pairId.uuidString.lowercased())/diary-uploads"
    ) else { throw APIClientError.invalidURL }

    let boundary = "Boundary-\(UUID().uuidString)"
    var body = Data()
    func appendString(_ value: String) {
      body.append(Data(value.utf8))
    }

    appendString("--\(boundary)\r\n")
    appendString("Content-Disposition: form-data; name=\"kind\"\r\n\r\n")
    appendString("\(kind)\r\n")

    appendString("--\(boundary)\r\n")
    appendString("Content-Disposition: form-data; name=\"entryDate\"\r\n\r\n")
    appendString("\(entryDate)\r\n")

    appendString("--\(boundary)\r\n")
    appendString("Content-Disposition: form-data; name=\"file\"; filename=\"\(fileName)\"\r\n")
    appendString("Content-Type: \(contentType)\r\n\r\n")
    body.append(data)
    appendString("\r\n")
    appendString("--\(boundary)--\r\n")

    var req = URLRequest(url: url)
    req.cachePolicy = .reloadIgnoringLocalCacheData
    req.httpMethod = "POST"
    req.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
    req.setValue("application/json", forHTTPHeaderField: "Accept")
    req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
    req.httpBody = body

    let (responseData, response) = try await URLSession.shared.data(for: req)
    guard let http = response as? HTTPURLResponse else {
      throw APIClientError.http(-1, nil)
    }
    guard (200 ... 299).contains(http.statusCode) else {
      let msg = String(data: responseData, encoding: .utf8)
      if shouldPostSessionInvalid(http.statusCode, body: msg) {
        NotificationCenter.default.post(name: .gammySessionInvalid, object: nil)
      }
      throw APIClientError.http(http.statusCode, msg)
    }

    return try jsonDecoder.decode(DiaryUploadResponse.self, from: responseData)
  }

  static func uploadSignedBinary(
    urlString: String,
    data: Data,
    contentType: String
  ) async throws {
    guard let url = URL(string: urlString) else { throw APIClientError.invalidURL }
    var req = URLRequest(url: url)
    req.httpMethod = "PUT"
    req.setValue(contentType, forHTTPHeaderField: "Content-Type")
    req.httpBody = data

    let (_, response) = try await URLSession.shared.data(for: req)
    guard let http = response as? HTTPURLResponse else {
      throw APIClientError.http(-1, nil)
    }
    guard (200 ... 299).contains(http.statusCode) else {
      throw APIClientError.http(http.statusCode, "Signed upload failed")
    }
  }

  struct MilestoneInput: Encodable {
    let milestoneType: String
    let occurredOn: String
    let title: String?
  }

  private struct MilestonesSetupBody: Encodable {
    let milestones: [MilestoneInput]
  }

  private struct DiarySettingsPatchBody: Encodable {
    let defaultTimezone: String?
    let revealTiming: String?
    let revealDelayDays: Int?
    let completePrefs: Bool

    enum CodingKeys: String, CodingKey {
      case defaultTimezone
      case revealTiming
      case revealDelayDays
      case completePrefs
    }

    func encode(to encoder: Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encodeIfPresent(defaultTimezone, forKey: .defaultTimezone)
      try container.encodeIfPresent(revealTiming, forKey: .revealTiming)
      try container.encodeIfPresent(revealDelayDays, forKey: .revealDelayDays)
      try container.encode(completePrefs, forKey: .completePrefs)
    }
  }

  struct DiaryEntryUpsertBody: Encodable {
    let entryDate: String
    let moodStressedRelaxed: Int
    let moodSadHappy: Int
    let moodTiredEnergetic: Int
    let photoDailyUrls: [String]
    let photoFoodUrls: [String]
    let photoOutfitUrls: [String]
    let journalHighlight: String?
    let journalLowlight: String?
    let journalDaily: String?
    let spotifyTrackUrl: String?
    let spotifyTrackTitle: String?
    let spotifyTrackArtist: String?
    let spotifyTrackAlbumName: String?
    let spotifyTrackArtworkUrl: String?
  }

  private struct DiaryUploadSignBody: Encodable {
    let kind: String
    let contentType: String
    let fileExt: String
    let entryDate: String
  }

  private struct AcceptInviteBody: Encodable {
    let inviteCode: String
    let confirmReplacePair: Bool
  }

  private static func request(
    path: String,
    method: String,
    session: Session,
    body: Data?
  ) async throws -> Data {
    let base = AppConfig.apiBaseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard let url = URL(string: base + path) else { throw APIClientError.invalidURL }

    var req = URLRequest(url: url)
    req.cachePolicy = .reloadIgnoringLocalCacheData
    req.httpMethod = method
    req.setValue("application/json", forHTTPHeaderField: "Accept")
    req.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
    if let body {
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      req.httpBody = body
    }

    let (data, response) = try await URLSession.shared.data(for: req)
    guard let http = response as? HTTPURLResponse else {
      throw APIClientError.http(-1, nil)
    }
    guard (200 ... 299).contains(http.statusCode) else {
      let msg = String(data: data, encoding: .utf8)
      if Self.shouldPostSessionInvalid(http.statusCode, body: msg) {
        NotificationCenter.default.post(name: .gammySessionInvalid, object: nil)
      }
      throw APIClientError.http(http.statusCode, msg)
    }
    return data
  }

  private static func shouldPostSessionInvalid(_ status: Int, body: String?) -> Bool {
    if status == 401 { return true }
    guard let b = body else { return false }
    return shouldForceReloginMessage(b)
  }
}

extension APIClient {
  /// `loadMe` / ekran hatalarında mesaj göstermemek için (zaten girişe yönlendiriliyor).
  static func isSessionInvalidError(_ error: Error) -> Bool {
    guard let e = error as? APIClientError, case let .http(code, body) = e else { return false }
    if code == 401 { return true }
    if let b = body, shouldForceReloginMessage(b) { return true }
    return false
  }

  fileprivate static func shouldForceReloginMessage(_ raw: String) -> Bool {
    let s = raw.lowercased()
    if s.contains("sub claim") { return true }
    if s.contains("jwt") && (s.contains("doesn't exist") || s.contains("does not exist")) { return true }
    if s.contains("invalid") && s.contains("token") { return true }
    return false
  }
}
