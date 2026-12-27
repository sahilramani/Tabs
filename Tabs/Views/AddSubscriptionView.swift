//
//  AddSubscriptionView.swift
//  Tabs
//
//  Manual entry — the companion to statement scanning. Some subscriptions
//  never show up on the statements you import (family plans, gift cards,
//  annual charges outside the imported window), so the user can always add
//  one by hand.
//
//  PRIVACY: writes a record to the local SwiftData store and schedules a
//  local reminder. Nothing else.
//

import SwiftUI
import SwiftData

struct AddSubscriptionView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var name = ""
    @State private var price: Decimal?
    @State private var billingCycle: BillingCycle = .monthly
    @State private var renewalDate = BillingCycle.monthly.nextRenewalDate()

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && (price ?? 0) > 0
    }

    /// The price field gets its own line at accessibility text sizes. One
    /// layout either way, so changing the size mid-edit keeps the keyboard up.
    private var priceLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout())
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { list in
                Form {
                    Section("Subscription") {
                        HStack(spacing: Theme.Space.m) {
                            BrandAvatar(name: trimmedName.isEmpty ? "?" : trimmedName, size: 44)
                            // A placeholder doesn't wrap.
                            NameField(
                                placeholder: dynamicTypeSize.isAccessibilitySize ? "Name" : "Name (e.g. Netflix)",
                                name: $name
                            )
                            .textInputAutocapitalization(.words)
                        }
                    }

                    Section {
                        priceLayout {
                            Text("Price")
                            TextField(
                                CurrencyFormat.string(from: 9.99),
                                value: $price,
                                format: .currency(code: CurrencyFormat.code)
                            )
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
                        }

                        cycleRow
                        RenewalDatePicker(date: $renewalDate, list: list)
                    } header: {
                        Text("Billing")
                    } footer: {
                        if billingCycle != .monthly, let price, price > 0 {
                            Text("≈ \(CurrencyFormat.string(from: price * billingCycle.monthlyCostFactor)) / mo")
                        }
                    }
                }
                // Picking a cycle implies a different horizon; reset the
                // default date suggestion. (Runs before any manual tweak
                // matters much — the date field is right below.)
                .onChange(of: billingCycle) { _, newCycle in
                    renewalDate = newCycle.nextRenewalDate()
                }
            }
            .navigationTitle("Add Subscription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetButton.cancel { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    SheetButton.confirm("Add") { save() }
                        .disabled(!canSave)
                }
            }
        }
    }

    /// iOS 17 and 18 cut the chosen cycle off at accessibility text sizes. The
    /// row from the detail screen puts it below the label instead.
    @ViewBuilder
    private var cycleRow: some View {
        let picker = Picker("Billing cycle", selection: $billingCycle) {
            ForEach(BillingCycle.allCases) { cycle in
                Text(cycle.displayName).tag(cycle)
            }
        }
        if dynamicTypeSize.isAccessibilitySize {
            Menu { picker } label: {
                ValueRow(label: "Billing cycle", value: billingCycle.displayName, hasChevron: true)
            }
        } else {
            picker
        }
    }

    private func save() {
        guard let price, canSave else { return }
        let subscription = Subscription(
            name: trimmedName,
            price: price,
            billingCycle: billingCycle,
            renewalDate: renewalDate,
            source: nil,  // manual entry — no statement provenance
            currencyCode: CurrencyFormat.deviceCode
        )
        modelContext.insert(subscription)

        Task {
            await NotificationManager.shared.requestAuthorization()
            await NotificationManager.shared.scheduleRenewalReminder(for: subscription)
        }

        dismiss()
    }
}

#Preview {
    AddSubscriptionView()
        .modelContainer(for: Subscription.self, inMemory: true)
}
