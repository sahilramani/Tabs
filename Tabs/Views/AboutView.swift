//
//  AboutView.swift
//  Tabs
//
//  About screen: what the app is, the version/build it's running, and its
//  privacy stance. Reachable from the home screen's info button.
//
//  PRIVACY: static content only. The outbound links open the developer's
//  website in the browser when the user taps them.
//

import SwiftUI

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    private let policyURL = URL(string: "https://www.sahilramani.com/Tabs/privacy.html")!
    private let developerURL = URL(string: "https://www.sahilramani.com")!

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Space.xl) {
                    header
                    privacyCard
                    detailList
                }
                .padding(Theme.Space.l)
            }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                CloseSheetItem { dismiss() }
            }
        }
    }

    private var header: some View {
        VStack(spacing: Theme.Space.s) {
            // The app icon itself can't be shown, so this is a copy.
            Image("AboutIcon")
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Theme.separator, lineWidth: 1)
                }
                .accessibilityHidden(true)

            HStack(spacing: Theme.Space.s) {
                Text("Tabs")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(Theme.label)
                StageBadge()
            }

            Text("Keeps tabs on your subscriptions.")
                .font(.tabsSubhead)
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Space.l)
    }

    private var privacyCard: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Label("Private by design", systemImage: "lock.shield.fill")
                .font(.tabsHeadline)
                .foregroundStyle(Theme.accent)

            privacyRow("Statements are scanned and stored entirely on this device.")
            privacyRow("No networking layer, no analytics, no tracking.")
            privacyRow("No iCloud sync. Only your own iPhone backups include your list.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Space.l)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.accent.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.28), lineWidth: 1)
        )
    }

    private func privacyRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.s) {
            // VoiceOver would read it as "Selected".
            Image(systemName: "checkmark.circle.fill")
                .font(.footnote)
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
            Text(text)
                .font(.tabsCaption)
                .foregroundStyle(Theme.secondary)
        }
    }

    private var detailList: some View {
        VStack(spacing: 0) {
            infoRow("Version", AppInfo.version)
            divider
            infoRow("License", "MIT")
            divider
            linkRow("Privacy policy", to: policyURL)
            divider
            linkRow("Developer", "sahilramani.com", to: developerURL)
        }
        .padding(.horizontal, Theme.Space.l)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.bgElevated)
        )
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        FittingRow {
            Text(label).foregroundStyle(Theme.label)
        } value: {
            Text(value).foregroundStyle(Theme.secondary).monospacedDigit()
        }
        .font(.tabsSubhead)
        .padding(.vertical, Theme.Space.m)
    }

    private func linkRow(_ label: String, _ value: String? = nil, to url: URL) -> some View {
        Link(destination: url) {
            FittingRow {
                Text(label).foregroundStyle(Theme.label)
            } value: {
                HStack {
                    if let value {
                        // A domain has nowhere to wrap, so it scales instead.
                        Text(value)
                            .foregroundStyle(Theme.accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                    Image(systemName: "arrow.up.right")
                        .font(.caption2)
                        .foregroundStyle(Theme.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .font(.tabsSubhead)
            .padding(.vertical, Theme.Space.m)
        }
        .ignoresDrags()
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.separator)
            .frame(height: 1)
    }
}

#Preview {
    AboutView()
}
