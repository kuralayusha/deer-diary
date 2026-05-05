import AuthenticationServices
import SwiftUI

private enum EmailAuthMode: Int, CaseIterable {
  case signIn = 0
  case createAccount = 1

  var title: String {
    switch self {
    case .signIn: return String(localized: "Sign in")
    case .createAccount: return String(localized: "Create account")
    }
  }
}

struct AuthView: View {
  @EnvironmentObject private var auth: AuthViewModel

  @State private var email = ""
  @State private var password = ""
  @State private var emailMode: EmailAuthMode = .signIn
  @State private var appleRawNonce: String?

  var body: some View {
    VStack(spacing: 10) {
      Text(String(localized: "Gammy Diary"))
        .font(.system(size: 22, weight: .semibold, design: .rounded))
        .foregroundStyle(GammyTheme.onSurface)
        .padding(.bottom, 4)

      Picker(String(localized: "Account mode"), selection: $emailMode) {
        ForEach(EmailAuthMode.allCases, id: \.rawValue) { mode in
          Text(mode.title).tag(mode)
        }
      }
      .pickerStyle(.segmented)
      .labelsHidden()

      TextField(String(localized: "Email"), text: $email)
        .textContentType(.emailAddress)
        .keyboardType(.emailAddress)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.9)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(GammyTheme.outlineVariant))

      SecureField(String(localized: "Password"), text: $password)
        .textContentType(emailMode == .signIn ? .password : .newPassword)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.9)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(GammyTheme.outlineVariant))

      Button(action: emailPrimaryAction) {
        Text(emailMode == .signIn ? String(localized: "Continue") : String(localized: "Register"))
          .font(.body.weight(.semibold))
          .frame(maxWidth: .infinity)
          .padding(.vertical, 10)
      }
      .buttonStyle(.borderedProminent)
      .tint(GammyTheme.primary)
      .disabled(auth.isBusy || email.isEmpty || password.isEmpty)

      if let msg = auth.errorMessage, !msg.isEmpty {
        Text(msg)
          .font(.caption)
          .foregroundStyle(.red)
          .multilineTextAlignment(.center)
          .lineLimit(3)
          .onTapGesture { auth.clearError() }
      }

      HStack(spacing: 8) {
        Rectangle().fill(GammyTheme.outlineVariant).frame(height: 1)
        Text(String(localized: "or"))
          .font(.caption.weight(.medium))
          .foregroundStyle(GammyTheme.onSurface.opacity(0.6))
        Rectangle().fill(GammyTheme.outlineVariant).frame(height: 1)
      }
      .padding(.vertical, 2)

      SignInWithAppleButton(.signIn) { request in
        let raw = AuthViewModel.makeAppleNonce()
        appleRawNonce = raw
        request.requestedScopes = [.fullName, .email]
        request.nonce = AuthViewModel.appleHashedNonce(forRawNonce: raw)
      } onCompletion: { result in
        handleAppleResult(result)
      }
      .signInWithAppleButtonStyle(.black)
      .frame(height: 44)
      .cornerRadius(10)

      Button(action: { Task { await auth.signInWithGoogle() } }) {
        HStack {
          Image(systemName: "g.circle.fill")
          Text(String(localized: "Continue with Google"))
            .font(.body.weight(.semibold))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
      }
      .buttonStyle(.bordered)
      .tint(GammyTheme.onSurface)
      .disabled(auth.isBusy)

      Spacer(minLength: 0)
    }
    .padding(16)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(GammyTheme.surface.ignoresSafeArea())
  }

  private func emailPrimaryAction() {
    Task {
      switch emailMode {
      case .signIn:
        await auth.signInEmail(email: email, password: password)
      case .createAccount:
        await auth.signUpEmail(email: email, password: password)
      }
    }
  }

  private func handleAppleResult(_ result: Result<ASAuthorization, Error>) {
    Task {
      switch result {
      case let .failure(err):
        auth.errorMessage = err.localizedDescription
      case let .success(authResult):
        guard let credential = authResult.credential as? ASAuthorizationAppleIDCredential
        else { return }
        guard let tokenData = credential.identityToken,
          let idToken = String(data: tokenData, encoding: .utf8)
        else {
          auth.errorMessage = String(localized: "Missing Apple identity token")
          return
        }
        guard let raw = appleRawNonce else {
          auth.errorMessage = String(localized: "Missing Apple nonce state")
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
}
