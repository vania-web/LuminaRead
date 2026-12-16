import SwiftUI

/// Керування аудіокнигою з інтернету під текстом читалки.
struct ExternalAudioBar: View {
    @Environment(AppModel.self) private var app

    @State private var dragValue: Double?

    private var player: ExternalAudioPlayer { app.external }

    var body: some View {
        VStack(spacing: 6) {
            VStack(spacing: 1) {
                Text(player.trackTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text("\(player.title) · частина \(player.index + 1) з \(player.tracks.count)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if player.failed {
                Text("Не вдалося відтворити. Перевірте інтернет і натисніть «Відтворити».")
                    .font(.caption).foregroundStyle(.red)
            }
            HStack(spacing: 8) {
                Text(Formatting.clock(dragValue ?? player.elapsed)).font(.caption.monospacedDigit())
                Slider(value: Binding(get: { dragValue ?? player.elapsed }, set: { dragValue = $0 }),
                       in: 0...max(player.duration, 1)) { editing in
                    if !editing, let value = dragValue {
                        player.seek(to: value)
                        dragValue = nil
                    }
                }
                .disabled(player.duration <= 0)
                .accessibilityLabel("Позиція в аудіокнизі")
                Text(Formatting.clock(player.duration)).font(.caption.monospacedDigit())
            }
            HStack {
                button("Попередня частина", "backward.end.fill") { player.previous() }
                button("Назад 15 секунд", "gobackward.15") { player.skip(seconds: -15) }
                Button { player.toggle() } label: {
                    if player.isLoading && player.isPlaying {
                        ProgressView().frame(width: 44, height: 44)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 44))
                    }
                }
                .accessibilityLabel(player.isPlaying ? "Пауза" : "Відтворити")
                .frame(maxWidth: .infinity)
                button("Вперед 15 секунд", "goforward.15") { player.skip(seconds: 15) }
                button("Наступна частина", "forward.end.fill") { player.next() }
            }
            HStack {
                speedMenu
                Spacer()
                partsMenu
                Spacer()
                button("Закрити аудіокнигу з інтернету", "xmark") { player.stop() }
                    .frame(width: 32)
            }
            .font(.subheadline)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.regularMaterial)
        .environment(\.colorScheme, app.settings.theme.colorScheme)
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3).frame(maxWidth: .infinity, minHeight: 32)
        }
        .accessibilityLabel(title)
    }

    private var speedMenu: some View {
        Menu(String(format: "%.1f×", player.speed)) {
            ForEach([0.8, 0.9, 1.0, 1.2, 1.4, 1.6, 1.8, 2.0], id: \.self) { speed in
                Button(String(format: "%.1f×", speed)) { player.setSpeed(speed) }
            }
        }
    }

    private var partsMenu: some View {
        Menu {
            ForEach(Array(player.tracks.enumerated()), id: \.offset) { offset, track in
                Button {
                    player.select(offset)
                } label: {
                    if offset == player.index {
                        Label(track.title, systemImage: "checkmark")
                    } else {
                        Text(track.title)
                    }
                }
            }
        } label: {
            Label("Частини", systemImage: "list.number")
        }
    }
}
