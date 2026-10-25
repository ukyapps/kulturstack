import Foundation

// Ce qu'un fichier extérieur sait dire d'une œuvre, avant toute écriture en base. Les
// lecteurs (Goodreads, Trakt, Letterboxd) produisent ça ; l'écriture et la dédup se font
// ailleurs, une seule fois, pour tout le monde.
struct ImportedEntry: Equatable {
    let kind: MediaKind
    let title: String
    var creators: [String] = []
    var year: Int?
    var externalKeys: [String] = []
    var pageCount: Int?
    // « Owned Copies » chez Goodreads : ça tombe pile sur la bibliothèque (ADR-010).
    var owned = false
    var logs: [ImportedLog] = []
}

struct ImportedLog: Equatable {
    let date: Date
    let status: LogStatus
    var rating: Int?
    var note: String?
}

// Les sources ne notent pas sur la même échelle (T-17, posé en T1) : Trakt sur 10,
// Goodreads et Letterboxd sur 5.
enum RatingScale {
    case fiveStars
    case tenPoints

    func toTen(_ value: Double) -> Int? {
        let surDix = self == .fiveStars ? value * 2 : value
        let arrondi = Int(surDix.rounded())
        // Zéro veut dire « pas noté » partout, pas « la pire note ». Et une valeur hors
        // bornes est écartée plutôt que rabotée : le modèle n'accepte que 1…10.
        guard arrondi >= 1, arrondi <= 10 else { return nil }
        return arrondi
    }
}

protocol HistoryImporter {
    var id: String { get }
    func entries(from data: Data) throws -> [ImportedEntry]
}
