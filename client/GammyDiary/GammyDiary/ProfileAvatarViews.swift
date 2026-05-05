import SwiftUI

enum ProfileAvatarStyle {
  case toolbar
  case hero
}

struct ProfileAvatarView: View {
  let avatarURL: String?
  let monogram: String
  var style: ProfileAvatarStyle = .toolbar

  private var size: CGFloat {
    switch style {
    case .toolbar: return 36
    case .hero: return 96
    }
  }

  var body: some View {
    Group {
      if let s = avatarURL, let url = URL(string: s) {
        AsyncImage(url: url) { phase in
          switch phase {
          case .success(let image):
            image
              .resizable()
              .scaledToFill()
          case .failure:
            monogramCircle
          case .empty:
            ZStack {
              Circle()
                .fill(GammyTheme.surfaceContainerHigh)
              ProgressView()
                .scaleEffect(0.7)
            }
          @unknown default:
            monogramCircle
          }
        }
      } else {
        monogramCircle
      }
    }
    .frame(width: size, height: size)
    .clipShape(Circle())
    .overlay(
      Circle()
        .stroke(GammyTheme.outlineVariant.opacity(0.5), lineWidth: style == .toolbar ? 1 : 0)
    )
  }

  private var monogramCircle: some View {
    ZStack {
      Circle()
        .fill(GammyTheme.surfaceContainerHigh)
      Text(monogram)
        .font(style == .hero ? .largeTitle.weight(.semibold) : .subheadline.weight(.semibold))
        .foregroundStyle(GammyTheme.onSurface)
    }
  }
}

enum ProfileMonogram {
  static func from(displayName: String, email: String?) -> String {
    let d = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    if d != "Member", let c = d.first {
      return String(c).uppercased()
    }
    if let e = email?.trimmingCharacters(in: .whitespacesAndNewlines), let c = e.first {
      return String(c).uppercased()
    }
    return "?"
  }
}
