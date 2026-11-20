import SwiftUI

struct AIPlanReview: View {
    @Bindable var session: AIPlanSession
    let onEdit: (AIPlanItem) -> Void

    var body: some View {
        if let proposal = session.proposal {
            Section("Your proposal") {
                Text(proposal.summary).accessibilityIdentifier("ai-summary")
                if !proposal.items.isEmpty {
                    Text("Tap a proposed item to edit it. Swipe left to remove it.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }

            if !timelineRows.isEmpty {
                Section("Timeline preview") {
                    ForEach(timelineRows) { row in
                        if let item = row.proposed {
                            Button { onEdit(item) } label: {
                                timelineRow(title: item.title, minute: row.minute, duration: row.duration,
                                            detail: item.durationIsEstimate ? "Estimated duration" : nil, note: item.note,
                                            isExisting: false)
                            }
                            .accessibilityIdentifier("ai-proposed-\(item.title)")
                            .swipeActions {
                                Button("Remove", role: .destructive) { remove(item.id) }
                            }
                        } else {
                            timelineRow(title: row.title, minute: row.minute, duration: row.duration,
                                        detail: "Already planned", note: "", isExisting: true)
                        }
                    }
                }
            }

            let later = proposal.items.filter { $0.startMinute == nil }
            if !later.isEmpty {
                Section("Unscheduled") {
                    ForEach(later) { item in
                        Button { onEdit(item) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.title).foregroundStyle(PlannerTheme.ink)
                                Text(item.note.isEmpty ? "No room selected yet" : item.note)
                                    .font(.footnote).foregroundStyle(.secondary)
                                if item.durationIsEstimate {
                                    Text("Estimated: \(PlannerTimeFormat.duration(item.durationMinutes))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .swipeActions {
                            Button("Remove", role: .destructive) { remove(item.id) }
                        }
                    }
                }
            }
        }
    }

    private var timelineRows: [PreviewRow] {
        let existing = session.existingItems.compactMap { item -> PreviewRow? in
            guard let minute = item.startMinute else { return nil }
            return PreviewRow(id: item.id, title: item.title, minute: minute,
                              duration: item.durationMinutes, proposed: nil)
        }
        let proposed = (session.proposal?.items ?? []).compactMap { item -> PreviewRow? in
            guard let minute = item.startMinute else { return nil }
            return PreviewRow(id: item.id, title: item.title, minute: minute,
                              duration: item.durationMinutes, proposed: item)
        }
        return (existing + proposed).sorted { $0.minute < $1.minute }
    }

    private func timelineRow(title: String, minute: Int, duration: Int,
                             detail: String?, note: String, isExisting: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(isExisting ? PlannerTheme.separator : PlannerTheme.accent)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 5) {
                Text(timeRange(minute: minute, duration: duration))
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(title).font(.body.weight(.medium)).foregroundStyle(PlannerTheme.ink)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                if !note.isEmpty {
                    Text(note).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if !isExisting { Image(systemName: "pencil").foregroundStyle(.secondary) }
        }
        .padding(.vertical, 4)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func timeRange(minute: Int, duration: Int) -> String {
        guard let start = try? AIPlanRules.startDate(minute: minute, on: session.day, calendar: .current),
              let end = Calendar.current.date(byAdding: .minute, value: duration, to: start) else { return "Unavailable time" }
        return PlannerTimeFormat.range(from: start, to: end)
    }

    private func remove(_ id: UUID) {
        session.proposal?.items.removeAll { $0.id == id }
        session.errorMessage = nil
    }

    private struct PreviewRow: Identifiable {
        let id: UUID
        let title: String
        let minute: Int
        let duration: Int
        let proposed: AIPlanItem?
    }
}
