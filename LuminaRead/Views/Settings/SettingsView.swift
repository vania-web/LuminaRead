import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var apiKey = ""
    @State private var keyStatus: String? = nil
    @State private var cachedCount = 0

    var body: some View {
        @Bindable var settings = app.settings

        Form {
            Section("Переклад") {
                Picker("Мова перекладу", selection: $settings.targetLanguage) {
                    ForEach(TranslationLanguage.all) { Text($0.name).tag($0.code) }
                }
                Picker("Перекладач", selection: $settings.provider) {
                    ForEach(TranslationProvider.allCases) { Text($0.title).tag($0) }
                }
                if settings.provider == .apple {
                    Text("Працює на пристрої (iOS 18+). Під час першого перекладу iOS запропонує завантажити мови. У симуляторі не працює.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            if settings.provider == .cloud {
                Section {
                    TextField("Адреса API", text: $settings.cloudBaseURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Модель", text: $settings.cloudModel)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("API-ключ", text: $apiKey)
                    Button("Зберегти ключ") {
                        let saved = KeychainStore.save(apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                                                       account: KeychainStore.apiKeyAccount)
                        keyStatus = saved ? "Збережено в Keychain." : "Не вдалося зберегти ключ."
                    }
                    if let keyStatus {
                        Text(keyStatus).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("ШІ-перекладач")
                } footer: {
                    Text("Текст абзаців, які ви перекладаєте, надсилається на вказаний сервер.")
                }
            }

            Section("Озвучення") {
                VStack(alignment: .leading) {
                    Text("Швидкість: \(String(format: "%.1f×", settings.speed))")
                    Slider(value: $settings.speed, in: 0.7...2.0, step: 0.1)
                }
                Toggle("Двомовний режим", isOn: $settings.bilingualAudio)
                Text("Голоси кращої якості завантажуються в Параметрах iOS: Доступність → Читання й озвучення → Голоси.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Кеш перекладів") {
                LabeledContent("Збережено фрагментів", value: "\(cachedCount)")
                Button("Очистити кеш", role: .destructive) {
                    app.translation.clearCache()
                    cachedCount = 0
                }
            }
        }
        .navigationTitle("Налаштування")
        .onAppear {
            apiKey = KeychainStore.read(KeychainStore.apiKeyAccount) ?? ""
            cachedCount = app.translation.cachedCount
        }
    }
}
