import CryptoKit
import Foundation

struct PlannerRoutineSummary: Codable, Equatable, Sendable {
    struct Pattern: Codable, Equatable, Sendable {
        let title: String
        let dayType: DayType
        let plannedDays: Int
        let sampledDays: Int
        let daysSinceLastPlanned: Int
        let typicalStartMinute: Int?
        let typicalDurationMinutes: Int?
    }

    enum DayType: String, Codable, Hashable, Sendable {
        case weekday, weekend
    }

    private struct Sample: Encodable {
        let dayType: DayType
        let daysAgo: Int
        let blocks: [Block]
    }

    private struct Block: Encodable {
        let title: String
        let startMinute: Int?
        let durationMinutes: Int?
    }

    private struct Routine: Hashable {
        let title: String
        let dayType: DayType
    }

    private struct Cache: Codable {
        let fingerprint: Data
        let summary: PlannerRoutineSummary
    }

    private static let cacheKey = "PlannerRoutineSummary.v1"
    private static let dayLimit = 14
    private static let patternLimit = 8
    let patterns: [Pattern]

    static var isEnabled: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["DAY_PLANNER_ENABLE_ROUTINE_SUMMARY"] != "0"
        #else
        true
        #endif
    }

    @MainActor
    static func current(
        in store: PlannerStore, now: Date, calendar: Calendar = .current, defaults: UserDefaults = .standard
    ) throws -> Self? {
        guard isEnabled else { return nil }
        let today = calendar.startOfDay(for: now)
        let days = try store.recentPlannedDays(before: today, limit: dayLimit, calendar: calendar)
        let samples = days.compactMap { items -> Sample? in
            guard let date = items.first?.day else { return nil }
            let day = calendar.startOfDay(for: date)
            let blocks = items.compactMap { item -> Block? in
                let title = item.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                guard !title.isEmpty, title.utf16.count <= 200 else { return nil }
                let startMinute = item.scheduledStart.map {
                    calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0)
                }
                let duration = startMinute == nil ? nil : item.durationMinutes
                return Block(title: title, startMinute: startMinute, durationMinutes: duration)
            }.sorted {
                let left = $0.startMinute ?? Int.max
                let right = $1.startMinute ?? Int.max
                if left != right { return left < right }
                if $0.title != $1.title { return $0.title < $1.title }
                return ($0.durationMinutes ?? 0) < ($1.durationMinutes ?? 0)
            }
            return Sample(dayType: calendar.isDateInWeekend(day) ? .weekend : .weekday,
                          daysAgo: calendar.dateComponents([.day], from: day, to: today).day ?? 0, blocks: blocks)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let fingerprint = Data(SHA256.hash(data: try encoder.encode(samples)))
        #if DEBUG
        let canCache = !ProcessInfo.processInfo.arguments.contains("-ui-testing")
        #else
        let canCache = true
        #endif
        if canCache, let data = defaults.data(forKey: cacheKey),
           let cached = try? JSONDecoder().decode(Cache.self, from: data), cached.fingerprint == fingerprint {
            return cached.summary.patterns.isEmpty ? nil : cached.summary
        }

        let summary = summarize(samples)
        if canCache, let data = try? encoder.encode(Cache(fingerprint: fingerprint, summary: summary)) {
            defaults.set(data, forKey: cacheKey)
        }
        return summary.patterns.isEmpty ? nil : summary
    }

    private static func summarize(_ samples: [Sample]) -> Self {
        var counts: [DayType: Int] = [:]
        var occurrences: [Routine: [(block: Block, daysAgo: Int)]] = [:]
        for sample in samples {
            counts[sample.dayType, default: 0] += 1
            var seen: Set<Routine> = []
            for block in sample.blocks {
                let routine = Routine(title: block.title.lowercased(), dayType: sample.dayType)
                if seen.insert(routine).inserted {
                    occurrences[routine, default: []].append((block, sample.daysAgo))
                }
            }
        }
        let patterns = occurrences.compactMap { routine, entries -> Pattern? in
            guard entries.count >= 2, let latest = entries.first, let sampledDays = counts[routine.dayType] else {
                return nil
            }
            return Pattern(title: latest.block.title, dayType: routine.dayType, plannedDays: entries.count,
                           sampledDays: sampledDays, daysSinceLastPlanned: latest.daysAgo,
                           typicalStartMinute: median(entries.compactMap { $0.block.startMinute }),
                           typicalDurationMinutes: median(entries.compactMap { $0.block.durationMinutes }))
        }.sorted {
            if $0.plannedDays != $1.plannedDays { return $0.plannedDays > $1.plannedDays }
            if $0.daysSinceLastPlanned != $1.daysSinceLastPlanned {
                return $0.daysSinceLastPlanned < $1.daysSinceLastPlanned
            }
            return $0.title < $1.title
        }
        return Self(patterns: Array(patterns.prefix(patternLimit)))
    }

    private static func median(_ values: [Int]) -> Int? {
        guard values.count >= 2 else { return nil }
        let sorted = values.sorted()
        return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    }
}
