// Claude Switch — ventana con un botón por cuenta para cambiar la sesión de Claude
// en la app de Claude, en Cursor, en VSCode o en todos. Usa ~/.claude-accounts/bin/claude-switch.
//
// Cuentas y logos: ~/.claude-accounts/accounts.json
//   [{"name": "Trabajo", "email": "yo@empresa.com", "logo": "/ruta/a/logo.png"}, ...]
// Sin "name", la cuenta se llama «Perfil N». Sin "logo" (o si el archivo no existe), ícono genérico de persona.
// Todo se edita desde la ventana: «Agregar cuenta», el lápiz de cada botón, o clic derecho › Editar / Quitar.

import SwiftUI
import Combine
import AppKit
import UniformTypeIdentifiers

let home = FileManager.default.homeDirectoryForCurrentUser.path
let store = home + "/.claude-accounts"
let cli = store + "/bin/claude-switch"
let accountsFile = store + "/accounts.json"

struct Account: Codable, Identifiable, Equatable {
    var name: String?
    var email: String
    var logo: String?
    var id: String { email }
}

/// Primer «Perfil N» que no use otra cuenta.
func defaultName(_ accounts: [Account], excluding email: String? = nil) -> String {
    let used = Set(accounts.filter { $0.email != email }.compactMap(\.name))
    var n = 1
    while used.contains("Perfil \(n)") { n += 1 }
    return "Perfil \(n)"
}

struct Status: Decodable {
    struct Profile: Decodable { let email: String; let cursor: Bool; let vscode: Bool; let desktop: Bool }
    let cursor: String
    let vscode: String
    let desktop: String
    let profiles: [Profile]
}

enum Target: String, CaseIterable {
    case desktop, cursor, vscode
    var label: String {
        switch self { case .desktop: "App"; case .cursor: "Cursor"; case .vscode: "VSCode" }
    }
}

@discardableResult
func runCLI(_ args: [String]) -> (ok: Bool, out: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/bash")
    p.arguments = [cli] + args
    let pipe = Pipe()
    p.standardOutput = pipe; p.standardError = pipe
    do { try p.run() } catch { return (false, error.localizedDescription) }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus == 0,
            String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
}

@MainActor
final class Model: ObservableObject {
    @Published var accounts: [Account] = []
    @Published var status: Status?
    @Published var busy = false
    @Published var expanded: String?
    @Published var message: String?
    @Published var isError = false
    /// Cuenta que espera que el usuario inicie sesión para guardarla.
    @Published var pendingLogin: (account: Account, targets: [Target])?

    // Hoja de agregar / editar cuenta
    @Published var sheetOpen = false
    @Published var editingEmail: String?       // nil = cuenta nueva
    @Published var draftName = ""
    @Published var draftEmail = ""
    @Published var draftLogo: String?          // ruta elegida; nil = genérico
    @Published var draftError: String?

    init() { loadAccounts(); refresh() }

    func loadAccounts() {
        if let d = FileManager.default.contents(atPath: accountsFile),
           let a = try? JSONDecoder().decode([Account].self, from: d) { accounts = a }
    }

    func saveAccounts() {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        try? enc.encode(accounts).write(to: URL(fileURLWithPath: accountsFile))
    }

    func title(_ a: Account) -> String {
        if let n = a.name?.trimmingCharacters(in: .whitespaces), !n.isEmpty { return n }
        return defaultName(accounts, excluding: a.email)
    }

    func refresh() {
        Task.detached {
            let r = runCLI(["status", "--json"])
            let s = try? JSONDecoder().decode(Status.self, from: Data(r.out.utf8))
            await MainActor.run { self.status = s }
        }
    }

    func hasProfile(_ a: Account, _ t: Target) -> Bool {
        guard let p = status?.profiles.first(where: { $0.email == a.email }) else { return false }
        switch t { case .cursor: return p.cursor; case .vscode: return p.vscode; case .desktop: return p.desktop }
    }

    func isActive(_ a: Account, _ t: Target) -> Bool {
        switch t {
        case .cursor: status?.cursor == a.email
        case .vscode: status?.vscode == a.email
        case .desktop: status?.desktop == a.email
        }
    }

    /// Cambia a la cuenta. Si una app no tiene esa cuenta guardada, la deja lista para iniciar sesión.
    func switchTo(_ a: Account, _ targets: [Target]) {
        busy = true; message = nil
        // IDEs primero: cambiar la app de Claude la cierra y la vuelve a abrir.
        let ordered = targets.filter { $0 != .desktop } + targets.filter { $0 == .desktop }
        let have = ordered.map { hasProfile(a, $0) }
        Task.detached {
            var lines: [String] = []; var failed = false; var needLogin: [Target] = []
            for (t, ok) in zip(ordered, have) {
                let r = ok ? runCLI(["use", t.rawValue, a.email]) : runCLI(["new", t.rawValue])
                if !ok && r.ok { needLogin.append(t) }
                lines.append(r.out); failed = failed || !r.ok
            }
            let (outLines, outFailed, outNeed) = (lines, failed, needLogin)
            await MainActor.run {
                self.busy = false
                self.isError = outFailed
                if !outNeed.isEmpty {
                    self.pendingLogin = (a, outNeed)
                    self.message = "Iniciá sesión con \(a.email) en: " +
                        outNeed.map(\.label).joined(separator: " y ") + ". Después tocá «Ya inicié sesión»."
                } else {
                    self.message = outLines.joined(separator: "\n")
                }
                self.refresh()
            }
        }
    }

    func saveCurrent(_ a: Account, _ targets: [Target]) {
        busy = true
        Task.detached {
            let rs = targets.map { runCLI(["save", $0.rawValue, a.email]) }
            await MainActor.run {
                self.busy = false
                self.isError = rs.contains { !$0.ok }
                self.message = rs.map(\.out).joined(separator: "\n")
                if !self.isError { self.pendingLogin = nil }
                self.refresh()
            }
        }
    }

    // MARK: agregar / editar / quitar cuentas

    func beginAdd() {
        editingEmail = nil; draftEmail = ""; draftName = defaultName(accounts); draftLogo = nil
        draftError = nil; sheetOpen = true
    }

    func beginEdit(_ a: Account) {
        editingEmail = a.email; draftEmail = a.email; draftName = title(a); draftLogo = a.logo
        draftError = nil; sheetOpen = true
    }

    func pickDraftLogo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Elegí el logo"
        if panel.runModal() == .OK, let url = panel.url { draftLogo = url.path }
    }

    func commitEdit() {
        let email: String
        if let e = editingEmail {
            email = e
        } else {
            email = draftEmail.trimmingCharacters(in: .whitespaces).lowercased()
            guard email.contains("@"), !email.contains("/") else { draftError = "Poné el email de la cuenta de Claude."; return }
            guard !accounts.contains(where: { $0.email == email }) else { draftError = "Esa cuenta ya está en la lista."; return }
            accounts.append(Account(name: nil, email: email, logo: nil))
        }
        guard let i = accounts.firstIndex(where: { $0.email == email }) else { return }
        let name = draftName.trimmingCharacters(in: .whitespaces)
        accounts[i].name = name.isEmpty ? defaultName(accounts, excluding: email) : name
        if let src = draftLogo, src != accounts[i].logo {
            // Copiamos el logo a ~/.claude-accounts/logos para que no dependa del archivo original.
            let dir = store + "/logos"
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            let dest = dir + "/" + email + "-" + String(Int(Date().timeIntervalSince1970)) + "." + (src as NSString).pathExtension
            if (try? FileManager.default.copyItem(atPath: src, toPath: dest)) != nil { accounts[i].logo = dest }
        } else if draftLogo == nil {
            accounts[i].logo = nil
        }
        saveAccounts()
        sheetOpen = false
    }

    func remove(_ a: Account) {
        let alert = NSAlert()
        alert.messageText = "¿Quitar «\(title(a))» de la lista?"
        alert.informativeText = "Las sesiones guardadas de \(a.email) se conservan en ~/.claude-accounts: si la volvés a agregar con el mismo email, siguen ahí."
        alert.addButton(withTitle: "Quitar"); alert.addButton(withTitle: "Cancelar")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        accounts.removeAll { $0.email == a.email }
        if expanded == a.email { expanded = nil }
        saveAccounts()
    }
}

// MARK: - Vistas

struct Logo: View {
    let path: String?
    var body: some View {
        if let p = path, let img = NSImage(contentsOfFile: p) {
            Image(nsImage: img).resizable().scaledToFit()
        } else {
            Image(systemName: "person.crop.circle.fill")   // logo genérico
                .resizable().scaledToFit().foregroundStyle(.secondary)
        }
    }
}

struct AccountCard: View {
    @EnvironmentObject var m: Model
    let account: Account
    var open: Bool { m.expanded == account.email }

    var body: some View {
        VStack(spacing: 10) {
            Button { withAnimation(.snappy) { m.expanded = open ? nil : account.email } } label: {
                VStack(spacing: 8) {
                    Logo(path: account.logo).frame(height: 72).padding(.top, 6)
                    Text(m.title(account)).font(.headline).lineLimit(1)
                    Text(account.email).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    HStack(spacing: 6) {
                        ForEach(Target.allCases, id: \.self) { t in badge(t) }
                    }
                }
                .frame(maxWidth: .infinity).padding(12)
                .background(RoundedRectangle(cornerRadius: 14)
                    .fill(open ? Color.accentColor.opacity(0.15) : Color(nsColor: .controlBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(open ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: open ? 2 : 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .overlay(alignment: .topTrailing) {
                Button { m.beginEdit(account) } label: { Image(systemName: "pencil.circle.fill").font(.title3) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).padding(8)
                    .help("Editar título y logo")
            }
            .contextMenu {
                Button("Editar título y logo…") { m.beginEdit(account) }
                Button("Quitar cuenta…") { m.remove(account) }
                Divider()
                ForEach(Target.allCases, id: \.self) { t in
                    Button("Guardar sesión actual de \(t.label) como esta cuenta") { m.saveCurrent(account, [t]) }
                }
            }

            if open {
                HStack(spacing: 6) {
                    ForEach(Target.allCases, id: \.self) { t in Button(t.label) { go([t]) } }
                    Button("Todos") { go(Target.allCases) }.keyboardShortcut(.defaultAction)
                }
                .disabled(m.busy)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    func go(_ t: [Target]) { m.expanded = nil; m.switchTo(account, t) }

    @ViewBuilder func badge(_ t: Target) -> some View {
        let active = m.isActive(account, t)
        let saved = m.hasProfile(account, t)
        Label(t.label, systemImage: active ? "checkmark.circle.fill" : (saved ? "circle" : "plus.circle"))
            .font(.caption2)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(active ? Color.green.opacity(0.2) : Color.secondary.opacity(0.1)))
            .foregroundStyle(active ? Color.green : Color.secondary)
            .help(active ? "En uso" : (saved ? "Guardada" : "Sin guardar: al elegirla te pide iniciar sesión"))
    }
}

struct AddCard: View {
    @EnvironmentObject var m: Model
    var body: some View {
        Button { m.beginAdd() } label: {
            VStack(spacing: 8) {
                Image(systemName: "plus.circle").font(.system(size: 40)).frame(height: 72).padding(.top, 6)
                Text("Agregar cuenta").font(.headline)
                Text(" ").font(.caption)
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity).padding(12)
            .overlay(RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct EditAccountSheet: View {
    @EnvironmentObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(m.editingEmail == nil ? "Agregar cuenta" : "Editar cuenta").font(.title3.bold())
            if m.editingEmail == nil {
                TextField("Email de la cuenta de Claude", text: $m.draftEmail).textFieldStyle(.roundedBorder)
            } else {
                Text(m.editingEmail ?? "").font(.caption).foregroundStyle(.secondary)
            }
            TextField("Título", text: $m.draftName).textFieldStyle(.roundedBorder)
            HStack(spacing: 14) {
                Logo(path: m.draftLogo).frame(width: 96, height: 64)
                    .padding(6).background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
                VStack(alignment: .leading) {
                    Button("Elegir logo…") { m.pickDraftLogo() }
                    Button("Usar logo genérico") { m.draftLogo = nil }
                }
            }
            if let e = m.draftError { Text(e).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancelar") { m.sheetOpen = false }.keyboardShortcut(.cancelAction)
                Button(m.editingEmail == nil ? "Agregar" : "Guardar") { m.commitEdit() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 360)
    }
}

struct ContentView: View {
    @EnvironmentObject var m: Model
    let timer = Timer.publish(every: 5, on: .main, in: .common).autoconnect()
    let columns = Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: 3)

    var body: some View {
        VStack(spacing: 14) {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(m.accounts) { AccountCard(account: $0) }
                    AddCard()
                }
                .padding(2)
            }
            .frame(minHeight: 250, idealHeight: m.accounts.count >= 3 ? 500 : 260, maxHeight: .infinity)
            if m.busy {
                ProgressView().controlSize(.small)
            } else if let msg = m.message {
                VStack(spacing: 8) {
                    Text(msg).font(.callout).multilineTextAlignment(.center)
                        .foregroundStyle(m.isError ? Color.red : Color.primary)
                        .textSelection(.enabled)
                    if let p = m.pendingLogin {
                        Button("Ya inicié sesión → guardar") { m.saveCurrent(p.account, p.targets) }
                    }
                }
                .padding(10).frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
            }
        }
        .padding(18)
        .frame(minWidth: 720)
        .sheet(isPresented: $m.sheetOpen) { EditAccountSheet().environmentObject(m) }
        .onReceive(timer) { _ in if !m.busy { m.refresh() } }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct ClaudeSwitchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject var model = Model()
    var body: some Scene {
        Window("Claude Switch", id: "main") {
            ContentView().environmentObject(model)
        }
    }
}
