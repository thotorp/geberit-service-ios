import Foundation
import ToiletKit
import UIKit

/// Everything the app has read about the toilet, as a PDF for a service technician.
@MainActor
struct ServiceReport {
    private struct Part {
        let title: String
        let lines: [String]
    }

    let store: ToiletStore
    let hasSerialNumber: Bool
    /// Each fault once, without the log.
    let isShort: Bool

    /// Writes the file in the folder iOS empties by itself.
    func file() throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let name = isShort ? "geberit-service-report-short" : "geberit-service-report"
        let url = URL.temporaryDirectory.appending(path: "\(name)-\(formatter.string(from: Date())).pdf")
        try pdf().write(to: url, options: .atomic)
        return url
    }

    private var parts: [Part] {
        let information = Part(title: tr("home.info"), lines: device)
        let use = [
            Part(title: tr("home.data"), lines: maintenance),
            Part(title: tr("statistics.title"), lines: statistics)
        ]
        // The faults are what the short report is for, so there they come first.
        let all = isShort
            ? [information, Part(title: tr("faults.codes"), lines: shortFaults)] + use
            : [information] + use + [
                Part(title: tr("faults.codes"), lines: faults),
                Part(title: tr("faults.log"), lines: log)
            ]
        return all.filter { !$0.lines.isEmpty }
    }

    private func line(_ title: String, _ value: String?) -> [String] { value.map { ["\(title): \($0)"] } ?? [] }

    private var device: [String] {
        let identification = store.identification.value
        let model = Texts.model(store.model)
        var all = line(tr("backup.model"), store.isDemo ? "\(model), \(tr("tour.title"))" : model)
        all += line(tr("home.article"), identification?.articleNumber)
        if hasSerialNumber { all += line(tr("home.serial"), identification?.serialNumber) }
        all += line(tr("home.produced"), identification?.productionDate)
        all += line(tr("home.commissioned"), store.commissioningDate.value)
        for (module, version) in (store.firmware.value?.modules ?? [:]).sorted(by: { $0.key < $1.key }) {
            all += line("\(tr("home.firmware")), \(Texts.module(module))", version)
        }
        return all
    }

    private var maintenance: [String] {
        var all: [String] = []
        if let figures = store.descaling.value {
            if store.model.hasClock { all += line(tr("home.lastDescaling"), Texts.day(figures.lastDescaling)) }
            all += line(tr("home.nextDescaling"), Texts.days(figures.daysUntilDescaling))
            all += line(tr("descaling.locked"), Texts.days(figures.daysUntilDescaling + figures.daysOfGrace))
            all += line(tr("home.descalings"), figures.numberOfDescalings.formatted())
        }
        if let filter = store.filter.value {
            all += line(tr("filter.last"), Texts.day(filter.lastChange))
            all += line(tr("home.nextFilter"), Texts.filterDays(filter))
            all += line(tr("filter.count"), filter.numberOfChanges?.formatted())
        }
        all += line(CounterLine.armCleanings.title, store.armCleanings.value?.formatted())
        let hardness = [tr("hardness.soft"), tr("hardness.medium"), tr("hardness.hard")]
        all += line(tr("hardness.title"), store.setting(.common(.waterHardness)).value.map { hardness[$0] })
        if let positions = store.positions.value {
            if store.has(.lid) { all += line(tr("positions.lid"), "\(positions.lid)") }
            all += line(tr("part.showerArm"), "\(positions.showerArm)")
            all += line(tr("part.dryerArm"), "\(positions.dryerArm)")
        }
        return all
    }

    private var statistics: [String] {
        guard let values = store.counters.value else { return [] }
        func lines(_ all: [CounterLine], _ start: String = "") -> [String] {
            CounterLine.shown(all, values) { store.has($0) }
                .flatMap { line(start + $0.title, $0.text(values[$0.id] ?? 0)) }
        }
        return lines(CounterLine.use)
            + lines(CounterLine.analStarts, "\(tr("statistics.startedFrom", tr("part.analShower"))), ")
            + lines(CounterLine.ladyStarts, "\(tr("statistics.startedFrom", tr("part.ladyShower"))), ")
            + lines(CounterLine.profiles)
            + lines(CounterLine.time)
    }

    /// What otherwise stands first in the log must be said here when there is no log.
    private var shortFaults: [String] {
        guard store.errors.value != nil else { return [] }
        if faults.isEmpty { return [tr("faults.none")] }
        return (store.clockNote.map { [$0] } ?? []) + faults
    }

    /// Each code once, with how often and when last. All the times are in the log below.
    private var faults: [String] {
        ErrorSummary.list(store.correctedErrors).map {
            // The same paragraph, on a new line.
            "\(Texts.errorCode($0.code)) \(Texts.error($0.code))\u{2028}\(Texts.occurrences($0))"
        }
    }

    private var log: [String] {
        guard store.errors.value != nil else { return [] }
        let entries = store.logEntries
        if entries.isEmpty { return [tr("faults.none")] }
        let note = store.clockNote.map { [$0] } ?? []
        return note + entries.map { entry in
            (entry.date.map { "\(Texts.moment($0)) " } ?? "") + Texts.logText(entry)
        }
    }

    // MARK: PDF

    /// One line of the report. It is never divided between two pages.
    private struct Paragraph {
        let text: NSAttributedString
        let height: CGFloat
        let spaceBefore: CGFloat
        /// A heading stays on the same page as the line after it.
        let isHeading: Bool
    }

    /// A4 with margins, in points.
    private static let page = CGRect(x: 0, y: 0, width: 595, height: 842)
    private static let area = page.insetBy(dx: 45, dy: 50)
    private static let drawing: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    private var paragraphs: [Paragraph] {
        var all: [Paragraph] = []
        func add(_ line: String, _ font: UIFont, before: CGFloat = 3, isHeading: Bool = false) {
            let style = NSMutableParagraphStyle()
            // Lines that go on under each other are easier to tell apart.
            style.headIndent = 12
            let text = NSAttributedString(string: line, attributes: [
                .font: font, .foregroundColor: UIColor.black, .paragraphStyle: style
            ])
            let room = CGSize(width: Self.area.width, height: .greatestFiniteMagnitude)
            let height = text.boundingRect(with: room, options: Self.drawing, context: nil).height
            all.append(Paragraph(text: text, height: height.rounded(.up), spaceBefore: before, isHeading: isHeading))
        }
        add("Geberit AquaClean \(Texts.model(store.model))", .boldSystemFont(ofSize: 20))
        add("\(tr(isShort ? "report.short" : "report.title")), \(Texts.moment(Date()))", .systemFont(ofSize: 11))
        for part in parts {
            add(part.title, .boldSystemFont(ofSize: 14), before: 16, isHeading: true)
            for line in part.lines { add(line, .systemFont(ofSize: 11)) }
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        add("Geberit Service (Unofficial) \(version)", .systemFont(ofSize: 9), before: 20)
        return all
    }

    private func pdf() -> Data {
        let all = paragraphs
        return UIGraphicsPDFRenderer(bounds: Self.page).pdfData { context in
            context.beginPage()
            var y = Self.area.minY
            for (index, paragraph) in all.enumerated() {
                var needed = paragraph.height
                if paragraph.isHeading, index + 1 < all.count {
                    needed += all[index + 1].spaceBefore + all[index + 1].height
                }
                if y > Self.area.minY {
                    y += paragraph.spaceBefore
                    if y + needed > Self.area.maxY {
                        context.beginPage()
                        y = Self.area.minY
                    }
                }
                let place = CGRect(x: Self.area.minX, y: y, width: Self.area.width, height: paragraph.height)
                paragraph.text.draw(with: place, options: Self.drawing, context: nil)
                y += paragraph.height
            }
        }
    }
}
