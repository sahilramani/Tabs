#!/usr/bin/env python3
"""Temporary: builds variants of the trash screen, to find what hangs iOS 17.5."""
import pathlib, re

trash = pathlib.Path("Tabs/Views/TrashView.swift")
source = trash.read_text()
start = source.index("struct TrashView: View {")
end = source.index("/// A trashed subscription:")
original = source[start:end]

dismiss = "    @Environment(\\.dismiss) private var dismiss\n"
query = '''    @Query(filter: #Predicate<Subscription> { $0.deletedAt != nil })
    private var trashed: [Subscription]
'''
body = "    var body: some View {\n        Group {\n"
for part in (dismiss, query, body):
    assert original.count(part) == 1, part


def traced(text, name):
    return text.replace("struct TrashView: View {", f"struct {name}: View {{").replace(
        body, "    var body: some View {\n        let _ = Scratch.trace(Self.self)\n        Group {\n"
    )


variants = {
    "TrashNoDismiss": original.replace(dismiss, "    private func dismiss() {}\n"),
    "TrashNoPredicate": original.replace(query, '''    @Query private var everything: [Subscription]
    private var trashed: [Subscription] { everything.filter(\\.isTrashed) }
'''),
    "TrashNoQuery": original.replace(query, """    let trashed: [Subscription]
    init(trashed: [Subscription]) { self.trashed = trashed }
"""),
}
copies = "\n".join(traced(text, name) for name, text in variants.items())
trash.write_text(source.replace(original, traced(original, "TrashView")) + "\n" + copies + '''
struct ScratchText: View {
    var body: some View {
        let _ = Scratch.trace(Self.self)
        Text("Plain")
    }
}

struct ScratchDismiss: View {
    @Environment(\\.dismiss) private var dismiss
    var body: some View {
        let _ = Scratch.trace(Self.self)
        Button("Plain") { dismiss() }
    }
}

struct ScratchQuery: View {
''' + query + '''    var body: some View {
        let _ = Scratch.trace(Self.self)
        Text("Plain \\(trashed.count)")
    }
}

enum Scratch {
    static let variant: String = {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--trash-variant") else { return "original" }
        let name = arguments[flag + 1]
        os.Logger(subsystem: "scratch", category: "variant").notice("VARIANT \\(name, privacy: .public)")
        return name
    }()

    @MainActor
    static func trace<V: View>(_ view: V.Type) {
        if #available(iOS 17.1, *) { V._logChanges() }
    }

    @MainActor @ViewBuilder
    static func destination(_ trashed: [Subscription]) -> some View {
        switch variant {
        case "noDismiss": TrashNoDismiss()
        case "noPredicate": TrashNoPredicate()
        case "noQuery": TrashNoQuery(trashed: trashed)
        case "text": ScratchText()
        case "textDismiss": ScratchDismiss()
        case "textQuery": ScratchQuery()
        default: TrashView()
        }
    }
}
''')
text = trash.read_text().replace("import SwiftUI\n", "import SwiftUI\nimport os\n", 1)
trash.write_text(text)

content = pathlib.Path("Tabs/Views/ContentView.swift")
source = content.read_text()
link = '''                        NavigationLink {
                            TrashView()
                        } label: {
                            Image(systemName: "trash")
                        }
                        .accessibilityLabel('''
assert source.count(link) == 1
source = source.replace(link, '''                        Group {
                            if Scratch.variant == "direct" {
                                NavigationLink { TrashView() } label: { Image(systemName: "trash") }
                            } else if Scratch.variant == "presented" {
                                Button { isShowingTrash = true } label: { Image(systemName: "trash") }
                            } else {
                                NavigationLink { Scratch.destination(trashedSubscriptions) } label: { Image(systemName: "trash") }
                            }
                        }
                        .accessibilityLabel(''')
state = "    @State private var isShowingImportSheet = false\n"
assert source.count(state) == 1
source = source.replace(state, state + "    @State private var isShowingTrash = false\n")
title = '''            .navigationTitle("Tabs")
'''
assert source.count(title) == 1
source = source.replace(title, "            .navigationDestination(isPresented: $isShowingTrash) { TrashView() }\n" + title)
start = "    var body: some View {\n        NavigationStack {\n"
assert source.count(start) == 1
source = source.replace(start, "    var body: some View {\n        let _ = Scratch.trace(Self.self)\n        NavigationStack {\n")
content.write_text(source)
