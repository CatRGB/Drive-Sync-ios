import SwiftUI

struct StartScreenView: View {
    @EnvironmentObject var app: AppModel
    
    enum AuthMode {
        case login
        case register
    }
    
    @State private var mode: AuthMode = .login
    
    @AppStorage("lastServerHost") private var serverURL: String = ""
    
    
    @State private var username: String = ""
    @State private var password: String = ""
    @State private var errorMessage: String?
    
    @State private var showPassword = false
    
    @State private var isLoading = false
    @State private var animationProgress = false
    
    enum Field {
        case server
        case username
        case password
    }
    
    @FocusState private var focusedField: Field?
    
    var body: some View {
        ZStack {
            Color(red: 0.18, green: 0.19, blue: 0.28)
                .ignoresSafeArea()
            
            ZStack(alignment: .top) {
                cardBackground
                logoView
                cardContent
            }
            .frame(width: 350, height: 470)
        }
        .onAppear {
            focusedField = .server
        }
        .onTapGesture {
            focusedField = nil
        }
    }
    
    private var cardBackground: some View {
        ZStack {
            if mode == .login {
                CutCornerShape(cornerRadius: 25, cutSize: 70)
                    .fill(Color(red: 0.18, green: 0.19, blue: 0.20))
                    .shadow(color: .black.opacity(0.35), radius: 18, x: 0, y: 12)
                    .transition(.asymmetric(insertion: .scale, removal: .opacity))
            } else {
                CutCornerShape(cornerRadius: 25, cutSize: 70)
                    .fill(Color(red: 0.18, green: 0.19, blue: 0.20))
                    .scaleEffect(x: -1, y: 1) // Karte flippen
                    .shadow(color: .black.opacity(0.35), radius: 18, x: 0, y: 12)
                    .transition(.asymmetric(insertion: .scale, removal: .opacity))
            }
        }
        .frame(width: 350, height: 400)
        .padding(.top, 70)
        .animation(.easeInOut(duration: 0.35), value: mode)
    }
    
    private var logoView: some View {
        Image("Drive-Sync-App-Logo")
            .resizable()
            .scaledToFit()
            .frame(width: 90, height: 90)
            .offset(y: 20)
            .zIndex(1)
    }
    
    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 30) {
            topTabs
            
            if mode == .login {
                loginFields
                    .transition(.move(edge: .leading).combined(with: .opacity))
            } else {
                registerFields
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            
            
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(Color.red)
                    .multilineTextAlignment(.center)
            }
            
            Spacer()
            
            actionButton
        }
        .padding(.horizontal, 24)
        .padding(.top, 125)
        .frame(width: 350, height: 400)
        .animation(.easeInOut(duration: 0.35), value: mode)
    }
    
    private var topTabs: some View {
        HStack {
            VStack(spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.35)) {
                        mode = .login
                        errorMessage = nil
                    }
                } label: {
                    Text("Login")
                        .foregroundStyle(.white)
                        .bold()
                }
                .padding(.top)
                
                Rectangle()
                    .fill(mode == .login ? Color.blue : Color.clear)
                    .frame(width: 55, height: 3)
                    .clipShape(Capsule())
            }
            
            Spacer()
            
            VStack(spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.35)) {
                        mode = .register
                        errorMessage = nil
                    }
                } label: {
                    Text("Signup")
                        .foregroundStyle(.white)
                        .bold()
                }
                
                Rectangle()
                    .fill(mode == .register ? Color.blue : Color.clear)
                    .frame(width: 65, height: 3)
                    .clipShape(Capsule())
            }
        }
    }
    
    private var loginFields: some View {
        VStack(spacing: 18) {
            serverRow
            
            dividerLine()
            
            inputRow(icon: "person.circle.fill", placeholder: "Username", text: $username, field: .username)
            
            dividerLine()
            
            passwordRow
            
            dividerLine()
        }
    }
    
    private var registerFields: some View {
        VStack(spacing: 18) {
            serverRow
            
            dividerLine()
            
            inputRow(icon: "person.circle.fill", placeholder: "Username", text: $username, field: .username)
            
            dividerLine()
            
            passwordRow
            
            dividerLine()
        }
    }
    
    private func inputRow(icon: String, placeholder: String, text: Binding<String>, field: Field) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundColor(.blue.opacity(0.95))
                .frame(width: 22)
            
            TextField("", text: text, prompt: Text(placeholder).foregroundColor(.white.opacity(0.45)))
                .textFieldStyle(.plain)
                .foregroundColor(.white)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focusedField, equals: field)
                .submitLabel(field == .password ? .done : .next)
                .onSubmit {
                    switch field {
                    case .server:
                        focusedField = .username
                    case .username:
                        focusedField = .password
                    case .password:
                        focusedField = nil
                        
                        if canSubmit {
                            submit()
                        }
                    }
                }
        }
        .padding(.vertical, 10)
    }
    
    private var passwordRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.fill")
                .foregroundColor(.blue)
                .frame(width: 22)
            
            Group {
                if showPassword {
                    TextField("", text: $password, prompt: Text("Password").foregroundStyle(Color.white.opacity(0.45)))
                } else {
                    SecureField("", text: $password,prompt: Text("Password").foregroundStyle(Color.white.opacity(0.45)))
                }
            }
            .textFieldStyle(.plain)
            .foregroundColor(.white)
            .focused($focusedField, equals: .password)
            .submitLabel(.done)
            .onSubmit {
                focusedField = nil
                
                if canSubmit {
                    submit()
                }
            }
            
            Button {
                showPassword.toggle()
            } label: {
                Image(systemName: showPassword ? "eye.slash.fill" : "eye.fill")
                    .foregroundStyle(.blue)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 10)
    }
    
    private var serverRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "server.rack")
                .foregroundColor(.blue)
                .frame(width: 22)

            Text("https://")
                .foregroundColor(.white.opacity(0.55))
                .font(.system(size: 16, weight: .medium, design: .rounded))

            TextField(
                "",
                text: $serverURL,
                prompt: Text("autosync.domain.de")
                    .foregroundColor(.white.opacity(0.45))
            )
            .textFieldStyle(.plain)
            .foregroundColor(.white)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .focused($focusedField, equals: .server)
            .submitLabel(.next)
            .onSubmit {
                focusedField = .username
            }
        }
        .padding(.vertical, 10)
    }
    private func dividerLine() -> some View {
        Rectangle()
            .fill(Color.white.opacity(0.15))
            .frame(height: 1)
    }
    
    private func submit() {
        Task {
            do {
                errorMessage = nil
                isLoading = true
                animationProgress = false

                DispatchQueue.main.async {
                    animationProgress = true
                }

                let cleanHost = serverURL
                    .replacingOccurrences(of: "https://", with: "")
                    .replacingOccurrences(of: "http://", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                
                let fullURL = "https://\(serverURL)"

                if mode == .login {
                    try await app.login(
                        urlString: fullURL,
                        username: username,
                        password: password
                    )
                } else {
                    try await app.register(
                        urlString: fullURL,
                        username: username,
                        password: password
                    )

                    try await app.login(
                        urlString: fullURL,
                        username: username,
                        password: password
                    )
                }

            } catch {
                errorMessage = error.localizedDescription
            }

            animationProgress = false
            isLoading = false
        }
    }
    
    private var actionButton: some View {
        Button {
            submit()
        } label: {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.blue)

                if isLoading {
                    Capsule()
                        .fill(Color.white.opacity(0.25))
                        .frame(maxWidth: .infinity)
                        .scaleEffect(x: animationProgress ? 1 : 0.2, y: 1, anchor: .leading)
                        .animation(.linear(duration: 0.6).repeatForever(autoreverses: false), value: animationProgress)
                }

                Text(isLoading ? (mode == .login ? "LOGIN LÄUFT..." : "REGISTRIERE...") : (mode == .login ? "LOGIN" : "REGISTER"))
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
            }
            .clipShape(Capsule())
        }
        .padding(.top, 10)
        .disabled(!canSubmit || isLoading)
        .opacity(canSubmit && !isLoading ? 1 : 0.6)
    }
    
    private var canSubmit: Bool {
        let cleanHost = serverURL
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return !cleanHost.isEmpty &&
        
        !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !password.isEmpty
    }
}

#Preview {
    StartScreenView()
        .environmentObject(AppModel())
}

