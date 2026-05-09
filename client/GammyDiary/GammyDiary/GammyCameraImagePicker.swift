import SwiftUI
import UIKit

/// `UIImagePickerController` tam ekran kamerasını siyah bir konteynerda tutar; SwiftUI `fullScreenCover` ile üst/alt beyaz şeritleri azaltır.
private final class GammyCameraContainerViewController: UIViewController {

  let picker: UIImagePickerController

  init(picker: UIImagePickerController) {
    self.picker = picker
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) {
    nil
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black
    view.isOpaque = true

    addChild(picker)
    picker.view.translatesAutoresizingMaskIntoConstraints = false
    picker.view.backgroundColor = .black
    picker.view.isOpaque = true
    view.addSubview(picker.view)
    NSLayoutConstraint.activate([
      picker.view.topAnchor.constraint(equalTo: view.topAnchor),
      picker.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      picker.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      picker.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
    ])
    picker.didMove(toParent: self)
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    view.window?.backgroundColor = .black
    setNeedsStatusBarAppearanceUpdate()
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    view.window?.backgroundColor = .black
  }

  override var preferredStatusBarStyle: UIStatusBarStyle {
    .lightContent
  }

  override var childForStatusBarStyle: UIViewController? {
    picker
  }
}

/// Sistem kamera arayüzü (`UIImagePickerController`). Yalnızca fotoğraf çekimi.
struct GammyCameraImagePicker: UIViewControllerRepresentable {
  @Binding var capturedImage: UIImage?
  @Binding var isPresented: Bool

  func makeUIViewController(context: Context) -> UIViewController {
    let picker = UIImagePickerController()
    picker.sourceType = .camera
    picker.cameraCaptureMode = .photo
    picker.delegate = context.coordinator
    picker.allowsEditing = false

    Self.applyChrome(to: picker)

    let container = GammyCameraContainerViewController(picker: picker)
    context.coordinator.picker = picker

    DispatchQueue.main.async {
      Self.applyChrome(to: picker)
      container.view.window?.backgroundColor = .black
    }
    return container
  }

  func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
    guard let container = uiViewController as? GammyCameraContainerViewController else { return }
    Self.applyChrome(to: container.picker)
    container.view.window?.backgroundColor = .black
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(self)
  }

  private static func applyChrome(to picker: UIImagePickerController) {
    picker.modalPresentationStyle = .fullScreen
    picker.modalPresentationCapturesStatusBarAppearance = true
    picker.overrideUserInterfaceStyle = .dark
    picker.view.backgroundColor = .black
    picker.edgesForExtendedLayout = .all
    picker.extendedLayoutIncludesOpaqueBars = true

    if #available(iOS 11.0, *) {
      picker.view.insetsLayoutMarginsFromSafeArea = false
    }

    let appearance = UINavigationBarAppearance()
    appearance.configureWithOpaqueBackground()
    appearance.backgroundColor = .black
    appearance.shadowColor = .clear
    appearance.titleTextAttributes = [.foregroundColor: UIColor.white]

    let nav = picker.navigationBar
    nav.standardAppearance = appearance
    nav.scrollEdgeAppearance = appearance
    nav.compactAppearance = appearance
    nav.compactScrollEdgeAppearance = appearance
    nav.tintColor = .white
    nav.barTintColor = .black
    nav.isTranslucent = false

    picker.toolbar.isTranslucent = false
    picker.toolbar.barTintColor = .black
    picker.toolbar.tintColor = .white

    replaceLightBackgroundsWithBlack(in: picker.view)
  }

  private static func replaceLightBackgroundsWithBlack(in view: UIView) {
    let bg = view.backgroundColor
    if bg == UIColor.white || bg == UIColor.systemBackground || bg == UIColor.secondarySystemBackground {
      view.backgroundColor = .black
    }
    for sub in view.subviews {
      replaceLightBackgroundsWithBlack(in: sub)
    }
  }

  final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    let parent: GammyCameraImagePicker
    weak var picker: UIImagePickerController?

    init(_ parent: GammyCameraImagePicker) {
      self.parent = parent
    }

    func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
      if let picker = navigationController as? UIImagePickerController {
        GammyCameraImagePicker.applyChrome(to: picker)
      }
    }

    func imagePickerController(
      _ picker: UIImagePickerController,
      didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
      let img = info[.originalImage] as? UIImage
      DispatchQueue.main.async {
        self.parent.capturedImage = img
        self.parent.isPresented = false
      }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
      DispatchQueue.main.async {
        self.parent.isPresented = false
      }
    }
  }
}
