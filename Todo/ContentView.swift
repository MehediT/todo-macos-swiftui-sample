//
//  ContentView.swift
//  Todo
//
//  Created by Jordan Singer on 7/6/20.
//

import Observation
import SwiftUI

// MARK: - Models

struct TodoTask: Identifiable, Hashable, Codable {
    var id: UUID = UUID()
    var title: String
    var isCompleted: Bool = false
    var isToday: Bool = false
    var dueDate: Date? = nil
    var listID: UUID? = nil
    var isTrashed: Bool = false
    var createdAt: Date = Date()
    var completedAt: Date? = nil
    var trashedAt: Date? = nil
}

struct TaskList: Identifiable, Hashable, Codable {
    var id: UUID = UUID()
    var name: String
    var icon: String = "list.bullet"
}

enum SidebarItem: Hashable {
    case tasks
    case today
    case upcoming
    case activity
    case trash
    case list(UUID)
}

// MARK: - Store

@Observable
final class TodoStore {
    var tasks: [TodoTask] = [] {
        didSet { save() }
    }

    var lists: [TaskList] = [] {
        didSet { save() }
    }

    var selection: SidebarItem = .tasks
    var focusedTaskID: UUID? = nil
    var isPresentingNewListSheet: Bool = false

    private let tasksKey = "todo.saved.tasks.v1"
    private let listsKey = "todo.saved.lists.v1"
    private var isLoading = false

    init() {
        load()
    }

    // MARK: Queries

    func tasks(for item: SidebarItem, searchText: String = "") -> [TodoTask] {
        let calendar = Calendar.current
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let base: [TodoTask]
        switch item {
        case .tasks:
            base = tasks.filter { !$0.isTrashed }
        case .today:
            base = tasks.filter { task in
                guard !task.isTrashed else { return false }
                if task.isToday { return true }
                if let due = task.dueDate, calendar.isDateInToday(due) { return true }
                return false
            }
        case .upcoming:
            base = tasks
                .filter { !$0.isTrashed && $0.dueDate != nil }
                .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
        case .activity:
            base = tasks
                .filter { !$0.isTrashed && $0.isCompleted }
                .sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) }
        case .trash:
            base = tasks
                .filter { $0.isTrashed }
                .sorted { ($0.trashedAt ?? $0.createdAt) > ($1.trashedAt ?? $1.createdAt) }
        case .list(let listID):
            base = tasks.filter { !$0.isTrashed && $0.listID == listID }
        }

        guard !query.isEmpty else { return base }
        return base.filter { $0.title.lowercased().contains(query) }
    }

    func activeCount(for item: SidebarItem) -> Int {
        switch item {
        case .activity, .trash:
            return tasks(for: item).count
        default:
            return tasks(for: item).filter { !$0.isCompleted }.count
        }
    }

    func title(for item: SidebarItem) -> String {
        switch item {
        case .tasks: return "Tasks"
        case .today: return "Today"
        case .upcoming: return "Upcoming"
        case .activity: return "Activity"
        case .trash: return "Trash"
        case .list(let id):
            return lists.first(where: { $0.id == id })?.name ?? "List"
        }
    }

    func systemImage(for item: SidebarItem) -> String {
        switch item {
        case .tasks: return "largecircle.fill.circle"
        case .today: return "star.fill"
        case .upcoming: return "calendar"
        case .activity: return "clock.fill"
        case .trash: return "trash.fill"
        case .list(let id):
            return lists.first(where: { $0.id == id })?.icon ?? "list.bullet"
        }
    }

    func canAddTasks(in item: SidebarItem) -> Bool {
        switch item {
        case .activity, .trash:
            return false
        default:
            return true
        }
    }

    // MARK: Task Mutations

    @discardableResult
    func addTask(title: String = "", in item: SidebarItem? = nil) -> TodoTask {
        let target = item ?? selection
        let resolvedTarget: SidebarItem = canAddTasks(in: target) ? target : .tasks
        if target != resolvedTarget {
            selection = resolvedTarget
        }

        var task = TodoTask(title: title)
        switch resolvedTarget {
        case .today:
            task.isToday = true
            task.dueDate = Date()
        case .upcoming:
            task.dueDate = Calendar.current.date(byAdding: .day, value: 1, to: Date())
        case .list(let listID):
            task.listID = listID
        default:
            break
        }

        tasks.insert(task, at: 0)
        focusedTaskID = task.id
        return task
    }

    func requestNewTask() {
        addTask(title: "", in: selection)
    }

    func updateTitle(_ newTitle: String, for taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].title = newTitle
    }

    func toggleCompletion(for taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].isCompleted.toggle()
        tasks[index].completedAt = tasks[index].isCompleted ? Date() : nil
    }

    func toggleToday(for taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].isToday.toggle()
    }

    func setDueDate(_ date: Date?, for taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].dueDate = date
    }

    func assignList(_ listID: UUID?, for taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].listID = listID
    }

    func moveToTrash(_ taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].isTrashed = true
        tasks[index].trashedAt = Date()
    }

    func restoreFromTrash(_ taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[index].isTrashed = false
        tasks[index].trashedAt = nil
    }

    func deletePermanently(_ taskID: UUID) {
        tasks.removeAll { $0.id == taskID }
    }

    func emptyTrash() {
        tasks.removeAll { $0.isTrashed }
    }

    func cleanupEmptyTaskIfNeeded(_ taskID: UUID) {
        guard let task = tasks.first(where: { $0.id == taskID }) else { return }
        if task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            tasks.removeAll { $0.id == taskID }
        }
    }

    // MARK: List Mutations

    @discardableResult
    func addList(name: String, icon: String = "list.bullet") -> TaskList? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let newList = TaskList(name: trimmed, icon: icon)
        lists.append(newList)
        selection = .list(newList.id)
        return newList
    }

    func renameList(_ listID: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = lists.firstIndex(where: { $0.id == listID }) else { return }
        lists[index].name = trimmed
    }

    func deleteList(_ listID: UUID) {
        for idx in tasks.indices where tasks[idx].listID == listID {
            tasks[idx].listID = nil
        }
        lists.removeAll { $0.id == listID }
        if selection == .list(listID) {
            selection = .tasks
        }
    }

    // MARK: Persistence

    private func save() {
        guard !isLoading else { return }
        let encoder = JSONEncoder()
        if let tasksData = try? encoder.encode(tasks) {
            UserDefaults.standard.set(tasksData, forKey: tasksKey)
        }
        if let listsData = try? encoder.encode(lists) {
            UserDefaults.standard.set(listsData, forKey: listsKey)
        }
    }

    private func load() {
        isLoading = true
        defer { isLoading = false }

        let decoder = JSONDecoder()
        if let tasksData = UserDefaults.standard.data(forKey: tasksKey),
           let decodedTasks = try? decoder.decode([TodoTask].self, from: tasksData) {
            tasks = decodedTasks
            if let listsData = UserDefaults.standard.data(forKey: listsKey),
               let decodedLists = try? decoder.decode([TaskList].self, from: listsData) {
                lists = decodedLists
            }
            return
        }

        // Seed initial sample tasks on first launch
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date())
        let nextWeek = Calendar.current.date(byAdding: .day, value: 4, to: Date())
        let now = Date()

        tasks = [
            TodoTask(title: "Here’s to the crazy ones", isToday: true),
            TodoTask(title: "the misfits, the rebels, the troublemakers", isCompleted: true, completedAt: now.addingTimeInterval(-3600)),
            TodoTask(title: "the round pegs in the square holes…", isToday: true),
            TodoTask(title: "the ones who see things differently — they’re not fond of rules…", dueDate: tomorrow),
            TodoTask(title: "You can quote them, disagree with them, glorify or vilify them"),
            TodoTask(title: "but the only thing you can’t do is ignore them because they change things…", dueDate: nextWeek),
            TodoTask(title: "they push the human race forward", isCompleted: true, completedAt: now.addingTimeInterval(-7200)),
            TodoTask(title: "and while some may see them as the crazy ones"),
            TodoTask(title: "we see genius", isCompleted: true, completedAt: now.addingTimeInterval(-10800)),
            TodoTask(title: "because the ones who are crazy enough to think that they can change the world"),
            TodoTask(title: "are the ones who do.")
        ]
    }
}

// MARK: - Main View

struct ContentView: View {
    @Bindable var store: TodoStore
    @State private var searchText: String = ""
    @State private var renamingList: TaskList? = nil
    @State private var listNameDraft: String = ""

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<SidebarItem?>(
                get: { store.selection },
                set: { if let newValue = $0 { store.selection = newValue } }
            )) {
                Section {
                    sidebarRow(for: .tasks, tint: .blue)
                    sidebarRow(for: .today, tint: .orange)
                    sidebarRow(for: .upcoming, tint: .red)
                }

                Section {
                    sidebarRow(for: .activity, tint: .green)
                    sidebarRow(for: .trash, tint: .secondary)
                }

                Section("Lists") {
                    ForEach(store.lists) { list in
                        sidebarRow(for: .list(list.id), tint: .accentColor)
                            .contextMenu {
                                Button("Rename") {
                                    listNameDraft = list.name
                                    renamingList = list
                                }
                                Button("Delete List", role: .destructive) {
                                    store.deleteList(list.id)
                                }
                            }
                    }

                    Button {
                        listNameDraft = ""
                        store.isPresentingNewListSheet = true
                    } label: {
                        Label("New List", systemImage: "plus")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 260)
        } detail: {
            TasksDetailView(store: store, searchText: $searchText)
        }
        .sheet(isPresented: $store.isPresentingNewListSheet) {
            ListEditorSheet(
                title: "New List",
                confirmLabel: "Create",
                name: $listNameDraft
            ) {
                store.addList(name: listNameDraft)
                store.isPresentingNewListSheet = false
            } onCancel: {
                store.isPresentingNewListSheet = false
            }
        }
        .sheet(item: $renamingList) { list in
            ListEditorSheet(
                title: "Rename List",
                confirmLabel: "Save",
                name: $listNameDraft
            ) {
                store.renameList(list.id, to: listNameDraft)
                renamingList = nil
            } onCancel: {
                renamingList = nil
            }
        }
    }

    private func sidebarRow(for item: SidebarItem, tint: Color) -> some View {
        let count = store.activeCount(for: item)
        return Label {
            Text(store.title(for: item))
        } icon: {
            Image(systemName: store.systemImage(for: item))
                .foregroundStyle(tint)
        }
        .badge(count)
        .tag(item)
    }
}

// MARK: - Detail View

struct TasksDetailView: View {
    @Bindable var store: TodoStore
    @Binding var searchText: String
    @State private var quickAddTitle: String = ""
    @FocusState private var focusedTaskID: UUID?

    private var filteredTasks: [TodoTask] {
        store.tasks(for: store.selection, searchText: searchText)
    }

    var body: some View {
        VStack(spacing: 0) {
            if store.selection == .trash && !filteredTasks.isEmpty {
                HStack {
                    Text("Deleted tasks are kept here until permanently removed.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Empty Trash", role: .destructive) {
                        store.emptyTrash()
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.quaternary.opacity(0.4))

                Divider()
            }

            if store.canAddTasks(in: store.selection) {
                HStack(spacing: 10) {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(.secondary)
                    TextField("Add a task and press Return…", text: $quickAddTitle)
                        .textFieldStyle(.plain)
                        .onSubmit {
                            let trimmed = quickAddTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            store.addTask(title: trimmed)
                            store.focusedTaskID = nil
                            quickAddTitle = ""
                        }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.background)

                Divider()
            }

            if filteredTasks.isEmpty {
                emptyStateView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(filteredTasks) { task in
                        TaskRowView(
                            task: task,
                            store: store,
                            isTrashView: store.selection == .trash,
                            focusedTaskID: $focusedTaskID
                        )
                    }
                }
                .listStyle(.inset)
            }
        }
        .navigationTitle(store.title(for: store.selection))
        .searchable(text: $searchText, prompt: "Search tasks")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if store.selection == .trash {
                    Button {
                        store.emptyTrash()
                    } label: {
                        Label("Empty Trash", systemImage: "trash")
                    }
                    .disabled(filteredTasks.isEmpty)
                    .help("Empty Trash")
                } else if store.canAddTasks(in: store.selection) {
                    Button {
                        store.addTask(title: "")
                    } label: {
                        Label("New Task", systemImage: "plus")
                    }
                    .help("New Task (Cmd+N)")
                }
            }
        }
        .onChange(of: store.focusedTaskID) { _, newID in
            if let newID {
                focusedTaskID = newID
            }
        }
        .onChange(of: focusedTaskID) { oldID, newID in
            if let oldID, oldID != newID {
                store.cleanupEmptyTaskIfNeeded(oldID)
            }
            if newID == nil {
                store.focusedTaskID = nil
            }
        }
    }

    @ViewBuilder
    private var emptyStateView: some View {
        if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else {
            switch store.selection {
            case .trash:
                ContentUnavailableView(
                    "Trash is Empty",
                    systemImage: "trash",
                    description: Text("Deleted tasks will appear here.")
                )
            case .activity:
                ContentUnavailableView(
                    "No Completed Tasks",
                    systemImage: "clock",
                    description: Text("Tasks you complete will appear here.")
                )
            case .upcoming:
                ContentUnavailableView(
                    "No Scheduled Tasks",
                    systemImage: "calendar",
                    description: Text("Schedule a due date on a task to see it in Upcoming.")
                )
            case .today:
                ContentUnavailableView(
                    "Nothing for Today",
                    systemImage: "star",
                    description: Text("Add a task here or star an existing task for Today.")
                )
            default:
                ContentUnavailableView(
                    "No Tasks",
                    systemImage: "checklist",
                    description: Text("Use the input bar above or press Cmd+N to create a task.")
                )
            }
        }
    }
}

// MARK: - Task Row

struct TaskRowView: View {
    let task: TodoTask
    @Bindable var store: TodoStore
    let isTrashView: Bool
    var focusedTaskID: FocusState<UUID?>.Binding

    @State private var isHovering: Bool = false
    @State private var isShowingDatePicker: Bool = false

    private var titleBinding: Binding<String> {
        Binding(
            get: { task.title },
            set: { store.updateTitle($0, for: task.id) }
        )
    }

    private var dueDateBinding: Binding<Date> {
        Binding(
            get: { task.dueDate ?? Date() },
            set: { store.setDueDate($0, for: task.id) }
        )
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if !isTrashView {
                Button {
                    withAnimation(.snappy(duration: 0.15)) {
                        store.toggleCompletion(for: task.id)
                    }
                } label: {
                    Image(systemName: task.isCompleted ? "largecircle.fill.circle" : "circle")
                        .font(.system(size: 15))
                        .foregroundStyle(task.isCompleted ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(task.isCompleted ? "Mark as Incomplete" : "Mark as Completed")
            } else {
                Image(systemName: "trash")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                if isTrashView {
                    Text(task.title.isEmpty ? "Untitled Task" : task.title)
                        .strikethrough(task.isCompleted)
                        .foregroundStyle(.secondary)
                } else {
                    TextField("Task title", text: titleBinding)
                        .textFieldStyle(.plain)
                        .strikethrough(task.isCompleted)
                        .foregroundStyle(task.isCompleted ? .secondary : .primary)
                        .focused(focusedTaskID, equals: task.id)
                        .onSubmit {
                            store.cleanupEmptyTaskIfNeeded(task.id)
                            focusedTaskID.wrappedValue = nil
                        }
                }

                if let subtitle = metadataSubtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            if isTrashView {
                Button("Restore") {
                    store.restoreFromTrash(task.id)
                }
                .controlSize(.small)

                Button(role: .destructive) {
                    store.deletePermanently(task.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Delete Permanently")
            } else {
                HStack(spacing: 8) {
                    if let due = task.dueDate {
                        Text(due, format: .dateTime.month(.abbreviated).day())
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                            .foregroundStyle(.secondary)
                    }

                    if task.isToday || isHovering {
                        Button {
                            store.toggleToday(for: task.id)
                        } label: {
                            Image(systemName: task.isToday ? "star.fill" : "star")
                                .foregroundStyle(task.isToday ? .orange : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help(task.isToday ? "Remove from Today" : "Add to Today")
                    }

                    if isHovering || isShowingDatePicker {
                        Button {
                            isShowingDatePicker.toggle()
                        } label: {
                            Image(systemName: "calendar")
                                .foregroundStyle(task.dueDate != nil ? .red : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Schedule Due Date")
                        .popover(isPresented: $isShowingDatePicker, arrowEdge: .bottom) {
                            VStack(alignment: .leading, spacing: 10) {
                                DatePicker(
                                    "Due Date",
                                    selection: dueDateBinding,
                                    displayedComponents: .date
                                )
                                .datePickerStyle(.graphical)
                                .labelsHidden()

                                HStack {
                                    if task.dueDate != nil {
                                        Button("Clear Date", role: .destructive) {
                                            store.setDueDate(nil, for: task.id)
                                            isShowingDatePicker = false
                                        }
                                    }
                                    Spacer()
                                    Button("Done") {
                                        if task.dueDate == nil {
                                            store.setDueDate(Date(), for: task.id)
                                        }
                                        isShowingDatePicker = false
                                    }
                                    .keyboardShortcut(.defaultAction)
                                }
                            }
                            .padding(12)
                        }

                        Button {
                            store.moveToTrash(task.id)
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Move to Trash")
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .onHover { hovering in
            isHovering = hovering
        }
        .contextMenu {
            if isTrashView {
                Button("Restore") {
                    store.restoreFromTrash(task.id)
                }
                Button("Delete Permanently", role: .destructive) {
                    store.deletePermanently(task.id)
                }
            } else {
                Button(task.isCompleted ? "Mark as Incomplete" : "Mark as Completed") {
                    store.toggleCompletion(for: task.id)
                }
                Button(task.isToday ? "Remove from Today" : "Add to Today") {
                    store.toggleToday(for: task.id)
                }
                Button("Schedule Due Date…") {
                    isShowingDatePicker = true
                }
                if task.dueDate != nil {
                    Button("Clear Due Date") {
                        store.setDueDate(nil, for: task.id)
                    }
                }

                if !store.lists.isEmpty {
                    Menu("Move to List") {
                        Button("None (General Tasks)") {
                            store.assignList(nil, for: task.id)
                        }
                        Divider()
                        ForEach(store.lists) { list in
                            Button(list.name) {
                                store.assignList(list.id, for: task.id)
                            }
                        }
                    }
                }

                Divider()
                Button("Move to Trash", role: .destructive) {
                    store.moveToTrash(task.id)
                }
            }
        }
    }

    private var metadataSubtitle: String? {
        if store.selection == .activity, let completedAt = task.completedAt {
            return "Completed \(completedAt.formatted(date: .abbreviated, time: .shortened))"
        }
        if let listID = task.listID,
           store.selection != .list(listID),
           let listName = store.lists.first(where: { $0.id == listID })?.name {
            return listName
        }
        return nil
    }
}

// MARK: - List Editor Sheet

struct ListEditorSheet: View {
    let title: String
    let confirmLabel: String
    @Binding var name: String
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.headline)

            TextField("List name", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    onConfirm()
                }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(confirmLabel, action: onConfirm)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 300)
    }
}

#Preview {
    ContentView(store: TodoStore())
}
