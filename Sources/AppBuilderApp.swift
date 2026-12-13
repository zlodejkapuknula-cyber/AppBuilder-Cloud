import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

enum InstallMethod: String, CaseIterable, Identifiable {
    case sideloadly = "sideloadly"
    case certificate = "certificate"
    var id: String { rawValue }
    var title: String {
        self == .sideloadly ? "Sideloadly / Apple ID" : "Custom Cert (.p12)"
    }
}

enum JITMethod: String, CaseIterable, Identifiable {
    case pairing = "pairing"
    case plist = "plist"
    var id: String { rawValue }
    var title: String {
        self == .pairing ? "Pair File (iOS 17–26+)" : "Plist / Entitlements"
    }
}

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
    @Environment(\.openURL) private var openURL

    private let ghToken = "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"
    private let ghOwner = "zlodejkapuknula-cyber"
    private let ghRepo = "Factory-Cloud"
    private let ghBranch = "main"

    @State private var targetOS: TargetOS = .ios
    @State private var sourceType: SourceType = .html
    @State private var installMethod: InstallMethod = .sideloadly
    @State private var jitMethod: JITMethod = .pairing

    @State private var appName = "MyApp"
    @State private var bundleID = "com.zlodej.myapp"
    @State private var webURL = "https://example.com"

    @State private var selectedFileName: String?
    @State private var selectedFileData: Data?
    @State private var activePicker: PickerTarget?

    @State private var p12FileName: String?
    @State private var p12Data: Data?
    @State private var p12Password = ""
    @State private var provisionFileName: String?
    @State private var provisionData: Data?
    @State private var appleIDEmail = ""

    @State private var pairFileName: String?
    @State private var pairFileData: Data?
    @State private var plistFileName: String?
    @State private var plistFileData: Data?
    @State private var jitStatusMessage: String?

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var iconImage: UIImage?
    @State private var showShareSheet = false

    enum PickerTarget: Identifiable {
        case source, p12, provision, pairFile, plistFile
        var id: Int { hashValue }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("1. Platform & Mode") {
                    Picker("Target Mode", selection: $targetOS) {
                        ForEach(TargetOS.allCases) { os in
                            Text(os.title).tag(os)
                        }
                    }
                    .pickerStyle(.segmented)

                    if targetOS != .jit {
                        Picker("Source Type", selection: $sourceType) {
                            ForEach(SourceType.allCases) { type in
                                Text(type.title).tag(type)
                            }
                        }
                    }
                }

                if targetOS == .jit {
                    Section("2. JIT Activation Method") {
                        Picker("JIT Mode", selection: $jitMethod) {
                            ForEach(JITMethod.allCases) { method in
                                Text(method.title).tag(method)
                            }
                        }
                        .pickerStyle(.segmented)

                        TextField("Target App Bundle ID", text: $bundleID)
                            .autocapitalization(.none)

                        if jitMethod == .pairing {
                            Button {
                                activePicker = .pairFile
                            } label: {
                                Label(pairFileName ?? "Select Pairing File (.mobiledevicepairing)...", systemImage: "iphone.radiowaves.left.and.right")
                            }
                            Text("Uses local device pairing record (iOS 17–26+ / StikJIT / SideStore) to enable JIT on-device.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Button {
                                activePicker = .plistFile
                            } label: {
                                Label(plistFileName ?? "Select Info.plist / Entitlements...", systemImage: "doc.badge.gearshape")
                            }
                            Text("Injects get-task-allow & allow-jit flags into Info.plist / entitlements.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Section {
                        Button {
                            triggerJITActivation()
                        } label: {
                            HStack {
                                Spacer()
                                Image(systemName: "bolt.fill")
                                Text("Enable JIT for \(bundleID)")
                                    .bold()
                                Spacer()
                            }
                        }

                        if let msg = jitStatusMessage {
                            Text(msg)
                                .font(.caption)
                                .foregroundStyle(.green)
                        }
                    }
                } else {
                    Section("2. Source Input") {
                        if sourceType == .url {
                            TextField("https://...", text: $webURL)
                                .keyboardType(.URL)
                                .autocapitalization(.none)
                        } else {
                            Button {
                                activePicker = .source
                            } label: {
                                Label(selectedFileName ?? "Select Source File...", systemImage: "doc.badge.plus")
                            }
                        }
                    }

                    if targetOS == .ios {
                        Section("3. Install as App (iOS Signing)") {
                            Picker("Signing Method", selection: $installMethod) {
                                ForEach(InstallMethod.allCases) { method in
                                    Text(method.title).tag(method)
                                }
                            }
                            .pickerStyle(.segmented)

                            if installMethod == .certificate {
                                Button {
                                    activePicker = .p12
                                } label: {
                                    Label(p12FileName ?? "Select Certificate (.p12)...", systemImage: "key.fill")
                                }

                                SecureField("Certificate Password (.p12)", text: $p12Password)

                                Button {
                                    activePicker = .provision
                                } label: {
                                    Label(provisionFileName ?? "Select Provisioning Profile...", systemImage: "doc.text.fill")
                                }
                            } else {
                                TextField("Apple ID (for Sideloadly / AltStore)", text: $appleIDEmail)
                                    .keyboardType(.emailAddress)
                                    .autocapitalization(.none)
                                Text("Builds an unsigned .ipa ready to push directly to Sideloadly or AltStore.")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Section("4. App Appearance") {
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
                                Text(engine.isBuilding ? "Building..." : "Build & Install \(targetOS.title)")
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
Label("Install / Send to Sideloadly", systemImage: "arrow.down.app.fill")
.foregroundStyle(.green)
.bold()
}
}
}
}
}
.navigationTitle("AppBuilder")
.fileImporter(
isPresented: Binding(get: { activePicker != nil }, set: { if !$0 { activePicker = nil } }),
allowedContentTypes: [.item]
) { res in
guard case .success(let u) = res, u.startAccessingSecurityScopedResource() else { return }
defer { u.stopAccessingSecurityScopedResource() }
let data = try? Data(contentsOf: u)
switch activePicker {
case .source:
selectedFileName = u.lastPathComponent
selectedFileData = data
case .p12:
p12FileName = u.lastPathComponent
p12Data = data
case .provision:
provisionFileName = u.lastPathComponent
provisionData = data
case .pairFile:
pairFileName = u.lastPathComponent
pairFileData = data
case .plistFile:
plistFileName = u.lastPathComponent
plistFileData = data
case .none:
break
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
private func triggerJITActivation() {
if jitMethod == .pairing {
jitStatusMessage = "Pairing handshake queued for (bundleID). Handing off to local JIT bridge..."
if let url = URL(string: "stikjit://enable?bundleID=(bundleID)") {
openURL(url)
}
} else {
jitStatusMessage = "JIT Entitlements (get-task-allow) prepared for (bundleID)."
if let url = URL(string: "altstore://enableJIT?bundleID=(bundleID)") {
openURL(url)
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