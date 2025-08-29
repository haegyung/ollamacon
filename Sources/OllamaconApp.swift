// Ollamacon — Menu Bar Manager (SwiftUI) — v0.1
// Single-file prototype for a macOS menu bar app that installs, runs, configures,
// and monitors Ollama entirely via UI.
//
// Target: macOS 13+
// Build: Xcode 15+, Swift 5.9+, SwiftUI
// Notes:
//  - Runs shell commands (brew/launchctl/ollama) via /bin/zsh -lc
//  - No sandbox; if you enable App Sandbox, allow outgoing network and file access to ~/Library/LaunchAgents
//  - Default run mode: LaunchAgent (user space, no root). Brew Services also supported.
//  - Env vars managed via LaunchAgent <EnvironmentVariables> for reproducibility.
//  - Minimal error handling for brevity; productionize with async logging & prompts.

import SwiftUI
import Foundation
#if os(macOS)
import AppKit
#endif
import Security
import SwiftUIIntrospect
import NukeUI
import SwiftUINavigation
import Dependencies

// MARK: - Models

struct OllamaModel: Identifiable, Codable { // from GET /api/tags
    var id: String { name }
    let name: String
    let modified_at: String?
    let digest: String?
    let size: Int64?
}

struct OllamaTagsResponse: Codable { let models: [OllamaModel] }

struct OllamaRunningModel: Identifiable, Codable { // from GET /api/ps
    var id: String { name + (digest ?? "") }
    let name: String
    let size: Int64?
    let digest: String?
    let details: [String: String]? // schema varies; keep loose
}

struct OllamaPsResponse: Codable { let models: [OllamaRunningModel] }

struct GenerateRequest: Codable {
    let model: String
    let prompt: String
    let stream: Bool
    let keep_alive: String?
}

struct GenerateResponse: Codable {
    let model: String?
    let response: String?
    let done: Bool?
}

struct PullRequest: Codable { let name: String; let stream: Bool; let insecure: Bool? }
struct PullProgress: Codable { let status: String?; let digest: String?; let total: Int64?; let completed: Int64? }

enum RunMode: String, CaseIterable, Identifiable { case launchAgent = "LaunchAgent", brewServices = "Brew Services", appManaged = "App-Managed (foreground)"; var id: String { rawValue } }

enum Engine: String, CaseIterable, Identifiable { case local = "Local", turbo = "Turbo"; var id: String { rawValue } }

// MARK: - Shell

enum ShellError: Error { case failed(Int32, String) }

@discardableResult
func sh(_ cmd: String, timeout: TimeInterval = 120) throws -> String {
    let task = Process()
    task.launchPath = "/bin/zsh"
    task.arguments = ["-lc", cmd]

    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = pipe

    try task.run()

    if timeout > 0 {
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if task.isRunning { task.terminate() } }
    }

    task.waitUntilExit()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    let out = String(data: data, encoding: .utf8) ?? ""

    if task.terminationStatus != 0 { throw ShellError.failed(task.terminationStatus, out) }
    return out
}

func which(_ name: String) -> String? { try? sh("command -v \(name)").trimmingCharacters(in: .whitespacesAndNewlines) }

// MARK: - Managers

final class BrewManager {
    static func brewPath() -> String? { which("brew") }
    static func hasBrew() -> Bool { brewPath() != nil }

    static func installOllama() async throws {
        guard let _ = brewPath() else { throw ShellError.failed(1, "Homebrew not found") }
        _ = try sh("brew list ollama || brew install ollama")
    }

    static func installOllamaCask() async throws {
        guard let _ = brewPath() else { throw ShellError.failed(1, "Homebrew not found") }
        _ = try sh("brew install --cask ollama-app")
    }

    static func servicesStart() async throws { _ = try sh("brew services start ollama") }
    static func servicesStop() async throws { _ = try sh("brew services stop ollama") }
    static func servicesRestart() async throws { _ = try sh("brew services restart ollama") }
    static func servicesInfoJSON() -> String? { try? sh("brew services info --json ollama") }
}

final class LaunchAgentManager {
    static let label = "com.theprometheus.ollamacon"
    static var agentsDir: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents") }
    static var logsDir: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs") }
    static var plistURL: URL { agentsDir.appendingPathComponent("\(label).plist") }
    static var stdoutPath: String { logsDir.appendingPathComponent("ollamacon.out.log").path }
    static var stderrPath: String { logsDir.appendingPathComponent("ollamacon.err.log").path }

    static func ollamaBinPath() -> String {
        if let p = which("ollama") { return p }
        // default common paths
        if FileManager.default.fileExists(atPath: "/opt/homebrew/bin/ollama") { return "/opt/homebrew/bin/ollama" }
        if FileManager.default.fileExists(atPath: "/usr/local/bin/ollama") { return "/usr/local/bin/ollama" }
        return "ollama" // fallback
    }

    static func renderPlist(env: [String: String]) -> String {
        let programArgs = [ollamaBinPath(), "serve"]
        let envXML = env.map { """
            <key>\($0.key)</key><string>\($0.value)</string>
        """ }.joined(separator: "\n")
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
          <key>Label</key><string>\(label)</string>
          <key>ProgramArguments</key><array>
            \(programArgs.map { "<string>\($0)</string>" }.joined())
          </array>
          <key>EnvironmentVariables</key><dict>
            \(envXML)
          </dict>
          <key>RunAtLoad</key><true/>
          <key>KeepAlive</key><true/>
          <key>StandardOutPath</key><string>\(stdoutPath)</string>
          <key>StandardErrorPath</key><string>\(stderrPath)</string>
        </dict></plist>
        """
    }

    static func installAndLoad(env: [String: String]) throws {
        try FileManager.default.createDirectory(at: agentsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)
        let xml = renderPlist(env: env)
        try xml.write(to: plistURL, atomically: true, encoding: .utf8)
        _ = try sh("launchctl unload -w \(plistURL.path) 2>/dev/null || true; launchctl load -w \(plistURL.path)")
    }

    static func unload() throws { _ = try sh("launchctl unload -w \(plistURL.path)") }
    static func isLoaded() -> Bool { (try? sh("launchctl list | grep \(label)"))?.isEmpty == false }
}

final class OllamaAPI: ObservableObject, @unchecked Sendable {
    @Published var baseURL: URL = URL(string: "http://127.0.0.1:11434")!
    var authToken: String? = nil

    func addAuth(_ req: inout URLRequest) { if let t = authToken, !t.isEmpty { req.addValue("Bearer \(t)", forHTTPHeaderField: "Authorization") } }

    func status() async -> Bool {
        var req = URLRequest(url: baseURL)
        req.httpMethod = "GET"
        addAuth(&req)
        if let (data, _) = try? await URLSession.shared.data(for: req),
           let s = String(data: data, encoding: .utf8) {
            return s.lowercased().contains("ollama is running") || s.count > 0
        }
        return false
    }

    func tags() async -> [OllamaModel] {
        guard let url = URL(string: "/api/tags", relativeTo: baseURL) else { return [] }
        var req = URLRequest(url: url)
        addAuth(&req)
        if let (data, _) = try? await URLSession.shared.data(for: req),
           let res = try? JSONDecoder().decode(OllamaTagsResponse.self, from: data) { return res.models }
        return []
    }

    func ps() async -> [OllamaRunningModel] {
        guard let url = URL(string: "/api/ps", relativeTo: baseURL) else { return [] }
        var req = URLRequest(url: url)
        addAuth(&req)
        if let (data, _) = try? await URLSession.shared.data(for: req),
           let res = try? JSONDecoder().decode(OllamaPsResponse.self, from: data) { return res.models }
        return []
    }

    func generateTest(model: String, prompt: String = "Say hi") async throws -> String {
        guard let url = URL(string: "/api/generate", relativeTo: baseURL) else { return "" }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.addValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&req)
        let body = GenerateRequest(model: model, prompt: prompt, stream: false, keep_alive: "5m")
        req.httpBody = try JSONEncoder().encode(body)
        addAuth(&req)
        let (data, _) = try await URLSession.shared.data(for: req)
        if let res = try? JSONDecoder().decode(GenerateResponse.self, from: data) { return res.response ?? "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
}

extension OllamaAPI {
    func pull(name: String, onProgress: @escaping @Sendable (Double, String) -> Void) async throws {
        guard let url = URL(string: "/api/pull", relativeTo: baseURL) else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.addValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&req)
        let body = PullRequest(name: name, stream: true, insecure: nil)
        req.httpBody = try JSONEncoder().encode(body)
        let (bytes, _) = try await URLSession.shared.bytes(for: req)
        for try await line in bytes.lines {
            if line.isEmpty { continue }
            if let data = line.data(using: .utf8),
               let prog = try? JSONDecoder().decode(PullProgress.self, from: data) {
                let total = Double(prog.total ?? 0)
                let completed = Double(prog.completed ?? 0)
                let ratio = total > 0 ? completed / total : 0
                await MainActor.run { onProgress(min(max(ratio, 0), 1), prog.status ?? "downloading…") }
            }
        }
    }

    func deleteModel(name: String) async throws {
        guard let url = URL(string: "/api/delete", relativeTo: baseURL) else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.addValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&req)
        req.httpBody = try JSONEncoder().encode(["name": name])
        addAuth(&req)
        _ = try await URLSession.shared.data(for: req)
    }
}

// Simple Keychain helper for API keys
struct Keychain {
    static let service = "com.theprometheus.ollamacon"
    static func save(key: String, value: String) {
        guard let data = value.data(using: .utf8) else { return }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: key,
                                kSecValueData as String: data]
        SecItemDelete(q as CFDictionary)
        SecItemAdd(q as CFDictionary, nil)
    }
    static func load(key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: key,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var result: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data { return String(data: data, encoding: .utf8) }
        return nil
    }
    static func delete(key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
    }
}

// MARK: - App State

@MainActor
final class AppVM: ObservableObject {
    @Published var lastError: String? = nil
    @Published var runMode: RunMode = .launchAgent
    @Published var isInstalled: Bool = (which("ollama") != nil)
    @Published var isRunning: Bool = false
    @Published var installing: Bool = false
    @Published var working: Bool = false

    @Published var host: String = "127.0.0.1:11434"
    @Published var modelsPath: String = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ollama/models").path
    @Published var isSelectingModelsPath: Bool = false
    @Published var keepAlive: String = "5m"
    @Published var maxLoaded: String = "0" // 0 = unlimited
    @Published var numParallel: String = "1"
    @Published var maxQueue: String = "512"
    @Published var origins: String = ""

    // Model management state
    @Published var modelInput: String = "llama3.2"
    @Published var pulling: Bool = false
    @Published var pullProgress: Double = 0
    @Published var pullStatus: String = ""

    @Published var tags: [OllamaModel] = []
    @Published var running: [OllamaRunningModel] = []
    @Published var logText: String = ""

    // System info for initial summary
    @Published var brewPath: String = ""
    @Published var ollamaPath: String = ""
    @Published var ollamaVersion: String = ""
    @Published var launchAgentLoaded: Bool = false
    @Published var lastPingMs: Int? = nil
    @Published var isRefreshing: Bool = false

    // Engine / Turbo
    @Published var engine: Engine = .local
    @Published var turboBaseURL: String = "https://ollama.com"
    @Published var turboAPIKey: String = ""
    let turboKeyKeychainKey = "OllamaconTurboAPIKey"

    let api = OllamaAPI()

    init() {
        loadTurboKey()
        applyEngine()
        validateAndCreateModelsPath()
    }

    // MARK: - System Info helpers
    func refreshSystemInfo() {
        brewPath = BrewManager.brewPath() ?? ""
        ollamaPath = LaunchAgentManager.ollamaBinPath()
        ollamaVersion = (try? sh("\(ollamaPath) --version"))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        launchAgentLoaded = LaunchAgentManager.isLoaded()
    }

    func revealPlist() {
        #if os(macOS)
        NSWorkspace.shared.selectFile(LaunchAgentManager.plistURL.path,
                                      inFileViewerRootedAtPath: LaunchAgentManager.agentsDir.path)
        #endif
    }

    func revealLogs() {
        #if os(macOS)
        NSWorkspace.shared.selectFile(LaunchAgentManager.stdoutPath,
                                      inFileViewerRootedAtPath: LaunchAgentManager.logsDir.path)
        #endif
    }

    func pingMs() async -> Int? {
        let start = Date()
        _ = await api.status()
        return Int(Date().timeIntervalSince(start) * 1000)
    }

    func refresh() async {
        applyEngine()
        if isRefreshing { return }
        isRefreshing = true
        defer { isRefreshing = false }

        isInstalled = (which("ollama") != nil)
        let t0 = Date()
        let status = await api.status() // also use as ping target
        isRunning = status
        lastPingMs = Int(Date().timeIntervalSince(t0) * 1000)

        async let t = api.tags()
        async let p = api.ps()
        tags = await t
        running = await p

        refreshSystemInfo()
    }

    // Engine helpers
    func applyEngine() {
        switch engine {
        case .local:
            if let url = URL(string: "http://\(host)") { api.baseURL = url }
            api.authToken = nil
        case .turbo:
            if let url = URL(string: turboBaseURL) { api.baseURL = url }
            api.authToken = turboAPIKey
        }
    }
    func loadTurboKey() { turboAPIKey = Keychain.load(key: turboKeyKeychainKey) ?? "" }
    func saveTurboKey() { Keychain.save(key: turboKeyKeychainKey, value: turboAPIKey); applyEngine() }
    func deleteTurboKey() { Keychain.delete(key: turboKeyKeychainKey); turboAPIKey = ""; applyEngine() }

    func openDownloadPage() { NSWorkspace.shared.open(URL(string: "https://ollama.com/download/mac")!) }

    func installViaBrewCLI() async {
        installing = true
        defer { installing = false }
        do {
            try await BrewManager.installOllama()
            isInstalled = true
        } catch { print("brew install failed: \(error)") }
    }

    func installViaBrewCask() async {
        installing = true
        defer { installing = false }
        do {
            try await BrewManager.installOllamaCask()
            isInstalled = true
        } catch { print("brew cask install failed: \(error)") }
    }

    func start() async {
        if working { return }
        working = true
        lastError = nil
        defer { working = false }
        do {
            switch runMode {
            case .brewServices:
                try await BrewManager.servicesStart()
            case .launchAgent:
                let env = self.currentEnv()
                try LaunchAgentManager.installAndLoad(env: env)
            case .appManaged:
                try spawnAppManaged(env: self.currentEnv())
            }
            // Wait for server to become healthy
            let ok = await waitForHealth(timeout: 25, interval: 0.3)
            if !ok {
                if let owner = portOwner() {
                    self.lastError = "Started but healthcheck timed out. Port \(currentPort()) in use:\n\(owner)"
                } else {
                    self.lastError = "Started but healthcheck timed out."
                }
            }
        } catch {
            lastError = "Start failed: \(error.localizedDescription)"
        }
        await refresh()
    }

    func stop() async {
        working = true
        lastError = nil
        defer { working = false }
        do {
            switch runMode {
            case .brewServices:
                try await BrewManager.servicesStop()
            case .launchAgent:
                try LaunchAgentManager.unload()
            case .appManaged:
                _ = try? sh("pkill -f 'ollama serve'")
            }
        } catch {
            lastError = "Stop failed: \(error.localizedDescription)"
        }
        _ = await refresh()
    }

    func restart() async { await stop(); try? await Task.sleep(nanoseconds: 250_000_000); await start() }

    // MARK: - Start helpers
    func waitForHealth(timeout: TimeInterval = 25, interval: TimeInterval = 0.3) async -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if await api.status() { return true }
            try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
        }
        return false
    }

    func currentPort() -> String {
        if let idx = host.lastIndex(of: ":") { return String(host[host.index(after: idx)...]) }
        return "11434"
    }

    func portOwner() -> String? {
        let port = currentPort()
        let cmd = #"lsof -n -iTCP:\#(port) -sTCP:LISTEN | awk 'NR>1{printf "%s\t%s\t%s\n",$1,$2,$9}'"#
        if let s = try? sh(cmd), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return s }
        return nil
    }

    func currentEnv() -> [String: String] {
        var env: [String: String] = [:]
        if !host.isEmpty { env["OLLAMA_HOST"] = host }
        if !modelsPath.isEmpty { env["OLLAMA_MODELS"] = modelsPath }
        if !keepAlive.isEmpty { env["OLLAMA_KEEP_ALIVE"] = keepAlive }
        if !maxLoaded.isEmpty { env["OLLAMA_MAX_LOADED_MODELS"] = maxLoaded }
        if !numParallel.isEmpty { env["OLLAMA_NUM_PARALLEL"] = numParallel }
        if !maxQueue.isEmpty { env["OLLAMA_MAX_QUEUE"] = maxQueue }
        if !origins.isEmpty { env["OLLAMA_ORIGINS"] = origins }
        return env
    }

    func spawnAppManaged(env: [String: String]) throws {
        let task = Process()
        task.launchPath = LaunchAgentManager.ollamaBinPath()
        task.arguments = ["serve"]
        var e = ProcessInfo.processInfo.environment
        env.forEach { k, v in e[k] = v }
        task.environment = e
        try task.run()
    }

    // MARK: - Model management actions
    func pullModel() async {
        pulling = true
        pullProgress = 0
        pullStatus = "starting…"
        lastError = nil
        do {
            try await api.pull(name: modelInput) { progress, status in
                Task { @MainActor in
                    self.pullProgress = progress
                    self.pullStatus = status
                }
            }
            pullStatus = "completed"
        } catch {
            lastError = "Pull failed: \(error.localizedDescription)"
        }
        pulling = false
        await refresh()
    }

    func deleteModel() async {
        lastError = nil
        do {
            try await api.deleteModel(name: modelInput)
            pullStatus = "deleted \(modelInput)"
        } catch {
            lastError = "Delete failed: \(error.localizedDescription)"
        }
        await refresh()
    }

    func tailLogs() {
        // naive reader; for LaunchAgent logs. In production, use FileHandle.readabilityHandler
        let out = LaunchAgentManager.stdoutPath
        if let s = try? String(contentsOfFile: out, encoding: .utf8) { self.logText = s.suffix(50_000).description }
    }
    
    // MARK: - Models Path Management
    func selectModelsPath() {
        let panel = NSOpenPanel()
        panel.title = "Select Models Directory"
        panel.message = "Choose a directory to store Ollama models"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        
        if panel.runModal() == .OK {
            if let url = panel.url {
                modelsPath = url.path
                validateAndCreateModelsPath()
            }
        }
    }
    
    func validateAndCreateModelsPath() {
        let url = URL(fileURLWithPath: modelsPath)
        
        // Check if path exists
        if !FileManager.default.fileExists(atPath: modelsPath) {
            do {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                print("Created models directory: \(modelsPath)")
            } catch {
                lastError = "Failed to create models directory: \(error.localizedDescription)"
                return
            }
        }
        
        // Check if it's a directory
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: modelsPath, isDirectory: &isDirectory) {
            if !isDirectory.boolValue {
                lastError = "Selected path is not a directory"
                return
            }
        }
        
        // Check write permissions
        if !FileManager.default.isWritableFile(atPath: modelsPath) {
            lastError = "No write permission for models directory"
            return
        }
        
        // Clear any previous errors
        lastError = nil
        print("Models path validated: \(modelsPath)")
    }
    
    func resetModelsPath() {
        modelsPath = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ollama/models").path
        validateAndCreateModelsPath()
    }
}

// MARK: - Views

@main struct OllamaconApp: App {
    @StateObject var vm = AppVM()

    var body: some Scene {
        MenuBarExtra("Ollamacon", systemImage: "brain.head.profile") {
            MainMenu()
                .environmentObject(vm)
                .frame(width: 360)
        }
        WindowGroup("Ollamacon Dashboard", id: "dashboard") {
            UnifiedDashboardView().environmentObject(vm).frame(minWidth: 900, minHeight: 700)
        }
    }
}

struct MainMenu: View {
    @EnvironmentObject var vm: AppVM
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text(vm.isRunning ? "🟢 Running" : "🔴 Stopped").font(.headline); Spacer() }
            GroupBox("Current Settings") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("API Host: \(vm.host)").font(.footnote)
                    Text("Models Dir: \(vm.modelsPath)").font(.footnote)
                    Text("KeepAlive: \(vm.keepAlive)  ·  MaxLoaded: \(vm.maxLoaded)  ·  Parallel: \(vm.numParallel)  ·  Queue: \(vm.maxQueue)").font(.footnote)
                    Divider()
                    Text("Brew: \(vm.brewPath.isEmpty ? "not found" : vm.brewPath)").font(.footnote)
                    Text("Ollama: \(vm.ollamaPath)\(vm.ollamaVersion.isEmpty ? "" : " (\(vm.ollamaVersion))")").font(.footnote)
                    Text("LaunchAgent: \(vm.launchAgentLoaded ? "loaded" : "not loaded")").font(.footnote)
                    HStack { Button("Reveal Plist") { vm.revealPlist() }; Button("Reveal Logs") { vm.revealLogs() } }
                        .buttonStyle(.bordered)
                }
            }
            if let err = vm.lastError { Text(err).font(.caption).foregroundStyle(.red).lineLimit(3) }
            Picker("Run mode", selection: $vm.runMode) {
                ForEach(RunMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            HStack {
                Button(vm.isRunning ? "Stop" : "Start") { Task { vm.isRunning ? await vm.stop() : await vm.start() } }.buttonStyle(.borderedProminent)
                    .disabled(vm.engine == .turbo)
                Button("Restart") { Task { await vm.restart() } }.disabled(vm.engine == .turbo)
                Button("Start (Fallback: App-Managed)") { Task { vm.runMode = .appManaged; await vm.start() } }.disabled(vm.engine == .turbo)
                Spacer()
                Button("Open Dashboard") { openWindow(id: "dashboard") }
            }
            Divider()
            Group {
                Text("Models installed: \(vm.tags.count)").font(.subheadline)
                ScrollView { Text(vm.tags.map { $0.name }.joined(separator: ", ")).font(.footnote).textSelection(.enabled) }.frame(height: 54)
                Text("Loaded models: \(vm.running.count)").font(.subheadline)
                ScrollView { Text(vm.running.map { $0.name }.joined(separator: ", ")).font(.footnote).textSelection(.enabled) }.frame(height: 40)
            }
            Divider()
            HStack { Button("Refresh") { Task { await vm.refresh() } }; Spacer(); Button("Open Dashboard") { openWindow(id: "dashboard") } }
        }.padding(12)
        .task { await vm.refresh() }
    }
}

struct UnifiedDashboardView: View {
    @EnvironmentObject var vm: AppVM
    @State private var testPrompt = "Hello from UI 👋"
    @State private var testModel = "llama3.2"
    @State private var testOutput = ""
    @State private var autoRefresh = true
    @State private var selectedTab = 0
    @State private var isAdvancedMode = false
    let refreshTimer = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            // Simplified Header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ollamacon").font(.title2.bold())
                    Text(vm.isRunning ? "서비스 실행 중" : "서비스 중지됨")
                        .font(.caption)
                        .foregroundStyle(vm.isRunning ? .green : .red)
                }
                
                Spacer()
                
                HStack(spacing: 8) {
                    Toggle("자동 새로고침", isOn: $autoRefresh)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    
                    Button("새로고침") { 
                        Task { await vm.refresh(); vm.tailLogs() } 
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(NSColor.controlBackgroundColor))
            
            // Simplified Tab Navigation
            HStack(spacing: 0) {
                TabButton(title: "상태", icon: "circle.fill", isSelected: selectedTab == 0) {
                    selectedTab = 0
                }
                TabButton(title: "모델", icon: "brain.head.profile", isSelected: selectedTab == 1) {
                    selectedTab = 1
                }
                TabButton(title: "설정", icon: "gear", isSelected: selectedTab == 2) {
                    selectedTab = 2
                }
                if isAdvancedMode {
                    TabButton(title: "로그", icon: "doc.text", isSelected: selectedTab == 3) {
                        selectedTab = 3
                    }
                }
                
                Spacer()
                
                Button(isAdvancedMode ? "기본 모드" : "고급 모드") {
                    isAdvancedMode.toggle()
                    if !isAdvancedMode && selectedTab == 3 {
                        selectedTab = 0
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            
            // Content with Progressive Disclosure
            Group {
                switch selectedTab {
                case 0:
                    StatusTab()
                case 1:
                    ModelsTab()
                case 2:
                    SettingsTab()
                case 3:
                    LogsTab()
                default:
                    StatusTab()
                }
            }
        }
        .onReceive(refreshTimer) { _ in if autoRefresh && !vm.isRefreshing { Task { await vm.refresh(); vm.tailLogs() } } }
        .task { await vm.refresh(); vm.tailLogs() }
    }
    
    // MARK: - Overview Tab
    @ViewBuilder
    private func OverviewTab() -> some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 16) {
                // Enhanced Status Cards
                HStack(spacing: 16) {
                    EnhancedStatusCard(
                        title: "API Status", 
                        value: vm.isRunning ? "Running" : "Stopped", 
                        icon: vm.isRunning ? "🟢" : "🔴",
                        color: vm.isRunning ? .green : .red,
                        trend: nil
                    )
                    EnhancedStatusCard(
                        title: "API Ping", 
                        value: vm.lastPingMs != nil ? "\(vm.lastPingMs!) ms" : "—", 
                        icon: "📡",
                        color: vm.lastPingMs != nil && vm.lastPingMs! < 100 ? .green : .orange,
                        trend: nil
                    )
                    EnhancedStatusCard(
                        title: "Installed Models", 
                        value: "\(vm.tags.count)", 
                        icon: "📦",
                        color: .blue,
                        trend: nil
                    )
                    EnhancedStatusCard(
                        title: "Loaded Models", 
                        value: "\(vm.running.count)", 
                        icon: "⚡",
                        color: .purple,
                        trend: nil
                    )
                }
                
                // Service Control
                GroupBox("Service Control") {
                    VStack(spacing: 12) {
                    HStack {
                            Picker("Run mode", selection: $vm.runMode) { 
                                ForEach(RunMode.allCases) { Text($0.rawValue).tag($0) } 
                            }
                            .frame(width: 200)
                            
                            Spacer()
                            
                                                        HStack(spacing: 8) {
                                EnhancedButton(
                                    vm.isRunning ? "Stop" : "Start",
                                    icon: vm.isRunning ? "stop.circle" : "play.circle",
                                    style: vm.isRunning ? .destructive : .success,
                                    isEnabled: vm.engine != .turbo
                                ) {
                                    Task { vm.isRunning ? await vm.stop() : await vm.start() }
                                }
                                
                                EnhancedButton(
                                    "Restart",
                                    icon: "arrow.clockwise",
                                    style: .secondary,
                                    isEnabled: vm.engine != .turbo
                                ) {
                                    Task { await vm.restart() }
                                }
                            }
                        }
                        
                        if let err = vm.lastError {
                            Text(err).font(.caption).foregroundStyle(.red).lineLimit(3)
                        }
                    }
                }
                
                // Quick Test
                GroupBox("Quick Test") {
                    VStack(spacing: 8) {
                        HStack {
                            EnhancedTextField("Model", text: $testModel, placeholder: "e.g. llama3.2", icon: "brain.head.profile")
                            EnhancedTextField("Prompt", text: $testPrompt, placeholder: "Enter your prompt", icon: "text.bubble")
                            EnhancedButton("Run", icon: "play.fill", style: .primary) {
                                Task { 
                                    testOutput = (try? await vm.api.generateTest(model: testModel, prompt: testPrompt)) ?? "" 
                                }
                            }
                        }
                        ScrollView { 
                            Text(testOutput).font(.callout).textSelection(.enabled) 
                        }
                        .frame(height: 120)
                    }
                }
                
                // System Info
                GroupBox("System Information") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack { Text("API Host"); Spacer(); Text(vm.host).font(.callout).textSelection(.enabled) }
                    HStack { Text("LaunchAgent"); Spacer(); Text(vm.launchAgentLoaded ? "loaded" : "not loaded") }
                    HStack { Text("Ollama"); Spacer(); Text(vm.ollamaVersion.isEmpty ? vm.ollamaPath : "\(vm.ollamaPath) (\(vm.ollamaVersion))").font(.callout).textSelection(.enabled) }
                        HStack { Text("Brew"); Spacer(); Text(vm.brewPath.isEmpty ? "not found" : vm.brewPath).font(.callout).textSelection(.enabled) }
                    }
                }
            }
            .padding(16)
        }
    }
    
    // MARK: - Settings Tab
    @ViewBuilder
    private func SettingsTab() -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Engine Settings
                GroupBox("Engine Configuration") {
                    VStack(alignment: .leading, spacing: 12) {
                Picker("Engine", selection: $vm.engine) {
                    ForEach(Engine.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                 .onChange(of: vm.engine) { _ in vm.applyEngine(); Task { await vm.refresh() } }
                        
                if vm.engine == .turbo {
                            VStack(alignment: .leading, spacing: 12) {
                                EnhancedTextField("Turbo Base URL", text: $vm.turboBaseURL, placeholder: "https://ollama.com", icon: "globe")
                                EnhancedTextField("Turbo API Key", text: $vm.turboAPIKey, placeholder: "Enter your API key", icon: "key", isSecure: true)
                                
                                HStack(spacing: 8) {
                                    EnhancedButton("Save Key", icon: "key.fill", style: .success) { vm.saveTurboKey() }
                                    EnhancedButton("Delete Key", icon: "trash", style: .destructive) { vm.deleteTurboKey() }
                                    EnhancedButton("Apply Engine", icon: "arrow.clockwise", style: .secondary) { 
                                        vm.applyEngine(); Task { await vm.refresh() } 
                                    }
                                }
                                
                                Text("Turbo 모델 예: gpt-oss-20b, gpt-oss-120b (Preview)")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4)
                            }
                        }
                    }
                }
                
                // Installation
                GroupBox("Installation & Modes") {
                    VStack(alignment: .leading, spacing: 12) {
                HStack { Text("Installed"); Spacer(); Text(vm.isInstalled ? "✅" : "❌") }
                        
                                        HStack(spacing: 8) {
                            EnhancedButton("Install CLI", icon: "terminal", style: .primary, isEnabled: !vm.installing) { 
                                Task { await vm.installViaBrewCLI(); await vm.refresh() } 
                            }
                            
                            EnhancedButton("Install App", icon: "app", style: .secondary, isEnabled: !vm.installing) { 
                                Task { await vm.installViaBrewCask(); await vm.refresh() } 
                            }
                            
                            EnhancedButton("Download DMG", icon: "arrow.down.circle", style: .secondary) { 
                                vm.openDownloadPage() 
                            }
                        }
                        
                        Picker("Run Mode", selection: $vm.runMode) { 
                            ForEach(RunMode.allCases) { Text($0.rawValue).tag($0) } 
                        }
                    }
                }
                
                                // Server & Networking
                GroupBox("Server & Networking") {
                    VStack(alignment: .leading, spacing: 12) {
                        EnhancedTextField("OLLAMA_HOST", text: $vm.host, placeholder: "127.0.0.1:11434", icon: "network")
                        EnhancedTextField("OLLAMA_ORIGINS", text: $vm.origins, placeholder: "CORS origins (CSV)", icon: "globe")
                    }
                }
                
                // Performance & Limits
                GroupBox("Performance & Limits") {
                    VStack(alignment: .leading, spacing: 12) {
                        EnhancedTextField("OLLAMA_KEEP_ALIVE", text: $vm.keepAlive, placeholder: "e.g. 5m, 0, -1", icon: "clock")
                        EnhancedTextField("OLLAMA_MAX_LOADED_MODELS", text: $vm.maxLoaded, placeholder: "0=unlimited", icon: "memorychip")
                        EnhancedTextField("OLLAMA_NUM_PARALLEL", text: $vm.numParallel, placeholder: "1", icon: "cpu")
                        EnhancedTextField("OLLAMA_MAX_QUEUE", text: $vm.maxQueue, placeholder: "512", icon: "list.bullet")
                    }
                }
                
                                // Storage
                GroupBox("Storage") {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("OLLAMA_MODELS")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            
                            HStack {
                                TextField("Models directory", text: $vm.modelsPath)
                                    .textFieldStyle(.roundedBorder)
                                    .onChange(of: vm.modelsPath) { _ in
                                        vm.validateAndCreateModelsPath()
                                    }
                                
                                EnhancedButton("Browse", icon: "folder", style: .secondary) {
                                    vm.selectModelsPath()
                                }
                                
                                EnhancedButton("Reset", icon: "arrow.clockwise", style: .secondary) {
                                    vm.resetModelsPath()
                                }
                            }
                        }
                        
                        // Path validation status
                        if let error = vm.lastError, error.contains("models directory") {
                            HStack {
                                Image(systemName: "exclamationmark.triangle")
                                    .foregroundStyle(.red)
                                Text(error)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                            .padding(.horizontal, 4)
                        } else {
                            HStack {
                                Image(systemName: "checkmark.circle")
                                    .foregroundStyle(.green)
                                Text("Valid directory")
                                    .font(.caption)
                                    .foregroundStyle(.green)
                            }
                            .padding(.horizontal, 4)
                        }
                        
                        HStack(spacing: 8) { 
                            Spacer()
                            EnhancedButton("Reveal Models", icon: "folder", style: .secondary) { 
                                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: vm.modelsPath) 
                            }
                            EnhancedButton("Reveal Plist", icon: "doc.text", style: .secondary) { vm.revealPlist() }
                            EnhancedButton("Reveal Logs", icon: "doc.text.magnifyingglass", style: .secondary) { vm.revealLogs() }
                        }
                    }
                }
                
                                // Apply Settings
            HStack {
                    EnhancedButton("Apply & Restart Service", icon: "arrow.clockwise", style: .primary) { 
                        Task { await vm.restart() } 
                    }
                    
                    Spacer()
                }
            }
            .padding(16)
        }
    }
    
    // MARK: - Models Tab
    @ViewBuilder
    private func ModelsTab() -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // Model Management
            GroupBox("Model Management") {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(spacing: 12) {
                    HStack {
                            EnhancedTextField("Model Name", text: $vm.modelInput, placeholder: "e.g. llama3.2:latest", icon: "brain.head.profile")
                            
                            EnhancedButton("Pull", icon: "arrow.down.circle", style: .success, isEnabled: !vm.modelInput.isEmpty && !vm.pulling && vm.engine != .turbo) {
                                Task { await vm.pullModel() }
                            }
                            
                            EnhancedButton("Delete", icon: "trash", style: .destructive, isEnabled: !vm.modelInput.isEmpty && !vm.pulling && vm.engine != .turbo) {
                                Task { await vm.deleteModel() }
                            }
                        }
                        
                    if vm.pulling {
                            AnimatedProgressView(
                                progress: vm.pullProgress,
                                status: vm.pullStatus.isEmpty ? "Downloading…" : vm.pullStatus,
                                color: .blue
                            )
                    } else if !vm.pullStatus.isEmpty {
                            Text(vm.pullStatus)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal)
                    }
                }
            }
            }
            
            // Model Lists
            HStack(spacing: 16) {
                GroupBox("Installed Models (\(vm.tags.count))") {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(vm.tags) { model in
                                ModelCard(
                                    model: model,
                                    isRunning: vm.running.contains { $0.name == model.name }
                                ) {
                                    vm.modelInput = model.name
                                    Task { await vm.deleteModel() }
                                }
                            }
                        }
                        .padding(8)
                    }
                }
                .frame(maxWidth: .infinity)
                
                GroupBox("Running Models (\(vm.running.count))") {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(vm.running) { model in
                        HStack {
                                    Circle()
                                        .fill(.green)
                                        .frame(width: 8, height: 8)
                                    Text(model.name)
                                        .font(.headline)
                            Spacer()
                                    if let size = model.size {
                                        Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color(NSColor.controlBackgroundColor))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(.green.opacity(0.3), lineWidth: 1)
                                        )
                                )
                            }
                        }
                        .padding(8)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(16)
    }
    
    // MARK: - Logs Tab
    @ViewBuilder
    private func LogsTab() -> some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox("LaunchAgent Logs") {
                ScrollView { 
                    Text(vm.logText).font(.system(.caption, design: .monospaced)) 
                }
                .frame(maxHeight: .infinity)
            }
            
            HStack {
                Button("Refresh Logs") { vm.tailLogs() }
                Spacer()
                Button("Reveal Logs in Finder") { vm.revealLogs() }
            }
        }
        .padding(16)
    }
}

// MARK: - Enhanced UI Components

struct EnhancedStatusCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    let trend: TrendDirection?
    
    enum TrendDirection {
        case up, down, stable
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
                    HStack {
                Text(icon)
                    .font(.title2)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if let trend = trend {
                    trendIcon(for: trend)
                }
            }
            
            Text(value)
                .font(.title3)
                .fontWeight(.semibold)
                .foregroundStyle(color)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(NSColor.controlBackgroundColor))
                .shadow(color: .black.opacity(0.1), radius: 2, x: 0, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(color.opacity(0.3), lineWidth: 1)
        )
    }
    
    @ViewBuilder
    private func trendIcon(for trend: TrendDirection) -> some View {
        switch trend {
        case .up:
            Image(systemName: "arrow.up.right")
                .foregroundStyle(.green)
                .font(.caption)
        case .down:
            Image(systemName: "arrow.down.right")
                .foregroundStyle(.red)
                .font(.caption)
        case .stable:
            Image(systemName: "minus")
                .foregroundStyle(.orange)
                .font(.caption)
        }
    }
}

struct AnimatedProgressView: View {
    let progress: Double
    let status: String
    let color: Color
    
    @State private var isAnimating = false
    
    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(color.opacity(0.3), lineWidth: 4)
                    .frame(width: 40, height: 40)
                
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .frame(width: 40, height: 40)
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.5), value: progress)
                
                Text("\(Int(progress * 100))%")
                    .font(.caption)
                    .fontWeight(.semibold)
            }
            
            Text(status)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .scaleEffect(isAnimating ? 1.05 : 1.0)
        .animation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true), value: isAnimating)
        .onAppear {
            isAnimating = true
        }
    }
}

struct EnhancedButton: View {
    let title: String
    let icon: String?
    let action: () -> Void
    let style: ButtonStyle
    let isEnabled: Bool
    
    enum ButtonStyle {
        case primary, secondary, destructive, success
    }
    
    init(_ title: String, icon: String? = nil, style: ButtonStyle = .primary, isEnabled: Bool = true, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.style = style
        self.isEnabled = isEnabled
        self.action = action
    }
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon = icon {
                    Image(systemName: icon)
                }
                Text(title)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(backgroundColor)
            .foregroundStyle(foregroundColor)
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(borderColor, lineWidth: 1)
            )
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1.0 : 0.6)
        .scaleEffect(isEnabled ? 1.0 : 0.95)
        .animation(.easeInOut(duration: 0.1), value: isEnabled)
    }
    
    private var backgroundColor: Color {
        switch style {
        case .primary:
            return .accentColor
        case .secondary:
            return Color(NSColor.controlBackgroundColor)
        case .destructive:
            return .red
        case .success:
            return .green
        }
    }
    
    private var foregroundColor: Color {
        switch style {
        case .primary, .destructive, .success:
            return .white
        case .secondary:
            return .primary
        }
    }
    
    private var borderColor: Color {
        switch style {
        case .primary, .destructive, .success:
            return .clear
        case .secondary:
            return Color(NSColor.separatorColor)
        }
    }
}

struct FloatingActionButton: View {
    let icon: String
    let action: () -> Void
    let color: Color
    
    @State private var isPressed = false
    
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(
                    Circle()
                        .fill(color)
                        .shadow(color: .black.opacity(0.3), radius: 4, x: 0, y: 2)
                )
        }
        .buttonStyle(.plain)
        .scaleEffect(isPressed ? 0.95 : 1.0)
        .onLongPressGesture(minimumDuration: 0, maximumDistance: .infinity, pressing: { pressing in
            isPressed = pressing
        }, perform: {})
    }
}

struct EnhancedTextField: View {
    let title: String
    @Binding var text: String
    let placeholder: String
    let icon: String?
    let isSecure: Bool
    
    init(_ title: String, text: Binding<String>, placeholder: String = "", icon: String? = nil, isSecure: Bool = false) {
        self.title = title
        self._text = text
        self.placeholder = placeholder
        self.icon = icon
        self.isSecure = isSecure
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            
                HStack {
                if let icon = icon {
                    Image(systemName: icon)
                        .foregroundStyle(.secondary)
                }
                
                if isSecure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(NSColor.controlBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(NSColor.separatorColor), lineWidth: 1)
                    )
            )
        }
    }
}

struct ModelCard: View {
    let model: OllamaModel
    let isRunning: Bool
    let onDelete: () -> Void
    
    var body: some View {
                HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.name)
                    .font(.headline)
                    .lineLimit(1)
                
                if let size = model.size {
                    Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                if let modified = model.modified_at {
                    Text("Modified: \(formatDate(modified))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            
                    Spacer()
            
            VStack(spacing: 8) {
                if isRunning {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(.green)
                            .frame(width: 8, height: 8)
                        Text("Running")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
                
                Button("Delete") {
                    onDelete()
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.red)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(NSColor.controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(isRunning ? .green.opacity(0.3) : Color(NSColor.separatorColor), lineWidth: 1)
                )
        )
    }
    
    private func formatDate(_ dateString: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSS'Z'"
        if let date = formatter.date(from: dateString) {
            formatter.dateStyle = .short
            formatter.timeStyle = .short
            return formatter.string(from: date)
        }
        return dateString
    }
}


