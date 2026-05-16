import Foundation

/// Spotify açılış URL’leri — günlük okuma ekranı (`EntryDetailView`) ile aynı kurallar.
enum SpotifyOpenLink {
  /// `spotify:track:…`, `https://open.spotify.com/track/…` veya düz id → track id.
  static func spotifyTrackId(from value: String) -> String? {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.range(of: #"^[A-Za-z0-9]+$"#, options: .regularExpression) != nil {
      return trimmed
    }
    if trimmed.hasPrefix("spotify:track:") {
      let id = String(trimmed.dropFirst("spotify:track:".count))
      return id.range(of: #"^[A-Za-z0-9]+$"#, options: .regularExpression) != nil ? id : nil
    }
    guard let url = URL(string: trimmed), url.host?.contains("open.spotify.com") == true else {
      return nil
    }
    let components = url.pathComponents
    guard let trackIndex = components.firstIndex(of: "track"), components.indices.contains(trackIndex + 1) else {
      return nil
    }
    let id = components[trackIndex + 1]
    return id.range(of: #"^[A-Za-z0-9]+$"#, options: .regularExpression) != nil ? id : nil
  }

  /// Okuma ekranı: playlist id varsa `track` + `context=spotify:playlist:…`.
  static func openTrackURLWithPlaylistContext(trackValue: String, playlistId: String?) -> URL? {
    guard
      let trackId = spotifyTrackId(from: trackValue),
      let playlistId = playlistId?.trimmingCharacters(in: .whitespacesAndNewlines),
      !playlistId.isEmpty
    else { return nil }
    return URL(string: "https://open.spotify.com/track/\(trackId)?context=spotify:playlist:\(playlistId)")
  }

  /// Dashboard satırları: önce okuma ekranındaki gibi context; yoksa düz `open.spotify.com/track/{id}`.
  static func openTrackURLPreferringPlaylistContext(trackValue: String, playlistId: String?) -> URL? {
    if let u = openTrackURLWithPlaylistContext(trackValue: trackValue, playlistId: playlistId) {
      return u
    }
    if let trackId = spotifyTrackId(from: trackValue) {
      return URL(string: "https://open.spotify.com/track/\(trackId)")
    }
    let trimmed = trackValue.trimmingCharacters(in: .whitespacesAndNewlines)
    if let u = URL(string: trimmed), u.scheme == "http" || u.scheme == "https" {
      return u
    }
    return nil
  }
}
