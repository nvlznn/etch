import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// One day — today unless another is picked above — with every habit as a tile with a dot to tap.
/// Long-press a tile for its menu, or long-press and drag it to reorder.
struct CheckInView: View {
    @Query(Habit.tracked)
    private var habits: [Habit]

    @Environment(\.today) private var today
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(Purchases.self) private var purchases
    @State private var editing: HabitEditorTarget?
    @State private var showsPaywall = false
    /// How many days before today the page is showing. Kept as an offset so "Today" stays
    /// selected when the date rolls over at midnight.
    @State private var daysAgo = 0
    /// The tile being dragged to a new place, if any.
    @State private var dragging: Habit?
    @State private var displayOrder: [PersistentIdentifier] = []
    /// Counts the places a dragged tile has moved through, for a tick of haptic feedback each time.
    @State private var moves = 0
    /// How big one tile is, so a drag can work out which slot of the grid it's held over.
    @State private var tileSize: CGSize = .zero

    private static let columnSpacing: CGFloat = 12
    private static let rowSpacing: CGFloat = 14

    var body: some View {
        NavigationStack {
            ScrollView {
                if habits.isEmpty {
                    EmptyHabitsCard(onAdd: addHabit)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                } else {
                    DaySwitcher(today: today, daysAgo: $daysAgo)
                        .padding(.top, 4)
                        .padding(.bottom, 8)

                    LazyVGrid(columns: columns, spacing: Self.rowSpacing) {
                        ForEach(orderedHabits) { habit in
                            HabitTile(
                                habit: habit,
                                day: today.adding(days: -daysAgo),
                                onEdit: { editing = .edit(habit) }
                            )
                            .onGeometryChange(for: CGSize.self, of: \.size) { tileSize = $0 }
                            .onDrag {
                                dragging = habit
                                displayOrder = orderedHabits.map(\.persistentModelID)
                                return NSItemProvider(object: habit.name as NSString)
                            }
                        }
                    }
                    // One drop target for the whole grid, which works out the slot under the finger
                    // from the grid's fixed layout rather than from tiles that are still sliding.
                    .onDrop(of: [.text], delegate: GridDropDelegate(
                        layout: TileReorder.Layout(
                            columns: columnCount, tileSize: tileSize,
                            spacing: CGSize(width: Self.columnSpacing, height: Self.rowSpacing)
                        ),
                        order: $displayOrder, dragging: $dragging, moves: $moves, finish: finishDrag
                    ))
                    .sensoryFeedback(.selection, trigger: moves)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
            }
            .background { GraphiteBackground() }
            .navigationTitle("Check-In")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Add Habit", systemImage: "plus", action: addHabit)
                }
            }
            .sheet(item: $editing) { HabitEditorSheet(target: $0) }
            .fullScreenCover(isPresented: $showsPaywall) { PaywallView() }
            #if DEBUG
            .task {
                if DebugLaunch.editsScheduledHabit, let habit = habits.first(where: { $0.weekdays != 127 }) {
                    editing = .edit(habit)
                }
                if DebugLaunch.showsPaywall { showsPaywall = true }
            }
            #endif
        }
    }

    /// Opens the editor for a new habit, or the paywall when Etch Free is full.
    private func addHabit() {
        if Plan.canAddHabit(active: habits.count, isPro: purchases.isPro) {
            editing = .new
        } else {
            showsPaywall = true
        }
    }

    /// Three small tiles across; fewer as the text grows.
    private var columnCount: Int {
        switch dynamicTypeSize {
        case ...DynamicTypeSize.large: 3
        case ...DynamicTypeSize.xxxLarge: 2
        default: 1
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Self.columnSpacing), count: columnCount)
    }

    private var orderedHabits: [Habit] {
        // Sorted here too: right after a drop the query may not have picked up the new
        // `sortOrder` yet, and the tiles would flash back to the old order.
        guard !displayOrder.isEmpty else {
            return habits.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        }
        return habits.sorted {
            (displayOrder.firstIndex(of: $0.persistentModelID) ?? Int.max) <
            (displayOrder.firstIndex(of: $1.persistentModelID) ?? Int.max)
        }
    }

    private func finishDrag() {
        for (index, habit) in orderedHabits.enumerated() where habit.sortOrder != index {
            habit.sortOrder = index
        }
        dragging = nil
        displayOrder = []
    }
}

/// Where a dragged tile belongs in the Check-In grid.
nonisolated enum TileReorder {
    /// The grid's fixed layout: slots don't move while tiles animate between them.
    struct Layout: Equatable {
        var columns: Int
        var tileSize: CGSize
        /// Between columns (width) and between rows (height).
        var spacing: CGSize
    }

    /// The slot held at `location`, a point in the grid's own coordinates, or `nil` when the
    /// finger is over a gap, past the last tile, or near a slot's edge.
    ///
    /// Worked out from the layout, not from whichever tile is under the finger: tiles are still
    /// sliding after a move, and the one passing underneath would pull the dragged tile back. In
    /// the layout the dragged tile takes the held slot at once, so holding still never moves it
    /// again.
    static func slot(at location: CGPoint, in layout: Layout, count: Int) -> Int? {
        let tile = layout.tileSize
        guard layout.columns > 0, tile.width > 0, tile.height > 0, location.x >= 0, location.y >= 0 else { return nil }
        let pitchX = tile.width + layout.spacing.width
        let pitchY = tile.height + layout.spacing.height
        let column = Int(location.x / pitchX)
        let row = Int(location.y / pitchY)
        guard column < layout.columns else { return nil }
        let index = row * layout.columns + column
        guard index < count else { return nil }
        let inSlot = CGPoint(x: location.x - CGFloat(column) * pitchX, y: location.y - CGFloat(row) * pitchY)
        return shouldMove(at: inSlot, in: tile) ? index : nil
    }

    /// Only the middle of a slot counts, so a finger resting on the line between two slots
    /// doesn't flick the tile between them.
    static func shouldMove(at location: CGPoint, in size: CGSize) -> Bool {
        guard size.width > 0, size.height > 0 else { return true }
        let middle = CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.2, dy: size.height * 0.2)
        return middle.contains(location)
    }
}

/// Reorders live while a tile is dragged: holding it over the middle of a slot moves it there.
private struct GridDropDelegate: DropDelegate {
    let layout: TileReorder.Layout
    @Binding var order: [PersistentIdentifier]
    @Binding var dragging: Habit?
    @Binding var moves: Int
    let finish: () -> Void

    func dropUpdated(info: DropInfo) -> DropProposal? {
        moveDragged(at: info.location)
        return DropProposal(operation: .move)
    }

    private func moveDragged(at location: CGPoint) {
        guard let dragging,
              let from = order.firstIndex(of: dragging.persistentModelID),
              let to = TileReorder.slot(at: location, in: layout, count: order.count),
              to != from
        else { return }
        withAnimation(.interactiveSpring(response: 0.32, dampingFraction: 0.82)) {
            order.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
        moves += 1
    }

    func performDrop(info: DropInfo) -> Bool {
        // A quick flick can let go before an update arrives for where it ended.
        moveDragged(at: info.location)
        finish()
        return true
    }
}

/// The day being checked in: its date between a back and a forward arrow. Forward stops at today.
private struct DaySwitcher: View {
    let today: Day
    @Binding var daysAgo: Int

    var body: some View {
        HStack {
            arrow("Previous Day", systemImage: "chevron.left") { daysAgo += 1 }

            Spacer()

            Text(today.adding(days: -daysAgo).date(), format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                .font(.title3.weight(.semibold))
                .foregroundStyle(Graphite.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Spacer()

            arrow("Next Day", systemImage: "chevron.right") { daysAgo -= 1 }
                .disabled(daysAgo == 0)
        }
        .padding(.horizontal, 16)
        .sensoryFeedback(.selection, trigger: daysAgo)
    }

    private func arrow(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {
        Button {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction, action)
        } label: {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.secondary)
    }
}

/// Shown instead of the habit list when there are no habits.
struct EmptyHabitsCard: View {
    /// When set, the card offers an "Add Habit" button.
    var onAdd: (() -> Void)?

    var body: some View {
        VStack(spacing: 28) {
            Text("No habits")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Graphite.textPrimary)
                .multilineTextAlignment(.center)

            if let onAdd {
                Button(action: onAdd) {
                    Label("Add Habit", systemImage: "plus")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }
                .buttonStyle(.primary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
        .padding(.horizontal, 24)
        .graphiteCard()
    }
}

#if DEBUG
#Preview("Habits") {
    CheckInView()
        .modelContainer(PreviewStore.withHabits)
        .environment(Purchases())
        .preferredColorScheme(.dark)
        .tint(.white)
}

#Preview("Empty") {
    CheckInView()
        .modelContainer(PreviewStore.empty)
        .environment(Purchases())
        .preferredColorScheme(.dark)
        .tint(.white)
}
#endif
