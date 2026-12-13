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

    private let ghToken = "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"
    private let ghOwner = "zlodejkapuknula-cyber"
    private let ghRepo = "Factory-Cloud"
    private let ghBranch = "main"

    @State private var targetOS: TargetOS = .ios
    @State private var sourceType: SourceType = .html
    @State private var appName = "MyApp"
    @State private var bundleID = "com.zlodej.myapp"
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
                Section("1. Platform & Format") {
                    Picker("Target OS", selection: $targetOS) {
                        ForEach(TargetOS.allCases) { os in
                            Text(os.title).tag(os)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("Source Type", selection: $sourceType) {
                        ForEach(SourceType.allCases) { type in
                            Text(type.title).tag(type)
                        }
                    }
                }

                Section("2. Source Input") {
                    if sourceType == .url {
                        TextField("https://...", text: $webURL)
                            .keyboardType(.URL)
                            .autocapitalization(.none)
                    } else {
                        Button {
                            showFilePicker = true
                        } label: {
                            Label(selectedFileName ?? "Select File from Files...", systemImage: "doc.badge.plus")
                        }
                    }
                }

                Section("3. App Appearance") {
                    TextField("App Name", text: $appName)
                    TextField("Bundle ID (com.name.app)", text: $bundleID)
                        .autocapitalization(.none)

                    HStack {
                        PhotosPicker(selection: $selectedPhoto, matching: .images) {
                            Label("App Icon (1024×1024)", systemImage: "app.dashed")
                        }
                        Spacer()
                        if let img = iconImage {
                            Image(uiImage: img)
                                .resizable()
                                .frame(width: 40, height: 40)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }

                Section {
                    Button {
                        Task {
                            await engine.startBuild(
                                token: ghToken, owner: ghOwner, repo: ghRepo, branch: ghBranch,
                                targetOS: targetOS, sourceType: sourceType,
                                appName: appName, bundleID: bundleID, webURL: webURL,
                                fileData: selectedFileData, iconImage: iconImage
                            )
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if engine.isBuilding {
                                ProgressView().padding(.trailing, 6)
                            }
                            Text(engine.isBuilding ? "Building..." : "Build \(targetOS.title)")
                                .bold()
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
                            Label("Save Built Package (.zip)", systemImage: "square.and.arrow.down")
                                .foregroundStyle(.green)
                                .bold()
                        }
                    }
                }
            }
            .navigationTitle("AppBuilder")
            .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.item]) { res in
                if case .success(let u) = res, u.startAccessingSecurityScopedResource() {
                    defer { u.stopAccessingSecurityScopedResource() }
                    selectedFileName = u.lastPathComponent
                    selectedFileData = try? Data(contentsOf: u)
                }
            }
            .onChange(of: selectedPhoto) { item in
                Task {
                    if let d = try? await item?.loadTransferable(type: Data.self),
                       let ui = UIImage(data: d) {
                        iconImage = ui
                    }
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let u = engine.downloadedFileURL {
                    ShareSheet(items: [u])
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
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
