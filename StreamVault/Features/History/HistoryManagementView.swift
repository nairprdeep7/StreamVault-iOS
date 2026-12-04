import SwiftUI

public enum HistoryTabKind: String, CaseIterable, Identifiable {
    case video = "Video"
    case music = "Music"
    case search = "Search"

    public var id: String { rawValue }
}

/// Complete profile-isolated History Management:
/// - Divided strictly into Video History, Music History, and Search History
/// - Search within history, sort by date, delete individual entries, clear all, clear by date range,
///   and pause history recording per category.
public struct HistoryManagementView: View {
    @Environment(\.svPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var env

    @State private var selectedTab: HistoryTabKind
    @State private var filterText: String = ""
    @State private var sortAscending: Bool = false
    @State private var showDateRangeSheet: Bool = false
    @State private var rangeStart: Date = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
    @State private var rangeEnd: Date = .now
    @State private var confirmClearAll: Bool = false

    public init(initialTab: HistoryTabKind = .video) {
        self._selectedTab = State(initialValue: initialTab)
    }

    public var body: some View {
        let _ = env.profileStore.dataRevision
        let profile = env.accountManager.activeProfile
        let privacy = env.profileStore.privacyState(for: profile.id)

        NavigationStack {
            VStack(spacing: 12) {
                // Active profile badge confirming data isolation
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(palette.accent)
                    Text("Isolated History for \(profile.displayName)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(palette.accentSubtle)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, 16)

                Picker("History Type", selection: $selectedTab) {
                    ForEach(HistoryTabKind.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                // Search within history + Date sort toggle
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(palette.textSecondary)
                        TextField("Search \(selectedTab.rawValue.lowercased()) history…", text: $filterText)
                            .foregroundStyle(palette.textPrimary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(palette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Button {
                        sortAscending.toggle()
                    } label: {
                        Image(systemName: sortAscending ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                            .font(.title3)
                            .foregroundStyle(palette.accent)
                            .frame(width: 38, height: 38)
                            .background(palette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(sortAscending ? "Sorted oldest first" : "Sorted newest first")
                }
                .padding(.horizontal, 16)

                // Pause recording toggle & Date range clear buttons
                HStack(spacing: 10) {
                    Toggle(isOn: pauseBinding(for: selectedTab, privacy: privacy, profileID: profile.id)) {
                        Text("Pause \(selectedTab.rawValue) History")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.textPrimary)
                    }
                    .tint(palette.accent)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(palette.card)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, 16)

                HStack(spacing: 10) {
                    Button {
                        showDateRangeSheet = true
                    } label: {
                        Label("Clear Date Range", systemImage: "calendar.badge.minus")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(palette.card)
                            .foregroundStyle(palette.textPrimary)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        confirmClearAll = true
                    } label: {
                        Label("Clear All", systemImage: "trash")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(palette.destructive.opacity(0.15))
                            .foregroundStyle(palette.destructive)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)

                // History List
                List {
                    switch selectedTab {
                    case .video:
                        let rows = env.profileStore.fetchWatchHistory(
                            for: profile.id,
                            searchText: filterText,
                            ascending: sortAscending
                        )
                        if rows.isEmpty {
                            Text("No video watch history matches your filter.")
                                .foregroundStyle(palette.textSecondary)
                                .listRowBackground(palette.canvas)
                        } else {
                            ForEach(rows, id: \.compositeKey) { row in
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(row.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(palette.textPrimary)
                                            .lineLimit(2)
                                        Text("\(row.channelName) • Saved at \(MediaTimeFormatter.format(seconds: row.lastPositionSeconds))")
                                            .font(.caption)
                                            .foregroundStyle(palette.textSecondary)
                                        Text(row.watchedAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption2)
                                            .foregroundStyle(palette.textTertiary)
                                    }
                                    Spacer()
                                }
                                .listRowBackground(palette.card)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        env.profileStore.deleteWatchHistoryEntry(videoID: row.videoID, for: profile.id)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        }

                    case .music:
                        let rows = env.profileStore.fetchMusicHistory(
                            for: profile.id,
                            searchText: filterText,
                            ascending: sortAscending
                        )
                        if rows.isEmpty {
                            Text("No music history matches your filter.")
                                .foregroundStyle(palette.textSecondary)
                                .listRowBackground(palette.canvas)
                        } else {
                            ForEach(rows, id: \.compositeKey) { row in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(row.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.textPrimary)
                                    Text("\(row.artistName) • \(row.albumTitle)")
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                    Text(row.playedAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption2)
                                        .foregroundStyle(palette.textTertiary)
                                }
                                .listRowBackground(palette.card)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        env.profileStore.deleteMusicHistoryEntry(trackID: row.trackID, for: profile.id)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        }

                    case .search:
                        let rows = env.profileStore.fetchSearchHistory(
                            for: profile.id,
                            mode: nil,
                            searchText: filterText,
                            ascending: sortAscending
                        )
                        if rows.isEmpty {
                            Text("No search history matches your filter.")
                                .foregroundStyle(palette.textSecondary)
                                .listRowBackground(palette.canvas)
                        } else {
                            ForEach(rows, id: \.compositeKey) { row in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(row.query)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(palette.textPrimary)
                                        Text("\(row.modeRawValue.capitalized) Mode • \(row.searchedAt.formatted(date: .abbreviated, time: .shortened))")
                                            .font(.caption2)
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    Spacer()
                                }
                                .listRowBackground(palette.card)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        env.profileStore.deleteSearchHistoryEntry(compositeKey: row.compositeKey)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .padding(.top, 8)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle("History Manager")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(palette.accent)
                }
            }
            .sheet(isPresented: $showDateRangeSheet) {
                dateRangeSheet(profileID: profile.id)
                    .presentationDetents([.medium])
            }
            .confirmationDialog(
                "Clear all \(selectedTab.rawValue) History for \(profile.displayName)?",
                isPresented: $confirmClearAll,
                titleVisibility: .visible
            ) {
                Button("Clear All \(selectedTab.rawValue) History", role: .destructive) {
                    clearHistory(profileID: profile.id, from: nil, to: nil)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Other profiles' histories will remain completely untouched.")
            }
        }
    }

    private func dateRangeSheet(profileID: String) -> some View {
        NavigationStack {
            Form {
                Section("Quick Presets") {
                    Button("Last 24 Hours") {
                        let start = Calendar.current.date(byAdding: .day, value: -1, to: .now)
                        clearHistory(profileID: profileID, from: start, to: .now)
                        showDateRangeSheet = false
                    }
                    Button("Last 7 Days") {
                        let start = Calendar.current.date(byAdding: .day, value: -7, to: .now)
                        clearHistory(profileID: profileID, from: start, to: .now)
                        showDateRangeSheet = false
                    }
                    Button("Last 30 Days") {
                        let start = Calendar.current.date(byAdding: .day, value: -30, to: .now)
                        clearHistory(profileID: profileID, from: start, to: .now)
                        showDateRangeSheet = false
                    }
                }

                Section("Custom Range") {
                    DatePicker("From", selection: $rangeStart, displayedComponents: [.date, .hourAndMinute])
                    DatePicker("To", selection: $rangeEnd, displayedComponents: [.date, .hourAndMinute])
                    Button("Clear Selected Range", role: .destructive) {
                        clearHistory(profileID: profileID, from: min(rangeStart, rangeEnd), to: max(rangeStart, rangeEnd))
                        showDateRangeSheet = false
                    }
                }
            }
            .navigationTitle("Clear by Date Range")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { showDateRangeSheet = false }
                }
            }
        }
    }

    private func pauseBinding(
        for tab: HistoryTabKind,
        privacy: ProfilePrivacyRecord,
        profileID: String
    ) -> Binding<Bool> {
        switch tab {
        case .video:
            return Binding(
                get: { privacy.pauseWatchHistory },
                set: { env.profileStore.setPauseWatchHistory($0, for: profileID) }
            )
        case .music:
            return Binding(
                get: { privacy.pauseMusicHistory },
                set: { env.profileStore.setPauseMusicHistory($0, for: profileID) }
            )
        case .search:
            return Binding(
                get: { privacy.pauseSearchHistory },
                set: { env.profileStore.setPauseSearchHistory($0, for: profileID) }
            )
        }
    }

    private func clearHistory(profileID: String, from start: Date?, to end: Date?) {
        switch selectedTab {
        case .video:
            env.profileStore.clearWatchHistory(for: profileID, from: start, to: end)
        case .music:
            env.profileStore.clearMusicHistory(for: profileID, from: start, to: end)
        case .search:
            env.profileStore.clearSearchHistory(for: profileID, mode: nil, from: start, to: end)
        }
    }
}
