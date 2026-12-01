import SwiftData
import SwiftUI
import UIKit

enum HabitEditorTarget: Identifiable {
    case new
    case edit(Habit)

    var id: PersistentIdentifier? {
        if case .edit(let habit) = self { habit.persistentModelID } else { nil }
    }
}

/// Adds a habit or edits its name, note, scheduled weekdays and reminder.
///
/// Opens at full height so the sheet rises once; a half-height sheet would stop halfway and then
/// jump again when the keyboard came up.
struct HabitEditorSheet: View {
    let target: HabitEditorTarget

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var name: String
    @State private var notes: String
    @State private var weekdays: Int
    @State private var reminderEnabled: Bool
    @State private var reminderMinute: Int
    /// Whether iOS lets Etch notify; `nil` until checked.
    @State private var notificationsAllowed: Bool?
    @FocusState private var focus: Field?

    private enum Field {
        case name, notes
    }

    init(target: HabitEditorTarget) {
        self.target = target
        if case .edit(let habit) = target {
            _name = State(initialValue: habit.name)
            _notes = State(initialValue: habit.notes)
            _weekdays = State(initialValue: habit.weekdays)
            _reminderEnabled = State(initialValue: habit.reminderEnabled)
            _reminderMinute = State(initialValue: habit.reminderMinute)
        } else {
            _name = State(initialValue: "")
            _notes = State(initialValue: "")
            _weekdays = State(initialValue: 127)
            _reminderEnabled = State(initialValue: false)
            _reminderMinute = State(initialValue: 540)
        }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedNotes: String {
        notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    TextField("Name", text: $name, prompt: Text("Name").foregroundStyle(Graphite.textSecondary))
                        .font(.title3)
                        .focused($focus, equals: .name)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .fieldCard()

                    TextField(
                        "Note", text: $notes,
                        prompt: Text("Note").foregroundStyle(Graphite.textSecondary),
                        axis: .vertical
                    )
                    .font(.body)
                    .lineLimit(4...12)
                    .focused($focus, equals: .notes)
                    .fieldCard()

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Frequency")
                            .font(.headline)
                        HStack(spacing: 6) {
                            ForEach(0..<7, id: \.self) { offset in
                                let index = (Calendar.current.firstWeekday - 1 + offset) % 7
                                let selected = weekdays & (1 << index) != 0
                                Button {
                                    let bit = 1 << index
                                    if selected && weekdays == bit { return }
                                    weekdays ^= bit
                                } label: {
                                    Text(Calendar.current.veryShortStandaloneWeekdaySymbols[index])
                                        .font(.footnote.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(selected ? Graphite.done : Graphite.notDone, in: Circle())
                                        .foregroundStyle(selected ? Graphite.background : Graphite.textPrimary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text(Calendar.current.weekdaySymbols[index]))
                                .accessibilityAddTraits(selected ? .isSelected : [])
                            }
                        }
                    }
                    .padding(16)
                    .graphiteCard()

                    reminderCard
                }
                .foregroundStyle(Graphite.textPrimary)
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? "New Habit" : "Edit Habit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: save)
                        .disabled(trimmedName.isEmpty)
                }
            }
        }
        .presentationDetents([.large])
        .presentationBackground { GraphiteBackground() }
        .onAppear { focus = .name }
        .task { await checkNotifications() }
        .onChange(of: scenePhase) { _, phase in
            // Back from turning notifications on in Settings.
            if phase == .active { Task { await checkNotifications() } }
        }
    }

    private var reminderCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $reminderEnabled.animation()) {
                Text("Reminder")
                    .font(.headline)
            }
            // The app's white tint would make the track as white as the knob, hiding it.
            .tint(Graphite.rest)
            .onChange(of: reminderEnabled) { _, enabled in
                guard enabled else { return }
                focus = nil
                Task { notificationsAllowed = await Reminders.requestAuthorization() }
            }

            if reminderEnabled {
                DatePicker("Time", selection: reminderTime, displayedComponents: .hourAndMinute)

                if notificationsAllowed == false {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Notifications are off for Etch.")
                            .font(.footnote)
                            .foregroundStyle(Graphite.textSecondary)
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .font(.footnote.weight(.semibold))
                    }
                }
            }
        }
        .padding(16)
        .graphiteCard()
    }

    /// `reminderMinute` as a time of day for the picker.
    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.current.date(
                bySettingHour: reminderMinute / 60, minute: reminderMinute % 60, second: 0, of: .now
            ) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            reminderMinute = (parts.hour ?? 9) * 60 + (parts.minute ?? 0)
        }
    }

    /// A reminder synced on from another device asks for permission here, the first time.
    private func checkNotifications() async {
        notificationsAllowed = reminderEnabled
            ? await Reminders.requestAuthorization()
            : await Reminders.isAllowed()
    }

    private var isNew: Bool {
        if case .new = target { true } else { false }
    }

    private func save() {
        guard !trimmedName.isEmpty else { return }
        switch target {
        case .new:
            let habit = Habit(name: trimmedName, sortOrder: Habit.nextSortOrder(in: modelContext))
            habit.notes = trimmedNotes
            habit.weekdays = weekdays
            habit.reminderEnabled = reminderEnabled
            habit.reminderMinute = reminderMinute
            modelContext.insert(habit)
        case .edit(let habit):
            habit.name = trimmedName
            if habit.notes != trimmedNotes { habit.notes = trimmedNotes }
            if habit.weekdays != weekdays { habit.weekdays = weekdays }
            if habit.reminderEnabled != reminderEnabled { habit.reminderEnabled = reminderEnabled }
            if habit.reminderMinute != reminderMinute { habit.reminderMinute = reminderMinute }
        }
        dismiss()
    }
}

private extension View {
    /// A text field's padding and card.
    func fieldCard() -> some View {
        padding(.horizontal, 18)
            .padding(.vertical, 16)
            .graphiteCard(cornerRadius: Graphite.Radius.field)
    }
}

/// "Delete" for a habit's menus, red icon and all. A destructive role colors only the title; the
/// app's white tint would otherwise leave the trash can white.
struct DeleteHabitButton: View {
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            Label {
                Text("Delete")
            } icon: {
                Image(systemName: "trash")
                    .foregroundStyle(.red)
            }
        }
        .tint(.red)
    }
}

extension View {
    /// Asks before deleting the habit in `habit`, since that also deletes its whole history.
    func confirmingDeletion(of habit: Binding<Habit?>, perform delete: @escaping (Habit) -> Void) -> some View {
        alert(
            habit.wrappedValue.map { Text("Delete “\($0.name)”?") } ?? Text(verbatim: ""),
            isPresented: Binding(
                get: { habit.wrappedValue != nil },
                set: { if !$0 { habit.wrappedValue = nil } }
            ),
            presenting: habit.wrappedValue
        ) { target in
            Button("Delete", role: .destructive) { delete(target) }
        } message: { _ in
            Text("Deletes all check-ins. Can’t undo.")
        }
    }
}
