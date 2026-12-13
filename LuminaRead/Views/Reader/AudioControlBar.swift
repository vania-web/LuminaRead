import SwiftUI

struct AudioControlBar: View {
    @Environment(AppModel.self) private var app
    let language: String

    private var player: AudiobookPlayer { app.player }
    private var settings: AppSettings { app.settings }

    var body: some View {
        VStack(spacing: 8) {
            if let translation = player.spokenTranslation {
                Text(translation)
                    .font(.footnote)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                button("Попередній абзац", "backward.end.fill") { player.previousParagraph() }
                button("Назад 15 секунд", "gobackward.15") { player.skip(seconds: -15) }
                Button { player.toggle() } label: {
                    Image(systemName: player.state == .playing ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 44))
                }
                .accessibilityLabel(player.state == .playing ? "Пауза" : "Відтворити")
                .frame(maxWidth: .infinity)
                button("Вперед 15 секунд", "goforward.15") { player.skip(seconds: 15) }
                button("Наступний абзац", "forward.end.fill") { player.nextParagraph() }
            }
            HStack {
                speedMenu
                Spacer()
                voiceMenu
                Spacer()
                bilingualButton
                Spacer()
                sleepMenu
                Spacer()
                button("Закрити аудіокнигу", "xmark") { player.stop() }
                    .frame(width: 32)
            }
            .font(.subheadline)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.regularMaterial)
        // Панель має відповідати темі читалки, а не системній.
        .environment(\.colorScheme, settings.theme.colorScheme)
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3).frame(maxWidth: .infinity, minHeight: 32)
        }
        .accessibilityLabel(title)
    }

    private var speedMenu: some View {
        Menu(String(format: "%.1f×", settings.speed)) {
            ForEach([0.7, 0.8, 0.9, 1.0, 1.2, 1.4, 1.6, 1.8, 2.0], id: \.self) { speed in
                Button(String(format: "%.1f×", speed)) {
                    settings.speed = speed
                    player.settingsChanged()
                }
            }
        }
    }

    private var voiceMenu: some View {
        let key = String(language.prefix(2))
        return Menu {
            Button("Автоматично (найкращий)") {
                settings.voiceIDs[key] = nil
                player.settingsChanged()
            }
            ForEach(VoiceCatalog.voices(for: language), id: \.identifier) { voice in
                Button {
                    settings.voiceIDs[key] = voice.identifier
                    player.settingsChanged()
                } label: {
                    if settings.voiceIDs[key] == voice.identifier {
                        Label(VoiceCatalog.label(voice), systemImage: "checkmark")
                    } else {
                        Text(VoiceCatalog.label(voice))
                    }
                }
            }
        } label: {
            Label("Голос", systemImage: "waveform")
        }
    }

    private var bilingualButton: some View {
        Button {
            settings.bilingualAudio.toggle()
            player.settingsChanged()
        } label: {
            Label(settings.bilingualAudio ? "Двомовно" : "Оригінал",
                  systemImage: settings.bilingualAudio ? "person.2.wave.2.fill" : "person.wave.2")
        }
    }

    private var sleepMenu: some View {
        Menu {
            ForEach(SleepOption.allCases) { option in
                Button {
                    player.setSleep(option)
                } label: {
                    if player.sleepOption == option {
                        Label(option.title, systemImage: "checkmark")
                    } else {
                        Text(option.title)
                    }
                }
            }
        } label: {
            Label("Таймер сну", systemImage: player.sleepOption == .off ? "moon" : "moon.fill")
                .labelStyle(.iconOnly)
        }
    }
}
