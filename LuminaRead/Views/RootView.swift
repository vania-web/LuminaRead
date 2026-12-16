import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var app = self.app

        TabView(selection: $app.selectedTab) {
            LibraryView()
                .tabItem { Label("Бібліотека", systemImage: "books.vertical.fill") }
                .tag(AppTab.library)
            ReaderTabView()
                .tabItem { Label("Читалка", systemImage: "book.fill") }
                .tag(AppTab.reader)
            VocabularyView()
                .tabItem { Label("Словник", systemImage: "character.book.closed.fill") }
                .tag(AppTab.vocabulary)
            ProgressDashboardView()
                .tabItem { Label("Прогрес", systemImage: "chart.bar.fill") }
                .tag(AppTab.progress)
        }
        .modifier(AppleTranslationHost(broker: app.broker))
        .overlay(alignment: .top) { achievementBanner }
        .task { await app.bootstrap() }
        .onOpenURL { url in
            guard url.isFileURL else { return }
            Task { await app.importFiles([url], openFirst: true) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { app.tracker.flush() }
        }
        .alert("Не вдалося додати книгу", isPresented: errorShown) {
            Button("Гаразд", role: .cancel) {}
        } message: {
            Text(app.errorMessage ?? "")
        }
    }

    private var errorShown: Binding<Bool> {
        Binding(get: { app.errorMessage != nil }, set: { if !$0 { app.errorMessage = nil } })
    }

    @ViewBuilder
    private var achievementBanner: some View {
        if let achievement = app.achievements.unlockQueue.first {
            AchievementBanner(achievement: achievement)
                .id(achievement.id)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: achievement.id) {
                    try? await Task.sleep(for: .seconds(3.5))
                    withAnimation { app.achievements.dismissCurrent() }
                }
                .onTapGesture { withAnimation { app.achievements.dismissCurrent() } }
        }
    }
}

struct AchievementBanner: View {
    let achievement: Achievement
    @State private var appeared = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: achievement.symbol)
                .font(.title)
                .foregroundStyle(.yellow)
                .scaleEffect(appeared ? 1 : 0.2)
                .rotationEffect(.degrees(appeared ? 0 : -90))
                .symbolEffect(.bounce, value: appeared)
            VStack(alignment: .leading, spacing: 2) {
                Text(achievement.level > 1 ? "Новий рівень!" : "Нове досягнення!")
                    .font(.caption).foregroundStyle(.secondary)
                Text(achievement.title).font(.headline)
                Text(achievement.detail).font(.caption)
            }
            Spacer(minLength: 0)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .shadow(radius: 12)
        .padding(.horizontal)
        .sensoryFeedback(.success, trigger: appeared)
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.55).delay(0.15)) { appeared = true }
        }
    }
}
