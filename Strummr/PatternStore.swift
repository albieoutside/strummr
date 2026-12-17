//
//  PatternStore.swift
//  Strummr
//
//  Your custom strumming patterns, saved to Application Support/Strummr/patterns.json.
//

import Foundation
import Observation

@MainActor
@Observable
final class PatternStore {
    private(set) var custom: [StrumPattern] = []

    @ObservationIgnored private let fileURL: URL

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL()
        load()
    }

    static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Strummr", isDirectory: true)
            .appendingPathComponent("patterns.json")
    }

    /// Built-in presets first, then yours.
    var all: [StrumPattern] { StrumPattern.presets + custom }

    func pattern(named name: String) -> StrumPattern? {
        all.first { $0.name == name }
    }

    /// Adds a new pattern or updates an existing one (matched by id).
    /// Names are kept unique so songs can refer to a pattern by name.
    @discardableResult
    func save(_ pattern: StrumPattern) -> StrumPattern {
        var saved = pattern
        saved.isBuiltIn = false
        let trimmed = saved.name.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.name = uniqueName(trimmed.isEmpty ? "My Pattern" : trimmed, excluding: saved.id)
        if let index = custom.firstIndex(where: { $0.id == saved.id }) {
            custom[index] = saved
        } else {
            custom.append(saved)
        }
        persist()
        return saved
    }

    /// Saves patterns that came with an imported chord sheet. Returns each one's name in
    /// the store (a name already used by a different pattern gets a number added).
    /// Importing the same song twice reuses the patterns instead of adding copies.
    @discardableResult
    func adopt(_ imported: [StrumPattern]) -> [String: String] {
        var names: [String: String] = [:]
        for pattern in imported {
            if let same = all.first(where: {
                $0.name == pattern.name && $0.steps == pattern.steps && $0.stepsPerQuarter == pattern.stepsPerQuarter
            }) {
                names[pattern.name] = same.name
                continue
            }
            let saved = save(StrumPattern(name: pattern.name, steps: pattern.steps,
                                          stepsPerQuarter: pattern.stepsPerQuarter))
            names[pattern.name] = saved.name
        }
        return names
    }

    func delete(_ pattern: StrumPattern) {
        custom.removeAll { $0.id == pattern.id }
        persist()
    }

    /// "My Pattern", "My Pattern 2", … skipping names already used (by presets too).
    func uniqueName(_ base: String, excluding id: UUID? = nil) -> String {
        let taken = Set(all.filter { $0.id != id }.map(\.name))
        guard taken.contains(base) else { return base }
        var number = 2
        while taken.contains("\(base) \(number)") { number += 1 }
        return "\(base) \(number)"
    }

    // MARK: - Files

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([StrumPattern].self, from: data) else { return }
        custom = decoded
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(custom).write(to: fileURL, options: .atomic)
        } catch {
            print("Strummr: couldn’t save strumming patterns: \(error)")
        }
    }
}
