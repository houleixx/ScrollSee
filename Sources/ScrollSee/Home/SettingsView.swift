import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var language: AppLanguage
    @Binding var appearance: AppAppearance

    var body: some View {
        List {
            Section(tr("语言 Language")) {
                ForEach(AppLanguage.allCases, id: \.self) { option in
                    choice(option, selection: $language) {
                        Text(verbatim: option.title)
                    }
                    .accessibilityIdentifier("language-\(option.rawValue)")
                }
            }

            Section(tr("外观")) {
                ForEach(AppAppearance.allCases, id: \.self) { mode in
                    choice(mode, selection: $appearance) {
                        Label(mode.title, systemImage: mode.symbol)
                    }
                    .accessibilityIdentifier("appearance-\(mode.rawValue)")
                }
            }
        }
        .listStyle(.insetGrouped)
        .textCase(nil)
        .navigationTitle(tr("设置"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        // The home screen hides its navigation bar; SwiftUI's native pop
        // gesture can be unavailable when pushing this visible-bar page.
        .edgeSwipeClose { dismiss() }
    }

    private func choice<Value: Equatable>(
        _ value: Value, selection: Binding<Value>, @ViewBuilder label: () -> some View
    ) -> some View {
        let selected = selection.wrappedValue == value
        return Button {
            selection.wrappedValue = value
        } label: {
            HStack {
                label().foregroundStyle(.primary)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.lagoon)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .tint(.primary)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
