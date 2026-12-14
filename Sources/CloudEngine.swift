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
}
        func startBuild(token: String, owner: String, targetOS: TargetOS, sourceType: SourceType, appName: String, bundleID: String, webURL: String, fileData: Data?, iconImage: UIImage?) async {
        isBuilding = true
        errorMessage = nil
        downloadedFileURL = nil
        progress = 0.1

        do {
            if let img = iconImage, let png = img.pngData() {
                statusText = "Uploading app icon..."
                try await uploadFile(token: token, owner: owner, repo: factoryRepoName, branch: "main", path: "payload/icon.png", data: png)
            }
            progress = 0.25

            if sourceType != .url {
                guard let data = fileData else {
                    throw NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "Please select a source file first!"])
                }
                statusText = "Uploading \(sourceType.title)..."
                try await uploadFile(token: token, owner: owner, repo: factoryRepoName, branch: "main", path: sourceType.remoteFileName, data: data)
            }
            progress = 0.45

            statusText = "Triggering cloud compiler..."
            try await triggerWorkflow(token: token, owner: owner, repo: factoryRepoName, branch: "main", inputs: [
                "target_os": targetOS.rawValue,
                "app_name": appName,
                "bundle_id": bundleID,
                "source_type": sourceType.rawValue,
                "web_url": webURL
            ])

            statusText = "Compiling \(targetOS.title)..."
            try await Task.sleep(nanoseconds: 6_000_000_000)

            var runID = 0
            for _ in 0..<60 {
                let run = try await fetchLatestRun(token: token, owner: owner, repo: factoryRepoName)
                runID = run.id
                if run.status == "completed" {
                    if run.conclusion == "success" { break }
                    throw NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "Build failed (\(run.conclusion ?? "error"))"])
                }
                progress = min(0.88, progress + 0.02)
                try await Task.sleep(nanoseconds: 5_000_000_000)
            }

            statusText = "Downloading built package..."
            progress = 0.94
            downloadedFileURL = try await downloadArtifact(token: token, owner: owner, repo: factoryRepoName, runID: runID, appName: appName, targetOS: targetOS)
            progress = 1.0
            statusText = "Done! Ready to install."
        } catch {
            errorMessage = error.localizedDescription
            statusText = "Build aborted"
        }
        isBuilding = false
    }

    private func uploadFile(token: String, owner: String, repo: String, branch: String, path: String, data: Data) async throws {
        let url = URL(string: "\(apiBase)/repos/\(owner)/\(repo)/contents/\(path)")!
        var getReq = URLRequest(url: url)
        getReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        var sha: String?
        if let (d, _) = try? await URLSession.shared.data(for: getReq),
           let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            sha = j["sha"] as? String
        }

        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = [
            "message": "upload \(path)",
            "content": data.base64EncodedString(),
            "branch": branch
        ]
        if let sha = sha { body["sha"] = sha }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (_, resp) = try await URLSession.shared.data(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode >= 300 {
            throw NSError(domain: "", code: h.statusCode, userInfo: [NSLocalizedDescriptionKey: "Upload failed (\(h.statusCode))"])
        }
    }

    private func triggerWorkflow(token: String, owner: String, repo: String, branch: String, inputs: [String: String]) async throws {
        let url = URL(string: "\(apiBase)/repos/\(owner)/\(repo)/actions/workflows/build.yml/dispatches")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["ref": branch, "inputs": inputs])
        let (_, resp) = try await URLSession.shared.data(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode >= 300 {
            throw NSError(domain: "", code: h.statusCode, userInfo: [NSLocalizedDescriptionKey: "Trigger failed (\(h.statusCode))"])
        }
    }

    private func fetchLatestRun(token: String, owner: String, repo: String) async throws -> (id: Int, status: String, conclusion: String?) {
        let url = URL(string: "\(apiBase)/repos/\(owner)/\(repo)/actions/runs?per_page=1")!
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (d, _) = try await URLSession.shared.data(for: req)
        let j = try JSONSerialization.jsonObject(with: d) as? [String: Any]
        let r = (j?["workflow_runs"] as? [[String: Any]])?.first
        return (r?["id"] as? Int ?? 0, r?["status"] as? String ?? "queued", r?["conclusion"] as? String)
    }

    private func downloadArtifact(token: String, owner: String, repo: String, runID: Int, appName: String, targetOS: TargetOS) async throws -> URL {
        let url = URL(string: "\(apiBase)/repos/\(owner)/\(repo)/actions/runs/\(runID)/artifacts")!
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (d, _) = try await URLSession.shared.data(for: req)
        let j = try JSONSerialization.jsonObject(with: d) as? [String: Any]
        guard let zipStr = ((j?["artifacts"] as? [[String: Any]])?.first?["archive_download_url"] as? String),
              let zipURL = URL(string: zipStr) else {
            throw NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "Artifact not found"])
        }
        var dl = URLRequest(url: zipURL)
        dl.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (zipData, _) = try await URLSession.shared.data(for: dl)
        let cleanName = appName.replacingOccurrences(of: " ", with: "_")
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("\(cleanName)_\(targetOS.rawValue).zip")
        try zipData.write(to: out)
        return out
    }
}
