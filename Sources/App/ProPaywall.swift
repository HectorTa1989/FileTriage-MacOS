import StoreKit
import SwiftUI

@MainActor
struct ProPaywall: View {
    @ObservedObject var store: ProStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchase

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 9) {
                Image(systemName: store.isUnlocked ? "checkmark.seal.fill" : "tablecells.badge.ellipsis")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Color.triageAccent)
                    .frame(width: 56, height: 56)
                    .background(Color.triageAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 15))
                    .accessibilityHidden(true)
                Text(store.isUnlocked ? "FileTriage Pro is unlocked" : "FileTriage Pro")
                    .font(.system(size: 27, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Take your file plans and move history into a spreadsheet.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 16) {
                feature("Export the plan", detail: "Save proposed moves as CSV before you approve them.", icon: "list.bullet.rectangle")
                feature("Export filtered history", detail: "Save a CSV record of the moves shown in History.", icon: "clock.arrow.circlepath")
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.triageSurface, in: RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 10) {
                if let operation = store.operation {
                    progress(operation.title)
                } else if store.entitlement == .checking {
                    progress("Checking for a previous purchase…")
                } else if !store.isUnlocked {
                    offer
                }
                if let feedback = store.feedback {
                    Label(feedback.message, systemImage: feedback.isError ? "exclamationmark.circle" : "info.circle")
                        .font(.callout)
                        .foregroundStyle(feedback.isError ? Color.red : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider()
            HStack {
                Button("Restore Purchases") { Task { await store.restore() } }
                    .disabled(store.operation != nil || store.entitlement == .checking)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(28)
        .frame(width: 480)
        .tint(.triageAccent)
        .onAppear {
            if !store.isUnlocked { Task { await store.loadProduct() } }
        }
        .onChange(of: store.isUnlocked) { _, unlocked in
            if !unlocked { Task { await store.loadProduct() } }
        }
    }

    @ViewBuilder
    private var offer: some View {
        switch store.catalog {
        case .idle, .loading:
            progress("Loading App Store price…")
        case .available(let product):
            Text("One-time App Store purchase")
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Unlock Pro for \(product.displayPrice)") {
                Task { await store.buy(using: purchase) }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        case .unavailable:
            Text("Pro is currently unavailable from the App Store.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Try Again") { Task { await store.loadProduct() } }
        }
    }

    private func feature(_ title: LocalizedStringKey, detail: LocalizedStringKey, icon: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Color.triageAccent)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func progress(_ title: LocalizedStringKey) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small).accessibilityHidden(true)
            Text(title).font(.callout).foregroundStyle(.secondary)
        }
    }
}
