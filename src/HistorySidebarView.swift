import SwiftUI

struct HistorySidebarView: View {
    @ObservedObject var state: AppState
    @State private var searchQuery = ""
    @State private var showClearConfirmation = false

    private var filteredRecords: [TranscriptRecord] {
        state.history.filtered(query: searchQuery)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: DS.Spacing.sm) {
                Text("History")
                    .font(DS.Fonts.sectionTitle)
                Spacer()
                if !state.history.records.isEmpty {
                    Button {
                        showClearConfirmation = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: DS.Size.iconSM))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Clear all history")
                    .accessibilityLabel("Clear all transcription history")
                }
            }
            .padding(.horizontal, DS.Spacing.md)
            .padding(.vertical, DS.Spacing.sm + 2)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Search transcripts…", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.callout)
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous))
            .padding(.horizontal, DS.Spacing.md)
            .padding(.bottom, DS.Spacing.sm)

            Divider()
                .opacity(0.6)

            if filteredRecords.isEmpty {
                VStack(spacing: DS.Spacing.sm) {
                    Spacer()
                    Image(systemName: searchQuery.isEmpty ? "clock" : "magnifyingglass")
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text(searchQuery.isEmpty ? "No recent transcriptions" : "No matches")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                List(filteredRecords) { record in
                    let isSelected = state.activeRecordID == record.id
                    Button {
                        state.openHistoryRecord(record)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Image(systemName: record.source == .dictation ? "mic.fill" : "waveform")
                                    .font(.system(size: 10))
                                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                Text(record.title)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                                    .foregroundStyle(.primary)
                                Spacer()
                            }

                            HStack(spacing: 6) {
                                Text(record.createdAt, style: .relative)
                                Text("•")
                                Text(record.formattedDuration)
                                    .monospacedDigit()
                                Text("•")
                                Text("\(record.wordCount)w")
                                    .monospacedDigit()
                            }
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(
                        isSelected
                            ? Color.accentColor.opacity(0.16)
                            : Color.clear
                    )
                    .contextMenu {
                        Button("Open") {
                            state.openHistoryRecord(record)
                        }
                        Button("Copy Text") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(record.text, forType: .string)
                            state.showToast("Copied to clipboard")
                        }
                        Divider()
                        Button("Delete", role: .destructive) {
                            state.deleteHistoryRecord(record)
                        }
                    }
                }
                .listStyle(.sidebar)
            }
        }
        .frame(width: 240)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.6))
        .confirmationDialog(
            "Clear all transcription history?",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear History", role: .destructive) {
                state.clearHistory()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes all locally stored transcripts from this Mac. Audio files on disk are not deleted.")
        }
    }
}
