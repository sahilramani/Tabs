//
//  ScanReviewView.swift
//  Tabs
//
//  The human-in-the-loop step. Heuristic detection is fuzzy by nature, so the
//  user reviews, toggles, and edits drafts before anything is committed to the
//  local store. Nothing is persisted until "Save" is tapped.
//
//  Layout per the design handoff: one inset card per candidate — selection
//  circle, editable name and price, a chip row (cycle · next renewal · charge
//  count · state badges), and an expandable statement-evidence box.
//

import SwiftUI
import SwiftData

struct ScanReviewView: View {
    /// The detected drafts, editable in place.
    @State var drafts: [ScannedSubscriptionDraft]

    /// Where the drafts came from, recorded on saved records for transparency.
    let sourceLabel: String

    /// How many source documents fed the scan, and what to call one — both
    /// only feed the caption under the title.
    var statementCount: Int = 1
    var sourceNoun: String = "statement"

    /// Called just before the sheet dismisses itself, if it had nothing to show
    /// and the user wants to add a subscription by hand.
    var onAddManually: () -> Void = {}

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    /// Cards whose statement-evidence box is expanded.
    @State private var expandedDraftIDs: Set<UUID> = []

    /// Live (non-trashed) subscriptions, to find the ones that drafts continue.
    @Query(filter: #Predicate<Subscription> { $0.deletedAt == nil })
    private var existingSubscriptions: [Subscription]

    /// The saved subscription that a draft continues, by the draft's id. Found
    /// once, so that renaming a draft doesn't turn it into a new subscription.
    @State private var matches: [ScannedSubscriptionDraft.ID: Subscription] = [:]

    private var selectedCount: Int { drafts.filter(\.isSelected).count }

    private var caption: String {
        ReviewCaption.text(
            candidateCount: drafts.count,
            statementCount: statementCount,
            sourceNoun: sourceNoun,
            chargeDates: drafts.flatMap { $0.transactions.compactMap(\.date) }
        )
    }

    var body: some View {
        NavigationStack {
            Group {
                if drafts.isEmpty {
                    nothingFound
                } else {
                    reviewList
                }
            }
            .navigationTitle("Review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetButton.cancel { dismiss() }
                }
                if !drafts.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(selectedCount > 0 ? "Save \(selectedCount)" : "Save") {
                            saveSelected()
                        }
                        .fontWeight(.bold)
                        .disabled(selectedCount == 0)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !drafts.isEmpty { saveBar }
            }
            .onAppear(perform: matchSavedSubscriptions)
        }
    }

    /// Marks the drafts that continue a saved subscription, so saving updates
    /// it in place instead of duplicating it.
    private func matchSavedSubscriptions() {
        guard matches.isEmpty else { return }
        matches = SubscriptionMatcher().matches(for: drafts, among: existingSubscriptions)
        for index in drafts.indices {
            if let saved = matches[drafts[index].id] { drafts[index].adopt(saved) }
        }
    }

    // MARK: - Nothing found

    private var nothingFound: some View {
        ScrollsWhenTall {
            ContentUnavailableView {
                Label("No subscriptions detected", systemImage: "magnifyingglass")
            } description: {
                Text("Tabs finds merchants it knows, and any charge that repeats at least three times. Several months at once work best.")
            } actions: {
                Button("Add Manually") {
                    onAddManually()
                    dismiss()
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: - List

    private var reviewList: some View {
        List {
            // One section per draft so each candidate reads as its own card.
            ForEach($drafts) { $draft in
                Section {
                    CandidateCard(
                        draft: $draft,
                        isExpanded: expandedDraftIDs.contains(draft.id),
                        onToggleEvidence: { toggleEvidence(for: draft.id) }
                    )
                } header: {
                    // The caption rides above the first card, centered.
                    if draft.id == drafts.first?.id {
                        Text(caption)
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .textCase(nil)
                            .padding(.bottom, 4)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(14)
        .scrollDismissesKeyboard(.interactively)
    }

    private func toggleEvidence(for id: UUID) {
        withAnimation(.easeInOut(duration: 0.2)) {
            if expandedDraftIDs.contains(id) {
                expandedDraftIDs.remove(id)
            } else {
                expandedDraftIDs.insert(id)
            }
        }
    }

    private var saveTitle: String {
        selectedCount > 0
            ? "Save \(selectedCount) subscription\(selectedCount == 1 ? "" : "s")"
            : "Save subscriptions"
    }

    /// Pinned primary action: full-width capsule with the live count, in the
    /// longest wording that fits on one line. The cards fade out on their way
    /// under it.
    private var saveBar: some View {
        Button {
            saveSelected()
        } label: {
            ViewThatFits(in: .horizontal) {
                Text(saveTitle)
                Text(selectedCount > 0 ? "Save \(selectedCount)" : "Save")
            }
            .font(.body.weight(.bold))
            .foregroundStyle(.black)
            .contentTransition(.numericText())
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 54)
        }
        .background(Theme.accent.opacity(selectedCount == 0 ? 0.35 : 1), in: Capsule())
        .disabled(selectedCount == 0)
        .accessibilityLabel(saveTitle)
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 4)
        .background {
            let background = Color(uiColor: .systemGroupedBackground)
            LinearGradient(colors: [background.opacity(0), background], startPoint: .top, endPoint: .center)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
    }

    // MARK: - Persistence

    private func saveSelected() {
        let chosen = drafts.filter(\.isSelected)
        guard !chosen.isEmpty else { return }

        for draft in chosen {
            if let saved = matches[draft.id] {
                saved.update(from: draft)
            } else {
                modelContext.insert(Subscription(draft: draft, source: sourceLabel))
            }
        }

        // Schedule/refresh local reminders off the main actor; persistence is done.
        Task {
            await NotificationManager.shared.requestAuthorization()
            await NotificationManager.shared.refreshReminders(in: modelContext)
        }

        dismiss()
    }
}

// MARK: - Candidate card

/// One detected candidate: selection circle, editable name/price, chip row,
/// and (when expanded) the statement lines it was detected from.
private struct CandidateCard: View {

    /// Raw statement lines, already small at 11pt, so they especially need
    /// to grow with the user's text size.
    @ScaledMetric(relativeTo: .caption2) private var evidenceSize: CGFloat = 11
    @Binding var draft: ScannedSubscriptionDraft
    let isExpanded: Bool
    let onToggleEvidence: () -> Void

    /// Beside each other, a name and its price stop fitting at accessibility
    /// text sizes, and the name loses. The price moves below it there.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var isStacked: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow
            chipRow
                .padding(.leading, 38)   // aligns under the name, past the circle
            if isExpanded, !draft.transactions.isEmpty {
                evidenceBox
                    .padding(.leading, 38)
            }
        }
        .keepsAllLines()
        .padding(.vertical, 6)
        .opacity(draft.isSelected ? 1 : 0.55)
    }

    private var headerRow: some View {
        // One layout either way, so the keyboard stays up if the text size
        // changes while a field is being edited.
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            HStack(spacing: 12) {
                // The ONLY selection control, so tapping the rest of the row
                // never unexpectedly selects/deselects.
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { draft.isSelected.toggle() }
                } label: {
                    selectionCircle
                }
                .buttonStyle(.plain)
                .ignoresDrags()
                .accessibilityLabel("Include \(draft.name)")
                .accessibilityValue(draft.isSelected ? "selected" : "not selected")

                NameField(placeholder: "Name", name: $draft.name, editingColor: Theme.accent)
            }

            PriceField(
                placeholder: "Price",
                // Without a number in the field, the price stays what it was.
                price: Binding { draft.price } set: { draft.price = $0 ?? draft.price },
                currencyCode: draft.currencyCode ?? CurrencyFormat.code
            )
            .font(.body.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(Theme.label)
            .multilineTextAlignment(isStacked ? .leading : .trailing)
            .fixedSize(horizontal: !isStacked, vertical: true)
            .padding(.leading, isStacked ? 38 : 0)   // aligns under the name
            .accessibilityLabel("Price for \(draft.name)")
        }
    }

    private var selectionCircle: some View {
        ZStack {
            if draft.isSelected {
                Circle().fill(Theme.accent)
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.black)
            } else {
                Circle().strokeBorder(Theme.tertiary, lineWidth: 2)
            }
        }
        .frame(width: 26, height: 26)
    }

    private var chipRow: some View {
        // Wraps rather than scrolls: on a narrow screen a scrolling row hid
        // the charges chip past the card edge with nothing to say it was there.
        ChipFlow(spacing: 8) {
            switch draft.savedState {
            case .active:
                ReviewChip(text: "Already tracked — will update", style: .warning)
            case .chargedAfterCancelling:
                ReviewChip(text: "Charged after you cancelled", style: .warning)
            case .cancelled(let date):
                ReviewChip(text: "Cancelled \(date.formatted(.dateTime.month(.abbreviated).day()))", style: .gray)
            case nil:
                EmptyView()
            }
            if draft.amountsVary {
                ReviewChip(text: "Amounts vary — looks one-off", style: .gray)
            }
            if draft.cycleUnknown {
                ReviewChip(text: "Seen once — check the cycle", style: .gray)
            }

            // Cycle chip doubles as the editor. Changing it realigns the
            // renewal date in the setter, so a draft saved as Yearly
            // doesn't keep a monthly renewal.
            Menu {
                Picker("Cycle", selection: Binding(
                    get: { draft.billingCycle },
                    set: { draft.realignRenewal(to: $0) }
                )) {
                    ForEach(BillingCycle.allCases) { cycle in
                        Text(cycle.displayName).tag(cycle)
                    }
                }
            } label: {
                ReviewChip(text: draft.billingCycle.displayName, style: .gray)
            }
            .buttonStyle(.plain)

            if !draft.transactions.isEmpty {
                Button(action: onToggleEvidence) {
                    ReviewChip(
                        text: "\(draft.transactionCount) charge\(draft.transactionCount == 1 ? "" : "s")",
                        style: .accent
                    )
                }
                .buttonStyle(.plain)
                .ignoresDrags()
                .accessibilityLabel("View detected charges")
            }

            // The renewal date is the least load-bearing chip; when a
            // state badge is taking up the row, drop it rather than
            // pushing the informative chips off the card edge.
            if draft.savedState == nil && !draft.amountsVary {
                ReviewChip(
                    text: "Next \(draft.renewalDate.formatted(.dateTime.month(.abbreviated).day()))",
                    style: .gray
                )
            }
        }
    }

    /// The statement lines this candidate was detected from — date, cleaned
    /// merchant text, and the amount. One monospaced row per charge if every
    /// merchant fits in full, otherwise two, so the evidence is never cut off.
    private var evidenceBox: some View {
        ViewThatFits(in: .horizontal) {
            evidenceRows(isStacked: false)
            evidenceRows(isStacked: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                // What is behind the cards, so it contrasts with the text in
                // light mode too.
                .fill(Theme.bgBase)
        )
        .transition(.opacity)
    }

    private func evidenceRows(isStacked: Bool) -> some View {
        VStack(alignment: .leading, spacing: isStacked ? 12 : 5) {
            ForEach(draft.transactions) { transaction in
                let date = Text(Self.shortDate(transaction.date))
                    .foregroundStyle(Theme.secondary)
                let merchant = Text(RecurringChargeDetector.merchantDescription(from: transaction.rawLine))
                    .foregroundStyle(Theme.secondary)
                let amount = Text(transaction.formattedAmount)
                    .foregroundStyle(Theme.accent)
                Group {
                    if isStacked {
                        VStack(alignment: .leading, spacing: 2) {
                            merchant
                            FittingRow { date } value: { amount }
                        }
                    } else {
                        HStack(spacing: 8) {
                            date
                            merchant.lineLimit(1)
                            Spacer(minLength: 8)
                            amount
                        }
                    }
                }
                .font(.system(size: evidenceSize, design: .monospaced))
            }
        }
    }

    private static func shortDate(_ date: Date?) -> String {
        guard let date else { return "—    " }
        return date.formatted(.dateTime.month(.twoDigits).day(.twoDigits))
    }
}

// MARK: - Chip

/// Lays chips out left to right, wrapping to a new line when one won't fit.
private struct ChipFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        for (subview, frame) in zip(subviews, arrange(subviews, width: bounds.width).frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            widest = max(widest, x - spacing)
        }
        // Claim the whole offered width. Shrinking to the widest line gets that
        // width back rounded, which can wrap the line again at placement and
        // overflow the height reported here.
        return (CGSize(width: width.isFinite ? width : widest, height: y + lineHeight), frames)
    }
}

/// A small rounded badge used across the review cards. 12/600, radius 7.
private struct ReviewChip: View {
    enum Style { case gray, accent, warning }

    let text: String
    var style: Style = .gray

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(background, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var foreground: Color {
        switch style {
        case .gray:    return Theme.secondary
        case .accent:  return Theme.accent
        case .warning: return Theme.warning
        }
    }

    private var background: Color {
        switch style {
        case .gray:    return Color(uiColor: .tertiarySystemFill)
        case .accent:  return Theme.accent.opacity(0.14)
        case .warning: return Theme.warning.opacity(0.16)
        }
    }
}

#Preview {
    ScanReviewView(
        drafts: [
            ScannedSubscriptionDraft(
                name: "Netflix", price: 15.49,
                transactions: [
                    ScannedTransaction(amount: 15.49, date: .now.addingTimeInterval(-86_400 * 5), rawLine: "05/15 NETFLIX.COM CA  -15.49", currencyCode: "USD"),
                    ScannedTransaction(amount: 15.49, date: .now.addingTimeInterval(-86_400 * 35), rawLine: "06/15 NETFLIX.COM CA  -15.49", currencyCode: "USD"),
                ]
            ),
            ScannedSubscriptionDraft(
                name: "Spotify", price: 11.99,
                transactions: [ScannedTransaction(amount: 11.99, date: .now, rawLine: "Spotify USA  11.99")]
            ),
            ScannedSubscriptionDraft(
                name: "Shell Oil", price: 42.13, isSelected: false,
                transactions: [ScannedTransaction(amount: 42.13, date: .now, rawLine: "05/02 SHELL OIL 5744  42.13")],
                amountsVary: true
            ),
        ],
        sourceLabel: "PDF statement",
        statementCount: 3
    )
    .modelContainer(for: Subscription.self, inMemory: true)
}
