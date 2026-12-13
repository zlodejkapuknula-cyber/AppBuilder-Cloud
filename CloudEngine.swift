import Foundation
import UIKit

enum TargetOS: String, CaseIterable, Identifiable {
    case ios = "ios"
    case android = "android"
    var id: String { rawValue }
    var title: String { self == .ios ? "iOS (.ipa)" : "Android (.apk)" }
}

enum SourceType: String, CaseIterable, Identifiable {
    case html = "html"
    case zip = "zip"
    case url = "url"
    case swift = "swift"
    case cpp = "cpp"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .html: return "HTML файл"
        case .zip: return "ZIP архив сайта"
        case .url: return "Сайт по ссылке"
        case .swift: return "Код Swift (.swift)"
        case .cpp: return "Код C++ (.cpp)"
        }
    }
}

@MainActor
final class CloudEngine: ObservableObject {
    @Published var statusText = "Готов к сборке"
    @Published var isBuilding = false
    @Published var progress: Double = 0
    @Published var downloadedFileURL: URL?
    @Published var errorMessage: String?

    func startBuild(
        token: String,
        owner: String,
        repo: String,
        targetOS: TargetOS,
        sourceType: SourceType,
        appName: String,
        bundleID: String,
        webURL: String,
        fileData: Data?,
        iconImage: UIImage?
    ) async {
        guard !token.isEmpty else {
            errorMessage = "Укажи GitHub Token в разделе «Настройки завода»"
            return
        }
        isBuilding = true
        errorMessage = nil
        downloadedFileURL = nil
        progress = 0.1

        do {
            // 1. Загружаем иконку (если выбрана)
            if let img = iconImage, let png = img.pngData() {
                statusText = "Загрузка иконки приложения..."
                try await uploadFile(token: token, owner: owner, repo: repo, path: "payload/icon.png", data: png)
            }
            progress = 0.25

            // 2. Загружаем исходный файл (если не режим URL)
            if sourceType != .url {
                guard let data = fileData else {
                    throw NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "Файл не выбран!"])
                }
                statusText = "Отправка исходников в облако..."
                let remoteName: String
                switch sourceType {
                case .html: remoteName = "payload/index.html"
                case .zip: remoteName = "payload/bundle.zip"
                case .swift: remoteName = "payload/input.swift"
                case .cpp: remoteName = "payload/input.cpp"
                case .url: remoteName = ""
                }
                try await uploadFile(token: token, owner: owner, repo: repo, path: remoteName, data: data)
            }
            progress = 0.4

            // 3. Запускаем сборку (workflow_dispatch)
            statusText = "Запуск облачного компилятора..."
            try await triggerWorkflow(
                token: token, owner: owner, repo: repo,
                inputs: [
                    "target_os": targetOS.rawValue,
                    "app_name": appName,
                    "bundle_id": bundleID,
                    "source_type": sourceType.rawValue,
                    "web_url": webURL
                ]
            )

            // 4. Ждём завершения сборки (опрос статуса каждые 5 сек)
            statusText = "Компиляция \(targetOS.title) на сервере..."
            try await Task.sleep(nanoseconds: 6_000_000_000)

            var runID: Int?
            for _ in 0..<60 {
                let run = try await fetchLatestRun(token: token, owner: owner, repo: repo)
                runID = run.id
                if run.status == "completed" {
                    if run.conclusion == "success" {
                        break
                    } else {
                        throw NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "Ошибка сборки на сервере (\(run.conclusion ?? "fail"))"])
                    }
                }
                progress = min(0.88, progress + 0.02)
                try await Task.sleep(nanoseconds: 5_000_000_000)
            }

            guard let finalRunID = runID else {
                throw NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "Не удалось получить ID сборки"])
            }

            // 5. Скачиваем готовый архив с артефактом
            statusText = "Скачивание готового пакета..."
            progress = 0.92
            let savedURL = try await downloadArtifact(token: token, owner: owner, repo: repo, runID: finalRunID, appName: appName, targetOS: targetOS)
            downloadedFileURL = savedURL
            progress = 1.0
            statusText = "Готово! Файл собран."
        } catch {
            errorMessage = error.localizedDescription
            statusText = "Сборка прервана"
        }
        isBuilding = false
    }

    private func uploadFile(token: String, owner: String, repo: String, path: String, data: Data) async throws {
        let url = URL(string: "https://github.com")!
        var getReq = URLRequest(url: url)
        getReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        var existingSHA: String?
        if let (respData, _) = try? await URLSession.shared.data(for: getReq),
           let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any] {
            existingSHA = json["sha"] as? String
        }

        var putReq = URLRequest(url: url)
        putReq.httpMethod = "PUT"
        putReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        putReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = [
            "message": "upload \(path)",
            "content": data.base64EncodedString()
        ]
        if let sha = existingSHA { body["sha"] = sha }
        putReq.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (_, resp) = try await URLSession.shared.data(for: putReq)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 300 {
            throw NSError(domain: "", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Ошибка загрузки файла (\(http.statusCode))"])
        }
    }

    private func triggerWorkflow(token: String, owner: String, repo: String, inputs: [String: String]) async throws {
        let url = URL(string: "https://github.com")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["ref": "main", "inputs": inputs]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (_, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 300 {
            throw NSError(domain: "", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Не удалось запустить воркфлоу (\(http.statusCode)). Проверь токен и имя репозитория."])
        }
    }

    private func fetchLatestRun(token: String, owner: String, repo: String) async throws -> (id: Int, status: String, conclusion: String?) {
        let url = URL(string: "https://github.com")!
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, _) = try await URLSession.shared.data(for: req)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let runs = json?["workflow_runs"] as? [[String: Any]]
        let first = runs?.first
        return (first?["id"] as? Int ?? 0, first?["status"] as? String ?? "queued", first?["conclusion"] as? String)
    }

    private func downloadArtifact(token: String, owner: String, repo: String, runID: Int, appName: String, targetOS: TargetOS) async throws -> URL {
        let url = URL(string: "https://github.com")!
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, _) = try await URLSession.shared.data(for: req)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let artifacts = json?["artifacts"] as? [[String: Any]]
        guard let zipURLStr = artifacts?.first?["archive_download_url"] as? String, let zipURL = URL(string: zipURLStr) else {
            throw NSError(domain: "", code: 0, userInfo: [NSLocalizedDescriptionKey: "Артефакт сборки не найден"])
        }

        var dlReq = URLRequest(url: zipURL)
        dlReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (zipData, _) = try await URLSession.shared.data(for: dlReq)

        let cleanName = appName.replacingOccurrences(of: " ", with: "_")
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(cleanName)_\(targetOS.rawValue).zip")
        try zipData.write(to: outURL)
        return outURL
    }
}
