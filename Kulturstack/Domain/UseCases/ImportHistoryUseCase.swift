import Foundation

// Écrit en base ce qu'un lecteur de fichier a compris. Un seul endroit pour tout le monde :
// Goodreads aujourd'hui, Trakt et Letterboxd ensuite.
//
// Comme la restauration, il **fusionne et n'écrase jamais** — et comme elle, il peut tourner
// deux fois sans rien doubler.
@MainActor
struct ImportHistoryUseCase {
    let media: any MediaRepository

    struct Result: Equatable {
        var itemsAdded = 0
        var itemsMerged = 0
        var logsAdded = 0
        var logsAlreadyThere = 0
        var ownedAdded = 0
    }

    @discardableResult
    func write(_ entries: [ImportedEntry]) throws -> Result {
        var result = Result()
        for entry in entries {
            let item = try existing(entry) ?? create(entry, into: &result)
            try write(entry, into: item, result: &result)
        }
        try media.save()
        return result
    }

    // Par la clé externe quand il y en a une — c'est elle qui fait la dédup avec ce qui a
    // déjà été cherché dans l'app (ADR-004). Sinon par titre, type et année : un livre sans
    // ISBN existe, et le réimporter deux fois ne doit pas le doubler.
    private func existing(_ entry: ImportedEntry) throws -> MediaItem? {
        if !entry.externalKeys.isEmpty,
           let trouvé = try media.findItem(withAnyKey: entry.externalKeys) { return trouvé }
        let titre = Self.normalized(entry.title)
        return try media.allItems().first {
            $0.kind == entry.kind && Self.normalized($0.title) == titre && $0.year == entry.year
        }
    }

    private func create(_ entry: ImportedEntry, into result: inout Result) -> MediaItem {
        result.itemsAdded += 1
        return MediaItem(kind: entry.kind, title: entry.title, year: entry.year, creators: entry.creators)
    }

    private func write(_ entry: ImportedEntry, into item: MediaItem, result: inout Result) throws {
        let neuf = item.modelContext == nil
        if !neuf { result.itemsMerged += 1 }
        let refs = entry.externalKeys.compactMap(Self.ref(from:))
        if neuf {
            if let pages = entry.pageCount { try? item.setDetails(BookDetails(pageCount: pages)) }
            try media.add(item, refs: refs)
        } else {
            let connues = Set(item.externalRefs.map(\.key))
            let manquantes = refs.filter { !connues.contains($0.key) }
            if !manquantes.isEmpty { try media.add(manquantes, to: item) }
        }

        // Les logs importés n'ont pas d'identifiant : deux logs du même jour et du même
        // statut sur la même œuvre sont le même log. Sans cette règle, réimporter le fichier
        // doublerait tout l'historique.
        var neufs: [LogEntry] = []
        for log in entry.logs {
            guard item.kind.allowedStatuses.contains(log.status) else { continue }
            if Self.alreadyThere(log, in: item) || neufs.contains(where: { Self.sameDay($0.date, log.date) && $0.status == log.status }) {
                result.logsAlreadyThere += 1
                continue
            }
            neufs.append(try LogEntry.make(item: item, status: log.status, date: log.date,
                                           rating: log.rating, note: log.note, source: "import"))
        }
        if !neufs.isEmpty {
            try media.add(neufs)
            result.logsAdded += neufs.count
        }

        if entry.owned, item.kind.canBeOwned, !item.isOwned {
            try media.add(try OwnedCopy.make(item: item))
            result.ownedAdded += 1
        }
    }

    private static func alreadyThere(_ log: ImportedLog, in item: MediaItem) -> Bool {
        item.logs.contains { $0.episode == nil && $0.status == log.status && sameDay($0.date, log.date) }
    }

    private static func sameDay(_ a: Date, _ b: Date) -> Bool {
        Calendar.current.isDate(a, inSameDayAs: b)
    }

    // Accents et casse ignorés : « L'Étranger » et « l'etranger » sont le même livre.
    private static func normalized(_ title: String) -> String {
        title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func ref(from key: String) -> ExternalRef? {
        guard let separator = key.firstIndex(of: ":") else { return nil }
        let provider = String(key[..<separator])
        let value = String(key[key.index(after: separator)...])
        guard !provider.isEmpty, !value.isEmpty else { return nil }
        return ExternalRef(provider: provider, value: value)
    }
}
