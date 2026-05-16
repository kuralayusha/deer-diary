import SwiftUI
import UIKit

// Gizlilik kalkanı şimdilik kapalı (`#if false`). Açmak için: `false` → `true` ve `GammyDiaryApp` içinde `.gammyPrivacyShield()` yorumunu kaldırın.

private enum GammySecureScreenshot {
  static let fieldTag = 7_894_001
}

// MARK: - Ekran görüntüsü (Apple’ın resmi “engelle” API’si yok; güvenli metin çizim hattı)

extension UIWindow {
  /// `UITextField` + `isSecureTextEntry` ile pencere katmanını güvenli alt katmana taşır; ekran görüntüsünde
  /// içerik genelde boş / maskelenir (iOS 17+ için `sublayers.last` sırası gerekir — Apple Developer Forums / SO).
  fileprivate func gammyApplySecureScreenshotProtectionIfNeeded() {
    guard viewWithTag(GammySecureScreenshot.fieldTag) == nil else { return }
    guard layer.superlayer != nil else { return }

    let field = UITextField(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
    field.tag = GammySecureScreenshot.fieldTag
    field.isSecureTextEntry = true
    field.isUserInteractionEnabled = false
    field.backgroundColor = .clear
    field.text = ""
    let pad = UIView(frame: .zero)
    field.leftView = pad
    field.leftViewMode = .always
    field.rightView = pad
    field.rightViewMode = .always

    addSubview(field)
    field.center = CGPoint(x: bounds.midX, y: bounds.midY)
    layoutIfNeeded()
    field.layoutIfNeeded()

    guard let superlayer = layer.superlayer else {
      field.removeFromSuperview()
      return
    }
    guard let subs = field.layer.sublayers, let secureHost = subs.last ?? subs.first else {
      field.removeFromSuperview()
      return
    }

    superlayer.addSublayer(field.layer)
    secureHost.addSublayer(layer)
  }
}

private final class GammyWindowSecureTriggerView: UIView {
  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    isAccessibilityElement = false
    accessibilityElementsHidden = true
    backgroundColor = .clear
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    guard let window, window.viewWithTag(GammySecureScreenshot.fieldTag) == nil else { return }
    scheduleSecureApply()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let window, window.viewWithTag(GammySecureScreenshot.fieldTag) == nil else { return }
    guard window.bounds.width > 1, window.bounds.height > 1 else { return }
    scheduleSecureApply()
  }

  private func scheduleSecureApply() {
    guard let window else { return }
    DispatchQueue.main.async { [weak window] in
      guard let window, window.bounds.width > 1, window.bounds.height > 1 else { return }
      window.gammyApplySecureScreenshotProtectionIfNeeded()
    }
  }
}

private struct GammyWindowSecureTriggerRepresentable: UIViewRepresentable {
  func makeUIView(context: Context) -> UIView {
    GammyWindowSecureTriggerView(frame: .zero)
  }

  func updateUIView(_ uiView: UIView, context: Context) {}
}

// MARK: - Görünür kalkan (kayıt, arka plan, uygulama geçişi)

/// UIKit tabanlı tam ekran kalkan: SwiftUI state döngüsünü beklemeden ana döngüde güncellenir;
/// `CADisplayLink` ile `isCaptured` geçişi bildirimden önce veya aynı karede yakalanır.
private final class GammyPrivacyShieldHostView: UIView {
  private let dimView: UIView = {
    let v = UIView()
    v.backgroundColor = UIColor.black.withAlphaComponent(0.38)
    v.translatesAutoresizingMaskIntoConstraints = false
    return v
  }()

  private let effectView: UIVisualEffectView = {
    let v = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
    v.translatesAutoresizingMaskIntoConstraints = false
    return v
  }()

  private var displayLink: CADisplayLink?
  private var notificationTokens: [Any] = []
  private var resignActiveObscuring = false

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    isHidden = true
    backgroundColor = .clear
    clipsToBounds = true

    addSubview(dimView)
    addSubview(effectView)
    NSLayoutConstraint.activate([
      dimView.topAnchor.constraint(equalTo: topAnchor),
      dimView.leadingAnchor.constraint(equalTo: leadingAnchor),
      dimView.trailingAnchor.constraint(equalTo: trailingAnchor),
      dimView.bottomAnchor.constraint(equalTo: bottomAnchor),
      effectView.topAnchor.constraint(equalTo: topAnchor),
      effectView.leadingAnchor.constraint(equalTo: leadingAnchor),
      effectView.trailingAnchor.constraint(equalTo: trailingAnchor),
      effectView.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])

    effectView.isAccessibilityElement = false
    effectView.accessibilityTraits = .none
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func setAccessibilityLabel(_ text: String) {
    effectView.accessibilityLabel = text
  }

  func start() {
    guard displayLink == nil else { return }
    let nc = NotificationCenter.default

    notificationTokens.append(
      nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) {
        [weak self] _ in
        self?.resignActiveObscuring = true
        self?.applyShieldSync(flushTransaction: true)
      })
    notificationTokens.append(
      nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) {
        [weak self] _ in
        self?.resignActiveObscuring = false
        self?.applyShieldSync(flushTransaction: false)
      })
    notificationTokens.append(
      nc.addObserver(forName: UIScreen.capturedDidChangeNotification, object: nil, queue: .main) {
        [weak self] _ in
        self?.applyShieldSync(flushTransaction: true)
      })

    let link = CADisplayLink(target: self, selector: #selector(displayStep))
    link.add(to: .main, forMode: .common)
    displayLink = link

    applyShieldSync(flushTransaction: false)
  }

  func stop() {
    displayLink?.invalidate()
    displayLink = nil
    for t in notificationTokens {
      NotificationCenter.default.removeObserver(t)
    }
    notificationTokens.removeAll()
  }

  @objc private func displayStep() {
    applyShieldSync(flushTransaction: false)
  }

  private func applyShieldSync(flushTransaction: Bool) {
    let captured = Self.anyScreenCaptured()
    let state = UIApplication.shared.applicationState
    let fromSystemState = resignActiveObscuring || state == .inactive || state == .background
    let show = captured || fromSystemState

    let newHidden = !show
    if isHidden == newHidden, isUserInteractionEnabled == show, effectView.isAccessibilityElement == show {
      if flushTransaction {
        CATransaction.flush()
      }
      return
    }

    isHidden = newHidden
    isUserInteractionEnabled = show
    effectView.isAccessibilityElement = show

    if flushTransaction {
      CATransaction.flush()
    }
  }

  /// Bağlı sahnelerin ekranları üzerinden `isCaptured`.
  private static func anyScreenCaptured() -> Bool {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    if scenes.isEmpty {
      return UIScreen.main.isCaptured
    }
    return scenes.contains { $0.screen.isCaptured }
  }
}

private struct GammyPrivacyShieldRepresentable: UIViewRepresentable {
  @Environment(\.locale) private var locale

  func makeUIView(context: Context) -> GammyPrivacyShieldHostView {
    let v = GammyPrivacyShieldHostView()
    v.start()
    return v
  }

  func updateUIView(_ uiView: GammyPrivacyShieldHostView, context: Context) {
    uiView.setAccessibilityLabel(String(localized: "Privacy shield", bundle: .main, locale: locale))
  }

  static func dismantleUIView(_ uiView: GammyPrivacyShieldHostView, coordinator: ()) {
    uiView.stop()
  }
}

extension View {
  @ViewBuilder
  func gammyPrivacyShield() -> some View {
    #if false
      overlay {
        ZStack {
          GammyWindowSecureTriggerRepresentable()
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
          GammyPrivacyShieldRepresentable()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea(.all)
        }
      }
    #else
      self
    #endif
  }
}
