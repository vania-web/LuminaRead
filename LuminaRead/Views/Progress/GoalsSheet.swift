import SwiftUI

/// Редагування цілей читання, рекомендовані та власні набори.
struct GoalsSheet: View {
    @Bindable var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var showingSave = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(GoalPreset.recommended) { preset in presetRow(preset) }
                } header: {
                    Text("Рекомендовані набори")
                } footer: {
                    Text("Орієнтовні набори. Після вибору будь-яку ціль нижче можна змінити.")
                }

                Section("Мої набори") {
                    if settings.customGoalPresets.isEmpty {
                        Text("Збережіть свої цілі як набір, щоб швидко вмикати їх пізніше.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(settings.customGoalPresets) { preset in
                        presetRow(preset)
                            .contextMenu {
                                Button("Перезаписати поточними цілями", systemImage: "square.and.arrow.down") {
                                    overwrite(preset)
                                }
                            }
                    }
                    .onDelete { settings.customGoalPresets.remove(atOffsets: $0) }
                    Button {
                        newName = ""
                        showingSave = true
                    } label: {
                        Label("Зберегти поточні цілі як набір", systemImage: "plus.circle")
                    }
                    .accessibilityIdentifier("Зберегти набір цілей")
                }

                Section("Щодня") {
                    Picker("Вимірювати в", selection: $settings.goalKind) {
                        ForEach(GoalKind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    GoalField(title: "Щодня", unit: settings.goalKind.unit, value: $settings.goalValue,
                              range: 1...(settings.goalKind == .minutes ? 600 : 300), step: 5)
                }

                Section {
                    GoalField(title: "Хвилин", unit: "хв", value: $settings.weeklyMinutesGoal,
                              range: 0...4200, step: 10, offWhenZero: true)
                    GoalField(title: "Книг", unit: "кн.", value: $settings.weeklyBookGoal,
                              range: 0...14, offWhenZero: true)
                } header: {
                    Text("На тиждень")
                } footer: {
                    Text("Нуль вимикає ціль.")
                }

                Section("На рік") {
                    GoalField(title: "Книг", unit: "кн.", value: $settings.yearlyBookGoal, range: 1...365)
                }
            }
            .onChange(of: settings.goalKind) { _, kind in
                if kind == .pages { settings.goalValue = min(settings.goalValue, 300) }
            }
            .navigationTitle("Мої цілі")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .alert("Назва набору", isPresented: $showingSave) {
                TextField("Наприклад, «Відпустка»", text: $newName)
                Button("Зберегти") { saveCurrent() }
                Button("Скасувати", role: .cancel) {}
            }
        }
        .presentationDetents([.large])
    }

    private func presetRow(_ preset: GoalPreset) -> some View {
        Button {
            settings.apply(preset)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(preset.name).font(.headline)
                    if preset.detail != "Мій набір" {
                        Text(preset.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(preset.summary).font(.caption).foregroundStyle(.tint)
                }
                Spacer()
                if settings.matches(preset) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                }
            }
            .foregroundStyle(.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func saveCurrent() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        settings.customGoalPresets.append(settings.currentGoals(named: name))
    }

    private func overwrite(_ preset: GoalPreset) {
        guard let index = settings.customGoalPresets.firstIndex(where: { $0.id == preset.id }) else { return }
        settings.customGoalPresets[index] = settings.currentGoals(named: preset.name, id: preset.id)
    }
}

/// Число зі стрілками та полем для введення; нуль може означати «вимкнено».
private struct GoalField: View {
    let title: String
    let unit: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1
    var offWhenZero = false

    var body: some View {
        Stepper(value: $value, in: range, step: step) {
            HStack {
                Text(title)
                Spacer()
                TextField("0", value: clamped, format: .number)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 60)
                    .textFieldStyle(.roundedBorder)
                Text(offWhenZero && value == 0 ? "вимк." : unit)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 34, alignment: .leading)
            }
        }
    }

    private var clamped: Binding<Int> {
        Binding(
            get: { value },
            set: { value = min(max($0, range.lowerBound), range.upperBound) }
        )
    }
}

/// Картка на екрані «Прогрес»: стислий підсумок цілей і вхід у редагування.
struct GoalEditor: View {
    @Bindable var settings: AppSettings
    @State private var showing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Цілі").font(.headline)
            Text(settings.currentGoals(named: "").summary)
                .font(.subheadline).foregroundStyle(.secondary)
            Button { showing = true } label: {
                Label("Змінити цілі або обрати набір", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("Змінити цілі")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .sheet(isPresented: $showing) { GoalsSheet(settings: settings) }
    }
}
