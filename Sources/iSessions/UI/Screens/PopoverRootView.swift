import SwiftUI

/// Content of the glass panel. It reports its own height so the panel can hug it, like the
/// Control Center modules: five accounts fit without scrolling, longer content scrolls.
struct PopoverRootView: View {
    @EnvironmentObject var store: AppStore
    var maxContentHeight: CGFloat = 560
    var onHeightChange: (CGFloat) -> Void = { _ in }

    @State private var contentHeight: CGFloat = 0

    static let width: CGFloat = 380

    var body: some View {
        VStack(spacing: 0) {
            HeaderView()
                .padding(.horizontal, Theme.contentInset)
                .padding(.top, 14)
                .padding(.bottom, 10)

            TabBar(selection: $store.tab)
                .padding(.horizontal, Theme.contentInset - 2)
                .padding(.bottom, 10)

            separator

            ScrollView(.vertical, showsIndicators: false) {
                content
                    .padding(.horizontal, Theme.rowOutset)
                    .padding(.vertical, 8)
                    .background(HeightReader<ContentHeightKey>())
            }
            .frame(height: min(max(contentHeight, 44), maxContentHeight))
            .onPreferenceChange(ContentHeightKey.self) { height in
                MainActor.assumeIsolated { contentHeight = height }
            }

            separator

            FooterView()
                .padding(.horizontal, Theme.contentInset)
                .padding(.vertical, 9)
        }
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(HeightReader<RootHeightKey>())
        .onPreferenceChange(RootHeightKey.self) { height in
            MainActor.assumeIsolated { onHeightChange(height) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.locale, LocalTime.locale)
    }

    private var separator: some View {
        Divider()
            .padding(.horizontal, Theme.contentInset)
    }

    @ViewBuilder
    private var content: some View {
        switch store.tab {
        case .all: AllAccountsView()
        case .summary: SummaryView()
        case .history: HistoryView()
        case .accounts: AccountsView()
        }
    }
}

private struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct RootHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct HeightReader<Key: PreferenceKey>: View where Key.Value == CGFloat {
    var body: some View {
        GeometryReader { proxy in
            Color.clear.preference(key: Key.self, value: proxy.size.height)
        }
    }
}
