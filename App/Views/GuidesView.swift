import SafariServices
import SwiftUI
import ToiletKit

struct GuidesView: View {
    private struct Page: Identifiable {
        let title: String
        let url: URL
        var id: URL { url }
    }

    @EnvironmentObject private var store: ToiletStore
    @State private var page: Page?

    var body: some View {
        List {
            Section { Picture("maintenanceGuides") }
            Section {
                ForEach(pages) { item in
                    Button { page = item } label: {
                        HStack {
                            Text(item.title).foregroundStyle(Color.primary)
                            Spacer()
                            Image(systemName: "arrow.up.right.square").foregroundStyle(.secondary)
                        }
                    }
                }
            } footer: {
                Text(tr("guides.web"))
            }
            Section {
                ShareLink(tr("log.share"), item: store.log.joined(separator: "\n"))
            } footer: {
                Text(tr("guides.logNote"))
            }
            Section { NavigationLink(tr("about.title")) { AboutView() } }
        }
        .navigationTitle(tr("guides.title"))
        .navigationBarTitleDisplayMode(.inline)
        // Inside the app: another app in front would let go of the toilet.
        .sheet(item: $page) { SafariView(url: $0.url).ignoresSafeArea() }
    }

    /// In Norwegian straight to the parts of this model. Outside Norway Geberit's own page for
    /// choosing a country.
    private var catalogue: String {
        guard tr("language") == "nb" else { return "https://catalog.geberit.com/" }
        return "https://catalog.geberit.no/no-NO/" + partsPage
    }

    private var partsPage: String {
        switch store.model {
        case .meraComfort, .meraClassic: return "spare-part/SPT_461002"
        case .meraFloorStanding: return "spare-part/SPT_1274983"
        case .sela: return "spare-part/SPT_917267"
        // A Tuma has one list for the seat and one for the whole toilet: all shower toilets, to choose from.
        case .tumaComfort, .tumaClassic, .cama, .alba, .unknown: return "systems/CH1_3290989"
        }
    }

    private var pages: [Page] {
        let manuals = Texts.manuals(store.model)
        return [
            (tr("guides.use"), Manuals.address(manuals?.use)),
            (tr("guides.maintenance"), Manuals.address(manuals?.maintenance)),
            (tr("guides.parts"), URL(string: catalogue))
        ].compactMap { title, address in address.map { Page(title: title, url: $0) } }
    }
}

private struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

private struct AboutView: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? tr("common.unknown")
    }

    var body: some View {
        List {
            Section { LabeledContent(tr("about.version"), value: version) }
            Section {
                Text(tr("about.private"))
                Text(tr("about.tested"))
                Text(tr("about.risk"))
                Text(tr("about.translated"))
                Text(tr("about.noServer"))
            }
            Section(tr("about.thanks")) {
                Text(tr("about.credit"))
                Text(verbatim: "jens62/geberit-aquaclean")
                Text(verbatim: "thomas-bingel/geberit-aquaclean")
                Text(verbatim: "barloew/geberit-aquaclean-bridge-for-esp")
            }
        }
        .navigationTitle(tr("about.title"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
