#!/usr/bin/env python3
"""Temporary: adds launch-time switches for whatever could hang iOS 17.5."""
import pathlib

views = pathlib.Path("Tabs/Views")


def edit(path, *changes):
    text = path.read_text()
    for old, new, count in changes:
        assert text.count(old) == count, (path.name, old, text.count(old))
        text = text.replace(old, new)
    path.write_text(text)


def copy_of(text, start, end):
    return text[text.index(start):text.index(end)]


body = "    var body: some View {\n"
traced = body + "        let _ = Scratch.trace(Self.self)\n"

# The shared column, and the switches themselves.
edit(pathlib.Path("Tabs/DesignSystem/FittingLayouts.swift"),
     ("import SwiftUI\n", "import SwiftUI\nimport SwiftData\nimport os\n", 1),
     ("""    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, margin, for: .scrollContent)
""", """    @ViewBuilder
    func body(content: Content) -> some View {
        if Scratch.has("marginsOnly") {
            content.contentMargins(.horizontal, margin, for: .scrollContent)
        } else if Scratch.has("geometryOnly") {
            measured(content)
        } else {
            measured(content.contentMargins(.horizontal, margin, for: .scrollContent))
        }
    }

    private func measured(_ content: some View) -> some View {
        content
""", 1))
fitting = pathlib.Path("Tabs/DesignSystem/FittingLayouts.swift")
fitting.write_text(fitting.read_text() + '''
extension View {
    @ViewBuilder
    func scratchColumn(_ screen: String, isActive: Binding<Bool> = .constant(false)) -> some View {
        if Scratch.has("noColumn") || Scratch.has("noColumn-" + screen) { self } else { readableColumn(isActive: isActive) }
    }
}

enum Scratch {
    static let flags: Set<String> = {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--scratch"), flag + 1 < arguments.count else { return [] }
        os.Logger(subsystem: "scratch", category: "flags").notice("FLAGS \\(arguments[flag + 1], privacy: .public)")
        return Set(arguments[flag + 1].split(separator: ",").map(String.init))
    }()

    static func has(_ flag: String) -> Bool { flags.contains(flag) }

    @MainActor
    static func trace<V: View>(_ view: V.Type) {
        if #available(iOS 17.1, *) { V._logChanges() }
    }

    @MainActor @ViewBuilder
    static func detail(_ subscription: Subscription) -> some View {
        if has("noDismiss-detail") { DetailNoDismiss(subscription: subscription) }
        else if has("noScaled-detail") { DetailNoScaled(subscription: subscription) }
        else if has("text-detail") { Text("Plain") }
        else { SubscriptionDetailView(subscription: subscription) }
    }

    @MainActor @ViewBuilder
    static func trash(_ trashed: [Subscription]) -> some View {
        if has("noDismiss-trash") { TrashNoDismiss() }
        else if has("noPredicate-trash") { TrashNoPredicate() }
        else if has("noQuery-trash") { TrashNoQuery(trashed: trashed) }
        else if has("text-trash") { Text("Plain") }
        else { TrashView() }
    }
}
''')

# The trash, with copies that leave one part out.
trash = views / "TrashView.swift"
edit(trash, (".readableColumn()", '.scratchColumn("trash")', 1),
     (body + "        Group {\n            if sortedTrashed", traced + "        Group {\n            if sortedTrashed", 1))
text = trash.read_text()
original = copy_of(text, "struct TrashView: View {", "/// A trashed subscription:")
dismiss = "    @Environment(\\.dismiss) private var dismiss\n"
query = """    @Query(filter: #Predicate<Subscription> { $0.deletedAt != nil })
    private var trashed: [Subscription]
"""
assert original.count(dismiss) == 1 and original.count(query) == 1
copies = {
    "TrashNoDismiss": original.replace(dismiss, "    private func dismiss() {}\n"),
    "TrashNoPredicate": original.replace(query, """    @Query private var everything: [Subscription]
    private var trashed: [Subscription] { everything.filter(\\.isTrashed) }
"""),
    "TrashNoQuery": original.replace(query, "    let trashed: [Subscription]\n    init(trashed: [Subscription]) { self.trashed = trashed }\n"),
}
trash.write_text(text + "\n" + "\n".join(
    copy.replace("struct TrashView: View {", f"struct {name}: View {{") for name, copy in copies.items()))

# The detail screen, likewise.
detail = views / "SubscriptionDetailView.swift"
text = detail.read_text()
assert text.count(".readableColumn()") == 2
text = text.replace(".readableColumn()", '.scratchColumn("detail")', 1).replace(".readableColumn()", '.scratchColumn("charges")', 1)
start = body + "        List {\n            Section {\n                header\n"
assert text.count(start) == 1
text = text.replace(start, traced + "        List {\n            Section {\n                header\n")
original = copy_of(text, "struct SubscriptionDetailView: View {", "// MARK: - Matched charges")
scaled = """    @ScaledMetric(relativeTo: .title) private var nameSize: CGFloat = 28
    @ScaledMetric(relativeTo: .footnote) private var dotSize: CGFloat = 6
"""
assert original.count(dismiss) == 1 and original.count(scaled) == 1
copies = {
    "DetailNoDismiss": original.replace(dismiss, "    private func dismiss() {}\n"),
    "DetailNoScaled": original.replace(scaled, "    private var nameSize: CGFloat { 28 }\n    private var dotSize: CGFloat { 6 }\n"),
}
detail.write_text(text + "\n" + "\n".join(
    copy.replace("struct SubscriptionDetailView: View {", f"struct {name}: View {{") for name, copy in copies.items()))

# The home screen.
edit(views / "ContentView.swift",
     (".readableColumn(isActive: $isColumn)", '.scratchColumn("home", isActive: $isColumn)', 1),
     ("""                            SubscriptionDetailView(subscription: subscription)
                        } label: {""", """                            Scratch.detail(subscription)
                        } label: {""", 1),
     ("                            TrashView()\n", "                            Scratch.trash(trashedSubscriptions)\n", 1),
     (body + "        NavigationStack {\n", traced + "        NavigationStack {\n", 1),
     ("""    @ViewBuilder let button: AddButton

    func body(content: Content) -> some View {
""", """    @ViewBuilder let button: AddButton

    @ViewBuilder
    func body(content: Content) -> some View {
        if Scratch.has("noBar") { content } else { original(content: content) }
    }

    @ViewBuilder
    private func original(content: Content) -> some View {
""", 1))
