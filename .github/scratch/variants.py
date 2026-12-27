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
        if has("old") { DetailOld(subscription: subscription) } else { SubscriptionDetailView(subscription: subscription) }
    }

    @MainActor @ViewBuilder
    static func trash(_ trashed: [Subscription]) -> some View {
        if has("old"), has("noPredicate") { TrashNoPredicate() }
        else if has("old"), has("noToolbar") { TrashNoToolbar() }
        else if has("old") { TrashOld() }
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
context = "    @Environment(\\.modelContext) private var modelContext\n"
query = """    @Query(filter: #Predicate<Subscription> { $0.deletedAt != nil })
    private var trashed: [Subscription]
"""
leave = "        .dismiss(when: sortedTrashed.isEmpty)\n"
for part in (context, query, leave):
    assert original.count(part) == 1, part
old = original.replace(context, context + dismiss).replace(leave, """        .onChange(of: sortedTrashed.isEmpty) { _, isEmpty in
            if isEmpty { dismiss() }
        }
""")
toolbar = old[old.index("        .toolbar {\n"):old.index("        // Emptying the trash is the one irreversible")]
copies = {
    "TrashOld": old,
    "TrashNoToolbar": old.replace(toolbar, ""),
    "TrashNoPredicate": old.replace(query, """    @Query private var everything: [Subscription]
    private var trashed: [Subscription] { everything.filter(\\.isTrashed) }
"""),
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
leave = "        .dismiss(when: isLeaving)\n"
bindable = "    @Bindable var subscription: Subscription\n"
assert original.count(leave) == 1 and original.count(bindable) == 1 and original.count("        isLeaving = true\n") == 2
copies = {
    "DetailOld": original.replace(leave, "").replace(bindable, bindable + dismiss)
                         .replace("        isLeaving = true\n", "        dismiss()\n"),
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
