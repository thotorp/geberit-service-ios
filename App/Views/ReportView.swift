import PDFKit
import SwiftUI

struct ReportView: View {
    @EnvironmentObject private var store: ToiletStore
    @State private var isShort = Example.page == "report-short"
    @State private var hasSerialNumber = false
    @State private var isMaking = false
    @State private var file: URL?
    @State private var message: String?

    var body: some View {
        List {
            Section {
                Toggle(tr("report.short"), isOn: $isShort).disabled(isMaking)
            } footer: {
                Text(tr("report.shortNote"))
            }
            Section {
                Toggle(tr("report.serial"), isOn: $hasSerialNumber).disabled(isMaking)
                if let file {
                    ShareLink(tr("report.share"), item: file)
                }
            } footer: {
                Text(tr("report.note"))
            }
            if let file {
                Section { PDFPages(file: file).frame(height: 480) }
                    .listRowInsets(EdgeInsets())
            } else {
                Section { MainButton(title: tr("report.make"), isBusy: isMaking) { Task { await make() } } }
            }
        }
        .navigationTitle(tr("report.title"))
        .navigationBarTitleDisplayMode(.inline)
        .keepsScreenOn()
        .onChange(of: isShort) { file = nil }
        .onChange(of: hasSerialNumber) { file = nil }
        .task { if Example.isShown { await make() } }
        .message($message)
    }

    private func make() async {
        isMaking = true
        defer { isMaking = false }
        if !Example.isShown, let reason = await store.readForReport() {
            message = reason
            return
        }
        do {
            file = try ServiceReport(store: store, hasSerialNumber: hasSerialNumber, isShort: isShort).file()
        } catch {
            message = tr("backup.fileFailed")
        }
    }
}

private struct PDFPages: UIViewRepresentable {
    let file: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.document = PDFDocument(url: file)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
}
