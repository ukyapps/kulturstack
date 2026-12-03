import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @State private var viewModel: SettingsViewModel
    @State private var isConfirmingWipe = false
    @State private var isConfirmingWipeAgain = false
    @State private var didWipe = false
    @State private var isPickingRestoreFile = false
    @State private var isPickingGoodreadsFile = false
    private let services: AppServices

    init(services: AppServices) {
        let info = Bundle.main.infoDictionary
        _viewModel = State(initialValue: SettingsViewModel(
            wipe: services.wipeUseCase,
            export: ExportUseCase(repository: services.mediaRepository),
            importer: services.importUseCase,
            history: services.importHistoryUseCase,
            version: info?["CFBundleShortVersionString"] as? String ?? "0",
            build: info?["CFBundleVersion"] as? String ?? "0"))
        self.services = services
    }

    #if DEBUG
    var viewModelForTesting: SettingsViewModel { viewModel }
    #endif

    private var isShowingImportSummary: Binding<Bool> {
        Binding(get: { viewModel.importSummary != nil }, set: { if !$0 { viewModel.importSummary = nil } })
    }

    private var isShowingRestoreSummary: Binding<Bool> {
        Binding(get: { viewModel.restoreSummary != nil }, set: { if !$0 { viewModel.restoreSummary = nil } })
    }

    var body: some View {
        Form {
            Section {
                LabeledContent(String(localized: "settings.language"), value: String(localized: "settings.language.system"))
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link(String(localized: "settings.language.open"), destination: url)
                }
            }
            Section {
                NavigationLink(String(localized: "settings.privacy")) { PrivacyView() }
                NavigationLink(String(localized: "settings.about")) { AboutView(versionLine: viewModel.versionLine) }
            }
            // Avant « Tout effacer », et c'est voulu : on propose de sauvegarder avant de
            // proposer de détruire. Sans Mac ni câble — la sauvegarde du Mac n'avait rien
            // vu passer pendant sept jours faute de téléphone branché (25/10).
            Section {
                if let file = viewModel.exportFile {
                    ShareLink(item: file) {
                        Label(String(localized: "settings.export"), systemImage: "square.and.arrow.up")
                    }
                } else {
                    Label(String(localized: "settings.export"), systemImage: "square.and.arrow.up")
                        .foregroundStyle(Color.textSecondary)
                }
                Button(String(localized: "settings.restore"), systemImage: "square.and.arrow.down") {
                    isPickingRestoreFile = true
                }
            } footer: {
                Text(viewModel.exportFooter)
            }
            // L'import d'un service extérieur est une autre affaire que la sauvegarde :
            // il fait entrer des années d'historique, pas récupérer les siennes.
            Section {
                Button(String(localized: "settings.import"), systemImage: "books.vertical") {
                    isPickingGoodreadsFile = true
                }
            } footer: {
                Text(String(localized: "settings.import.footer"))
            }
            Section {
                Button(String(localized: "settings.wipe"), role: .destructive) { isConfirmingWipe = true }
            } footer: {
                Text(String(localized: "settings.wipe.footer"))
            }
            #if DEBUG
            DebugSection()
            #endif
        }
        .task { viewModel.prepareExport() }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
            viewModel.prepareExport()
        }
        .alert(String(localized: "settings.export.failed"), isPresented: $viewModel.didFailToExport) {}
        .fileImporter(isPresented: $isPickingRestoreFile, allowedContentTypes: [.json]) { result in
            viewModel.restore(from: result)
        }
        .alert(String(localized: "settings.restore.failed"), isPresented: $viewModel.didFailToRestore) {}
        .alert(viewModel.restoreSummary ?? "", isPresented: isShowingRestoreSummary) {}
        .fileImporter(isPresented: $isPickingGoodreadsFile, allowedContentTypes: [.commaSeparatedText]) { result in
            viewModel.importGoodreads(from: result)
        }
        .alert(String(localized: "settings.import.failed"), isPresented: $viewModel.didFailToImport) {}
        .alert(viewModel.importSummary ?? "", isPresented: isShowingImportSummary) {}
        .navigationTitle(String(localized: "settings.title"))
        .navigationBarTitleDisplayMode(.inline)
        // Deux confirmations : effacer est irréversible, et la seule issue est un fichier
        // exporté avant — qui peut très bien ne pas exister.
        .confirmationDialog(String(localized: "settings.wipe.confirm.title"), isPresented: $isConfirmingWipe, titleVisibility: .visible) {
            Button(String(localized: "settings.wipe.confirm.action"), role: .destructive) { isConfirmingWipeAgain = true }
        } message: {
            Text(String(localized: "settings.wipe.confirm.message"))
        }
        .alert(String(localized: "settings.wipe.again.title"), isPresented: $isConfirmingWipeAgain) {
            Button(String(localized: "common.cancel"), role: .cancel) {}
            Button(String(localized: "settings.wipe.again.action"), role: .destructive) { didWipe = viewModel.wipeAll() }
        } message: {
            Text(String(localized: "settings.wipe.again.message"))
        }
        .alert(String(localized: "settings.wipe.failed"), isPresented: $viewModel.didFailToWipe) {}
        .alert(String(localized: "settings.wipe.done"), isPresented: $didWipe) {}
    }
}
