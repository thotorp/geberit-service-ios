import SwiftUI
import ToiletKit

struct BackupView: View {
    @EnvironmentObject private var store: ToiletStore
    @State private var isImporting = false

    var body: some View {
        List {
            Section {
                if let work = store.backupWork {
                    BackupProgress(work: work)
                } else {
                    MainButton(title: tr("backup.make")) { Task { await store.makeBackup() } }
                }
            } footer: {
                Text(tr("backup.note"))
            }
            Section {
                if store.backups.isEmpty { Text(tr("backup.none")).foregroundStyle(.secondary) }
                ForEach(store.backups) { file in
                    NavigationLink { BackupPage(file: file) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Texts.moment(file.backup.madeAt))
                            Text(Texts.model(file.backup.model)).font(.footnote).foregroundStyle(.secondary)
                            if file.isAutomatic { Text(tr("backup.automatic")).font(.footnote).foregroundStyle(.secondary) }
                        }
                    }
                }
                .onDelete { rows in rows.map { store.backups[$0] }.forEach(store.deleteBackup) }
                Button(tr("backup.import")) { isImporting = true }
            } header: {
                Text(tr("backup.saved"))
            } footer: {
                Text(tr("backup.phoneNote"))
            }
            .disabled(store.backupWork != nil)
        }
        .navigationTitle(tr("backup.title"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(store.backupWork != nil)
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { store.importBackup(from: url) }
        }
    }
}

private struct BackupProgress: View {
    let work: BackupWork

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr(work.isWriting ? "backup.writing" : "backup.reading"))
            ProgressView(value: Double(work.done), total: Double(max(work.total, work.done, 1)))
        }
        .padding(.vertical, 4)
    }
}

private struct BackupPage: View {
    @EnvironmentObject private var store: ToiletStore
    @State private var isAsking = false
    let file: BackupFile

    var body: some View {
        List {
            Section {
                LabeledContent(tr("backup.date"), value: Texts.moment(file.backup.madeAt))
                LabeledContent(tr("backup.model"), value: Texts.model(file.backup.model))
                LabeledContent(tr("settings.title"), value: file.backup.values.count.formatted())
                if file.isAutomatic { Text(tr("backup.automatic")).foregroundStyle(.secondary) }
            }
            Section {
                if let work = store.backupWork {
                    BackupProgress(work: work)
                } else {
                    MainButton(title: tr("backup.restore")) { isAsking = true }
                }
            } footer: {
                Text(tr("backup.restoreNote"))
            }
            Section { ShareLink(tr("backup.share"), item: file.url) }
                .disabled(store.backupWork != nil)
        }
        .navigationTitle(tr("backup.title"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(store.backupWork != nil)
        .confirmationDialog(tr("backup.ask"), isPresented: $isAsking, titleVisibility: .visible) {
            Button(tr("backup.restore")) { Task { await store.restore(file.backup) } }
            Button(tr("common.cancel"), role: .cancel) {}
        }
    }
}
