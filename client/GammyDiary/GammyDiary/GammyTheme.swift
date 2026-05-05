import SwiftUI
import UIKit

enum GammyTheme {
  static let primary = Color(red: 92 / 255, green: 124 / 255, blue: 250 / 255)
  static let secondary = Color(red: 123 / 255, green: 92 / 255, blue: 245 / 255)
  static let accent = Color(red: 255 / 255, green: 138 / 255, blue: 94 / 255)
  static let success = Color(red: 36 / 255, green: 178 / 255, blue: 125 / 255)
  static let warning = Color(red: 237 / 255, green: 159 / 255, blue: 51 / 255)
  static let error = Color(red: 218 / 255, green: 73 / 255, blue: 73 / 255)

  static let background = Color(red: 244 / 255, green: 247 / 255, blue: 255 / 255)
  static let surface = Color.white.opacity(0.9)
  static let elevatedSurface = Color.white.opacity(0.98)
  static let onSurface = Color(red: 24 / 255, green: 28 / 255, blue: 45 / 255)
  static let onSurfaceVariant = Color(red: 93 / 255, green: 102 / 255, blue: 128 / 255)
  static let outlineVariant = Color(red: 214 / 255, green: 220 / 255, blue: 237 / 255)
  static let surfaceContainerHigh = Color(red: 235 / 255, green: 240 / 255, blue: 252 / 255)

  enum Radius {
    static let sm: CGFloat = 12
    static let md: CGFloat = 18
    static let lg: CGFloat = 26
  }

  enum Spacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 20
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
  }

  enum Typography {
    static let hero = Font.system(size: 34, weight: .bold, design: .rounded)
    static let title = Font.system(size: 28, weight: .bold, design: .rounded)
    static let section = Font.system(size: 21, weight: .semibold, design: .rounded)
    static let body = Font.system(size: 17, weight: .regular, design: .default)
    static let bodyStrong = Font.system(size: 17, weight: .semibold, design: .default)
    static let footnote = Font.system(size: 13, weight: .regular, design: .default)
  }
}

struct GammyGlassBackground: ViewModifier {
  func body(content: Content) -> some View {
    content
      .background(
        LinearGradient(
          colors: [GammyTheme.background, GammyTheme.background.opacity(0.96), Color.white],
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
      )
  }
}

struct GammyCardStyle: ViewModifier {
  func body(content: Content) -> some View {
    content
      .padding(GammyTheme.Spacing.lg)
      .background(
        RoundedRectangle(cornerRadius: GammyTheme.Radius.md, style: .continuous)
          .fill(.ultraThinMaterial)
      )
      .overlay(
        RoundedRectangle(cornerRadius: GammyTheme.Radius.md, style: .continuous)
          .stroke(GammyTheme.outlineVariant.opacity(0.55), lineWidth: 1)
      )
      .shadow(color: Color.black.opacity(0.08), radius: 14, y: 8)
  }
}

struct GammyPrimaryButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(GammyTheme.Typography.bodyStrong)
      .foregroundStyle(.white.opacity(isEnabled ? 1 : 0.75))
      .padding(.vertical, GammyTheme.Spacing.sm)
      .frame(maxWidth: .infinity)
      .background(
        RoundedRectangle(cornerRadius: GammyTheme.Radius.sm, style: .continuous)
          .fill(
            LinearGradient(
              colors: [GammyTheme.primary, GammyTheme.secondary],
              startPoint: .topLeading,
              endPoint: .bottomTrailing
            )
          )
      )
      .scaleEffect(configuration.isPressed ? 0.985 : 1)
      .opacity(isEnabled ? 1 : 0.6)
      .shadow(color: GammyTheme.primary.opacity(configuration.isPressed ? 0.16 : 0.28), radius: 12, y: 6)
      .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
  }
}

struct GammySecondaryButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(GammyTheme.Typography.bodyStrong)
      .foregroundStyle(GammyTheme.onSurface.opacity(isEnabled ? 1 : 0.65))
      .padding(.vertical, GammyTheme.Spacing.sm)
      .frame(maxWidth: .infinity)
      .background(
        RoundedRectangle(cornerRadius: GammyTheme.Radius.sm, style: .continuous)
          .fill(GammyTheme.elevatedSurface.opacity(configuration.isPressed ? 0.78 : 0.98))
      )
      .overlay(
        RoundedRectangle(cornerRadius: GammyTheme.Radius.sm, style: .continuous)
          .stroke(GammyTheme.outlineVariant.opacity(0.8), lineWidth: 1)
      )
      .scaleEffect(configuration.isPressed ? 0.99 : 1)
      .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
  }
}

struct GammyInputFieldStyle: ViewModifier {
  func body(content: Content) -> some View {
    content
      .padding(.horizontal, GammyTheme.Spacing.md)
      .padding(.vertical, GammyTheme.Spacing.sm)
      .background(
        RoundedRectangle(cornerRadius: GammyTheme.Radius.sm, style: .continuous)
          .fill(GammyTheme.elevatedSurface)
      )
      .overlay(
        RoundedRectangle(cornerRadius: GammyTheme.Radius.sm, style: .continuous)
          .stroke(GammyTheme.outlineVariant, lineWidth: 1)
      )
  }
}

extension View {
  func gammyGlassBackground() -> some View { modifier(GammyGlassBackground()) }
  func gammyCard() -> some View { modifier(GammyCardStyle()) }
  func gammyInputField() -> some View { modifier(GammyInputFieldStyle()) }
}

enum GammyFeedback {
  static func stepChanged() {
    let generator = UIImpactFeedbackGenerator(style: .soft)
    generator.impactOccurred()
  }
  static func completed() {
    let generator = UINotificationFeedbackGenerator()
    generator.notificationOccurred(.success)
  }
}
