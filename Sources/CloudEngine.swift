import Foundation
import Combine
import UIKit

enum TargetOS: String, CaseIterable, Identifiable {
    case ios = "ios"
    case android = "android"
    case jit = "jit"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ios: return "iOS (.ipa)"
        case .android: return "Android (.apk)"
        case .jit: return "JIT (iOS)"
        }
    }
}

enum SourceType: String, CaseIterable, Identifiable {
    case html = "html", zip = "zip", url = "url", swift = "swift", cpp = "cpp"
    case python = "python", js = "js", kotlin = "kotlin", dart = "dart"
    case react = "react", pdf = "pdf", json = "json"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .html: return "HTML File (.html)"
        case .zip: return "Web Archive (.zip)"
        case .url: return "Website URL"
        case .swift: return "Swift Source (.swift)"
        case .cpp: return "C++ Source (.cpp)"
        case .python: return "Python Script (.py)"
        case .js: return "JavaScript (.js)"
        case .kotlin: return "Kotlin / Android (.kt)"
        case .dart: return "Flutter / Dart (.dart)"
        case .react: return "React / TSX (.tsx)"
        case .pdf: return "PDF Book / Doc (.pdf)"
        case .json: return "JSON Data App (.json)"
        }
    }

    var remoteFileName: String {
        switch self {
        case .html: return "payload/index.html"
        case .zip: return "payload/bundle.zip"
        case .swift: return "payload/input.swift"
        case .cpp: return "payload/input.cpp"
        case .python: return "payload/main.py"
        case .js: return "payload/app.js"
        case .kotlin: return "payload/Main.kt"
        case .dart: return "payload/main.dart"
        case .react: return "payload/App.tsx"
        case .pdf: return "payload/document.pdf"
        case .json: return "payload/data.json"
        case .url: return ""
        }
    }
}

@MainActor
final class CloudEngine: ObservableObject {
    @Published var statusText = "Ready to build"
    @Published var isBuilding = false
    @Published var progress: Double = 0
    @Published var downloadedFileURL: URL?
    @Published var errorMessage: String?

    @Published var deviceUserCode: String?
    @Published var deviceVerifyURL: URL?
    @Published var isAuthorizing = false

    private let apiBase = "https://api." + "github.com"
    private let webBase = "https://" + "github.com"
    private let factoryRepoName = "AppBuilder-Factory"

    func startDeviceLogin(clientID: String, onSuccess: @escaping (String, String) -> Void) async {
        isAuthorizing = true
        errorMessage = nil
        do {
            let codeURL = URL(string: "\(webBase)/login/device/code")!
            var req = URLRequest(url: codeURL)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: ["client_id": clientID, "scope": "repo workflow"])

            let (data, _) = try await URLSession.shared.data(for: req)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            guard let deviceCode = json?["device_code"] as? String,
                  let userCode = json?["user_code"] as? String,
                  let verifyStr = json?["verification_uri"] as? String else {
                throw NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "Invalid Client ID or Device Flow disabled"])
            }

            deviceUserCode = userCode
            deviceVerifyURL = URL(string: verifyStr)
            UIPasteboard.general.string = userCode

            let tokenURL = URL(string: "\(webBase)/login/oauth/access_token")!
            for _ in 0..<60 {
                try await Task.sleep(nanoseconds: 5_000_000_000)
                var tReq = URLRequest(url: tokenURL)
                tReq.httpMethod = "POST"
                tReq.setValue("application/json", forHTTPHeaderField: "Accept")
                tReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
                tReq.httpBody = try JSONSerialization.data(withJSONObject: [
                    "client_id": clientID,
                    "device_code": deviceCode,
                    "grant_type": "urn:ietf:params:oauth:grant-type:device_code"
                ])

                let (tData, _) = try await URLSession.shared.data(for: tReq)
                let tJson = try JSONSerialization.jsonObject(with: tData) as? [String: Any]
                if let accessToken = tJson?["access_token"] as? String {
                    let username = try await fetchUsername(token: accessToken)
                    try await ensureFactoryRepo(token: accessToken, owner: username)
                    deviceUserCode = nil
                    isAuthorizing = false
                    onSuccess(accessToken, username)
                    return
                }
            }
            throw NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "Authorization timed out"])
        } catch {
            errorMessage = error.localizedDescription
            isAuthorizing = false
        }
    }

    private func fetchUsername(token: String) async throws -> String {
        let url = URL(string: "\(apiBase)/user")!
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (d, _) = try await URLSession.shared.data(for: req)
        let j = try JSONSerialization.jsonObject(with: d) as? [String: Any]
        return j?["login"] as? String ?? ""
    }

    private func ensureFactoryRepo(token: String, owner: String) async throws {
        let createURL = URL(string: "\(apiBase)/user/repos")!
        var req = URLRequest(url: createURL)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "name": factoryRepoName,
            "private": true,
            "auto_init": true
        ])
        _ = try? await URLSession.shared.data(for: req)
        try await Task.sleep(nanoseconds: 2_000_000_000)

        let yamlText = makeFactoryWorkflowYAML()
        if let yamlData = yamlText.data(using: .utf8) {
            try await uploadFile(token: token, owner: owner, repo: factoryRepoName, branch: "main", path: ".github/workflows/build.yml", data: yamlData)
        }
    }

    private func makeFactoryWorkflowYAML() -> String {
        guard let url = Bundle.main.url(forResource: "factory_template", withExtension: "yml"),
              let str = try? String(contentsOf: url, encoding: .utf8) else {
            return ""
        }
        return str
    }
