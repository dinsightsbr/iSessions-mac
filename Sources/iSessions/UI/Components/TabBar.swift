import SwiftUI

/// Sections of the panel as a native segmented control.
struct TabBar: View {
    @Binding var selection: AppStore.Tab

    var body: some View {
        Picker("Seção", selection: $selection) {
            ForEach(AppStore.Tab.allCases) { tab in
                Text(tab.title).tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}
