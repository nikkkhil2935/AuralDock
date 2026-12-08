#if os(macOS)
import SwiftUI
import AuralDockCore

private struct AutoEQEntry: Identifiable {
    let name: String
    let source: String
    let file: URL

    var id: URL { file }
}

struct AutoEQBrowser: View {
    let select: (Equalizer) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [AutoEQEntry] = []
    @State private var query = ""
    @State private var isLoading = true
    @State private var selected: AutoEQEntry?
    @State private var errorMessage: String?

    private static let root = URL(string: "https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results/")!

    private var results: [AutoEQEntry] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return Array(entries.lazy.filter { term.isEmpty || $0.name.localizedCaseInsensitiveContains(term) }.prefix(100))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Headphone Correction").font(.headline)
            TextField("Search headphone models", text: $query)
            if isLoading { ProgressView("Loading AutoEQ profiles") }
            if let errorMessage { Text(errorMessage).font(.footnote).foregroundStyle(.red) }
            List(results) { entry in
                Button {
                    selected = entry
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.name)
                        Text(entry.source).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            .disabled(selected != nil)
            if selected != nil { ProgressView("Applying correction") }
            HStack {
                Link("AutoEQ source", destination: URL(string: "https://github.com/jaakkopasanen/AutoEq")!)
                Spacer()
                Button("Close") { dismiss() }
            }
        }
        .padding(16)
        .frame(width: 420, height: 390)
        .task {
            do {
                let data = try await Self.load(Self.root.appendingPathComponent("INDEX.md"), limit: 2_097_152)
                if !Task.isCancelled { entries = Self.parseIndex(String(decoding: data, as: UTF8.self)) }
                if entries.isEmpty { errorMessage = "The catalog did not return any headphone profiles." }
            } catch {
                if !Task.isCancelled { errorMessage = "Could not load the AutoEQ catalog." }
            }
            isLoading = false
        }
        .task(id: selected?.id) {
            guard let entry = selected else { return }
            errorMessage = nil
            do {
                let data = try await Self.load(entry.file, limit: 65_536)
                let correction = try HeadphoneCorrection.parseParametricEQ(String(decoding: data, as: UTF8.self))
                try Task.checkCancellation()
                select(correction)
                dismiss()
            } catch {
                if !Task.isCancelled { errorMessage = "Could not load a compatible parametric profile for this result." }
            }
            selected = nil
        }
    }

    private static func parseIndex(_ text: String) -> [AutoEQEntry] {
        var entries: [AutoEQEntry] = []
        var seen: Set<URL> = []
        for line in text.split(separator: "\n") {
            guard line.hasPrefix("- ["), let start = line.range(of: "](./"),
                  let end = line.range(of: ") by ", options: .backwards),
                  start.upperBound < end.lowerBound else { continue }
            let name = String(line[line.index(line.startIndex, offsetBy: 3)..<start.lowerBound])
            let rawPath = String(line[start.upperBound..<end.lowerBound])
            guard let decoded = rawPath.removingPercentEncoding else { continue }
            let components = decoded.split(separator: "/")
            guard components.count >= 2, !components.contains(".."), !components.contains("."),
                  let model = components.last else { continue }
            var folder = root
            for component in components { folder.appendPathComponent(String(component)) }
            let file = folder.appendingPathComponent("\(model) ParametricEQ.txt")
            guard seen.insert(file).inserted else { continue }
            entries.append(AutoEQEntry(name: name, source: String(line[end.upperBound...]), file: file))
        }
        return entries
    }

    private static func load(_ url: URL, limit: Int) async throws -> Data {
        let (bytes, response) = try await URLSession.shared.bytes(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              response.url?.host == root.host, response.expectedContentLength <= limit else {
            throw BackendError.unsupported
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw BackendError.invalidSettings }
            data.append(byte)
        }
        return data
    }
}
#endif
