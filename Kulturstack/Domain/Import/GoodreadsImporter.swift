import Foundation

// Lit le CSV que Goodreads produit dans « My Books → Import and export ».
//
// **Écrit d'après le format public, pas mesuré sur un vrai export** — décision de la founder
// du 25/10, prise en connaissance du risque. L'ADR-009 dit « format à re-vérifier au
// démarrage de T3 » ; ce n'est pas fait. Ce lecteur est donc tolérant par construction : il
// ignore les colonnes qu'il ne connaît pas, et une ligne illisible est sautée, pas fatale.
struct GoodreadsImporter: HistoryImporter {
    let id = "goodreads"

    func entries(from data: Data) throws -> [ImportedEntry] {
        guard let texte = String(data: data, encoding: .utf8) else { throw ImportError.unreadable }
        let lignes = CSVReader.rows(from: texte)
        // Sans ces deux colonnes, ce n'est pas un export Goodreads : mieux vaut le refuser
        // que d'importer des lignes vides.
        guard texte.contains("Exclusive Shelf"), texte.contains("Title") else { throw ImportError.unreadable }
        return lignes.compactMap(Self.entry(from:))
    }

    private static func entry(from row: [String: String]) -> ImportedEntry? {
        guard let titre = row["Title"]?.trimmingCharacters(in: .whitespaces), !titre.isEmpty else { return nil }
        var entry = ImportedEntry(kind: .book, title: titre)
        entry.creators = [row["Author"]].compactMap { $0 }.filter { !$0.isEmpty }
        // L'année de l'œuvre, pas celle de l'édition qu'elle a eue en main : L'Étranger est
        // de 1942, même dans un Folio de 1972.
        entry.year = int(row["Original Publication Year"]) ?? int(row["Year Published"])
        entry.pageCount = int(row["Number of Pages"])
        if let isbn = isbn13(row["ISBN13"]) {
            entry.externalKeys = [ExternalRef.key(provider: "isbn13", value: isbn)]
        }
        entry.owned = (int(row["Owned Copies"]) ?? 0) > 0

        let statut = status(row["Exclusive Shelf"])
        if let date = date(row["Date Read"]) ?? date(row["Date Added"]) {
            entry.logs = [ImportedLog(date: date, status: statut,
                                      rating: RatingScale.fiveStars.toTen(double(row["My Rating"]) ?? 0),
                                      note: note(row["My Review"]))]
        }
        return entry
    }

    // Les trois étagères exclusives de Goodreads. Une étagère inconnue devient « lu » : c'est
    // le cas de loin le plus fréquent dans un export.
    private static func status(_ raw: String?) -> LogStatus {
        switch raw?.trimmingCharacters(in: .whitespaces) {
        case "to-read": .wishlist
        case "currently-reading": .inProgress
        default: .done
        }
    }

    // Goodreads emballe ses ISBN en `="9781..."` pour qu'un tableur ne les prenne pas pour
    // des nombres. Gardée telle quelle, la clé ne correspondrait à rien chez OpenLibrary.
    private static func isbn13(_ raw: String?) -> String? {
        let nettoyé = (raw ?? "").filter(\.isNumber)
        return nettoyé.count == 13 ? nettoyé : nil
    }

    private static func note(_ raw: String?) -> String? {
        let texte = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return texte.isEmpty ? nil : texte
    }

    private static func int(_ raw: String?) -> Int? { Int((raw ?? "").filter(\.isNumber)) }

    private static func double(_ raw: String?) -> Double? { Double((raw ?? "").replacingOccurrences(of: ",", with: ".")) }

    // Goodreads écrit « 2026/09/13 ». Lu en UTC pour que la date ne glisse pas d'un jour
    // selon le fuseau de qui importe.
    private static func date(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let morceaux = raw.split(separator: "/").compactMap { Int($0) }
        guard morceaux.count == 3 else { return nil }
        var composants = DateComponents()
        composants.year = morceaux[0]
        composants.month = morceaux[1]
        composants.day = morceaux[2]
        composants.hour = 12
        var calendrier = Calendar(identifier: .gregorian)
        calendrier.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendrier.date(from: composants)
    }
}
