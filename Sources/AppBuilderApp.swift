import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

@main
struct AppBuilderApp: App {
    var body: some Scene {
        WindowGroup {
            BuilderMainView()
                .preferredColorScheme(.dark)
        }
    }
}

struct BuilderMainView: View {
    @StateObject private var engine = CloudEngine()

    @AppStorage("gh_token") private var ghToken = ""
    @AppStorage("gh_owner") private var ghOwner = "zlodejkapuknula-cyber"
    @AppStorage("gh_repo") private var ghRepo = "AppBuilder-Cloud"

    @State private var targetOS: TargetOS = .ios
    @State private var sourceType: SourceType = .html
    @State private var appName = "MyGame"
    @State private var bundleID = "com.zlodej.mygame"
    @State private var webURL = "https://example.com"

    @State private var selectedFileName: String?
    @State private var selectedFileData: Data?
    @State private var showFilePicker = false

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var iconImage: UIImage?
    @State private var showShareSheet = false

    var body: some View {
        NavigationStack {
            Form {
                Section("1. Платформа и формат") {
                    Picker("Платформа", selection: $targetOS) {
                        ForEach(TargetOS.allCases) { os in
                            Text(os.title).tag(os)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("Тип исходника", selection: $sourceType) {
                        ForEach(SourceType.allCases) { type in
                            Text(type.title).tag(type)
                        }
                    }
                }

                Section("2. Исходный файл / Ссылка") {
                    if sourceType == .url {
                        TextField("https://...", text: $webURL)
                            .keyboardType(.URL)
                            .autocapitalization(.none)
                    } else {
                        Button {
                            showFilePicker = true
                        } label: {
                            HStack {
                                Image(systemName: "doc.badge.plus")
                                Text(selectedFileName ?? "Выбрать файл из Файлов...")
                            }
                        }
                    }
                }

                Section("3. Внешний вид приложения") {
                    TextField("Название приложения", text: $appName)
                    TextField("Bundle ID (com.name.app)", text: $bundleID)
                        .autocapitalization(.none)

                    HStack {
                        PhotosPicker(selection: $selectedPhoto, matching: .images) {
                            Label("Выбрать иконку (1024×1024)", systemImage: "app.dashed")
                        }
                        Spacer()
                        if let img = iconImage {
                            Image(uiImage: img)
                                .resizable()
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }

                Section {
                    Button {
                        Task {
                            await engine.startBuild(
                                token: ghToken, owner: ghOwner, repo: ghRepo,
                                targetOS: targetOS, sourceType: sourceType,
                                appName: appName, bundleID: bundleID, webURL: webURL,
                                fileData: selectedFileData, iconImage: iconImage
                            )
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if engine.isBuilding {
                                ProgressView().padding(.trailing, 8)
                            }
                            Text(engine.isBuilding ? "Идёт сборка..." : "Собрать \(targetOS.title)")
                                .fontWeight(.bold)
                            Spacer()
                        }
                    }
                    .disabled(engine.isBuilding)

                    if engine.isBuilding || engine.progress > 0 {
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView(value: engine.progress)
                            Text(engine.statusText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let err = engine.errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    if engine.downloadedFileURL != nil {
                        Button {
                            showShareSheet = true
                        } label: {
                            Label("Сохранить готовый пакет (.zip)", systemImage: "square.and.arrow.down")
                                .fontWeight(.semibold)
                                .foregroundStyle(.green)
                        }
                    }
                }

                Section("Настройки облачного завода") {
                    SecureField("GitHub Token (ghp_...)", text: $ghToken)
                    TextField("Владелец GitHub", text: $ghOwner)
                        .autocapitalization(.none)
                    TextField("Приватный репозиторий", text: $ghRepo)
                        .autocapitalization(.none)
                }
            }
            .navigationTitle("AppBuilder")
            .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.item]) { res in
                if case .success(let url) = res, url.startAccessingSecurityScopedResource() {
                    defer { url.stopAccessingSecurityScopedResource() }
                    selectedFileName = url.lastPathComponent
                    selectedFileData = try? Data(contentsOf: url)
                }
            }
            .onChange(of: selectedPhoto) { item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self),
                       let uiImg = UIImage(data: data) {
                        iconImage = uiImg
                    }
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let fileURL = engine.downloadedFileURL {
                    ShareSheet(items: [fileURL])
                }
            }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
