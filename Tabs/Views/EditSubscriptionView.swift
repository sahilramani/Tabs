//
//  EditSubscriptionView.swift
//  Tabs
//
//  Changes the name and the price of a saved subscription, the two things on
//  its screen that take typing.
//
//  In a sheet, not in an alert. iOS 27.1 and 27.2 draw the text field of an
//  alert in the wrong size and place, and no version wraps a long name there.
//
//  PRIVACY: edits a record in the local SwiftData store. Nothing else.
//

import SwiftUI
import SwiftData

struct EditSubscriptionView: View {

    /// What the cursor is in when the sheet opens.
    enum Field: Identifiable {
        case name, price
        var id: Self { self }
    }

    private let subscription: Subscription
    private let firstField: Field

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var price: Decimal?

    init(subscription: Subscription, startingWith firstField: Field) {
        self.subscription = subscription
        self.firstField = firstField
        _name = State(initialValue: subscription.name)
        _price = State(initialValue: subscription.price)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && (price ?? 0) > 0
    }

    var body: some View {
        NavigationStack {
            Form {
                NameRow(name: $name, startsEditing: firstField == .name)
                PriceRow(
                    price: $price,
                    currencyCode: subscription.currencyCode ?? CurrencyFormat.code,
                    startsEditing: firstField == .price
                )
            }
            .navigationTitle("Edit Subscription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetButton.cancel { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    SheetButton.confirm("Save") { save() }
                        .disabled(!canSave)
                }
            }
        }
    }

    private func save() {
        guard let price, canSave else { return }
        subscription.name = trimmedName
        subscription.price = price
        dismiss()
    }
}

#Preview {
    EditSubscriptionView(
        subscription: Subscription(
            name: "Netflix", price: 15.49, billingCycle: .monthly,
            renewalDate: .now.addingTimeInterval(86_400 * 12), source: nil
        ),
        startingWith: .name
    )
    .modelContainer(for: Subscription.self, inMemory: true)
}
