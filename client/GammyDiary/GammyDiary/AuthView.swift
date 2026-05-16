import AuthenticationServices
import SwiftUI

struct AuthView: View {
  @EnvironmentObject private var auth: AuthViewModel
  @EnvironmentObject private var localization: AppLocalization

  @State private var appleRawNonce: String?

  var body: some View {
    VStack(spacing: GammyTheme.Spacing.xl) {
      Spacer(minLength: GammyTheme.Spacing.xxl)

      VStack(spacing: GammyTheme.Spacing.sm) {
        Image(systemName: "book.pages.fill")
          .font(.system(size: 48, weight: .semibold))
          .foregroundStyle(
            LinearGradient(
              colors: [GammyTheme.primary, GammyTheme.secondary],
              startPoint: .topLeading,
              endPoint: .bottomTrailing
            )
          )

        Text(localization.string("Deer Diary"))
          .font(GammyTheme.Typography.hero)
          .foregroundStyle(GammyTheme.onSurface)

        Text(localization.string("A calm daily diary for two."))
          .font(GammyTheme.Typography.flowSupporting)
          .foregroundStyle(GammyTheme.onSurfaceSecondary)
          .multilineTextAlignment(.center)
      }

      VStack(spacing: GammyTheme.Spacing.md) {
        SignInWithAppleButton(.continue) { request in
          let raw = AuthViewModel.makeAppleNonce()
          appleRawNonce = raw
          request.requestedScopes = [.fullName, .email]
          request.nonce = AuthViewModel.appleHashedNonce(forRawNonce: raw)
        } onCompletion: { result in
          handleAppleResult(result)
        }
        .signInWithAppleButtonStyle(.black)
        .frame(height: 50)
        .clipShape(RoundedRectangle(cornerRadius: GammyTheme.Radius.sm, style: .continuous))
        .disabled(auth.isBusy)

        Button(action: { Task { await auth.signInWithGoogle() } }) {
          HStack(spacing: GammyTheme.Spacing.sm) {
            Image(systemName: "g.circle.fill")
            Text(localization.string("Continue with Google"))
              .font(.body.weight(.semibold))
          }
        }
        .buttonStyle(GammySecondaryButtonStyle())
        .disabled(auth.isBusy)

        if auth.isBusy {
          ProgressView()
            .padding(.top, GammyTheme.Spacing.xs)
        }

        if let msg = auth.errorMessage, !msg.isEmpty {
          Text(msg)
            .font(.caption)
            .foregroundStyle(GammyTheme.error)
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .onTapGesture { auth.clearError() }
        }
      }
      .gammyCard()
      .padding(.horizontal, GammyTheme.Spacing.xl)

      Text(localization.string("Email sign-in is no longer available. Use Apple or Google to continue."))
        .font(GammyTheme.Typography.footnote)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
        .multilineTextAlignment(.center)
        .padding(.horizontal, GammyTheme.Spacing.xl)

      Spacer()
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .gammyGlassBackground()
    .alert(
      localization.string("Please sign in again"),
      isPresented: Binding(
        get: { auth.showReloginRequiredModal },
        set: { auth.showReloginRequiredModal = $0 }
      )
    ) {
      Button(localization.string("OK")) {
        auth.acknowledgeReloginRequiredModal()
      }
    } message: {
      Text(localization.string("There was an error. Please sign in again."))
    }
  }

  private func handleAppleResult(_ result: Result<ASAuthorization, Error>) {
    Task { @MainActor in
      switch result {
      case let .failure(err):
        auth.errorMessage = err.localizedDescription
      case let .success(authResult):
        guard let credential = authResult.credential as? ASAuthorizationAppleIDCredential
        else { return }
        guard let tokenData = credential.identityToken,
          let idToken = String(data: tokenData, encoding: .utf8)
        else {
          auth.errorMessage = localization.string("Missing Apple identity token")
          return
        }
        guard let raw = appleRawNonce else {
          auth.errorMessage = localization.string("Missing Apple nonce state")
          return
        }
        await auth.signInWithApple(
          idToken: idToken,
          rawNonce: raw,
          fullName: credential.fullName
        )
      }
    }
  }
}

#Preview {
  AuthView()
    .environmentObject(AuthViewModel())
    .environmentObject(AppLocalization())
}
