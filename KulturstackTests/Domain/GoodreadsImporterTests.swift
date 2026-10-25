import Foundation
import Testing
@testable import Kulturstack

// Fixture écrite d'après le format public de Goodreads (`My Books → Import and export`),
// **pas mesurée sur un vrai export de la founder** — elle a choisi d'avancer sans. Elle
// porte donc les pièges connus du format : ISBN emballés en `="..."` pour qu'Excel ne les
// mange pas, commentaires avec virgules, guillemets français et apostrophes, note à 0 pour
// « pas noté », et trois étagères différentes.
//
// L'ADR-009 dit « format à re-vérifier au démarrage de T3 ». Ce n'est pas fait.
struct GoodreadsImporterTests {
    private func entries() throws -> [ImportedEntry] {
        try GoodreadsImporter().entries(from: try Fixtures.data("goodreads-library-export", extension: "csv"))
    }

    @Test func readsEveryRowOfTheFile() throws {
        let lues = try entries()

        #expect(lues.count == 6)
        #expect(lues.allSatisfy { $0.kind == .book })
        #expect(lues.map(\.title).contains("Piranesi"))
    }

    // Le piège le plus courant du CSV : un commentaire qui contient une virgule. Mal lu, il
    // décale toutes les colonnes suivantes et la note atterrit dans l'éditeur.
    @Test func aReviewWithCommasDoesNotShiftTheColumns() throws {
        let piranesi = try #require(try entries().first { $0.title == "Piranesi" })

        #expect(piranesi.creators == ["Susanna Clarke"])
        #expect(piranesi.year == 2020)
        #expect(piranesi.logs.first?.note == "Lu d'une traite, un dimanche.")
        #expect(piranesi.pageCount == 245)
    }

    @Test func frenchQuotesAndApostrophesSurvive() throws {
        let étranger = try #require(try entries().first { $0.title == "L'Étranger" })

        let note = try #require(étranger.logs.first?.note)
        #expect(note.hasPrefix("« Aujourd'hui, maman est morte. »"))
        #expect(étranger.creators == ["Albert Camus"])
    }

    // T-17 : Goodreads note sur 5, Kulturstack sur 10. 4/5 → 8.
    @Test func ratingsAreDoubledFromFiveToTen() throws {
        let lues = try entries()

        #expect(try #require(lues.first { $0.title == "Piranesi" }).logs.first?.rating == 10)
        #expect(try #require(lues.first { $0.title == "L'Étranger" }).logs.first?.rating == 8)
        #expect(try #require(lues.first { $0.title == "Kafka sur le rivage" }).logs.first?.rating == 8)
    }

    // Une note à 0 chez Goodreads veut dire « pas noté », pas « zéro ». La convertir en 0
    // écrirait une note hors de 1…10 et ferait échouer la règle du modèle.
    @Test func zeroMeansUnratedNotZero() throws {
        let hunger = try #require(try entries().first { $0.title == "Hunger Games" })

        #expect(hunger.logs.first?.rating == nil)
    }

    // Les trois étagères de Goodreads disent le statut. « to-read » devient une envie, pas
    // un livre lu — sinon l'import remplirait le Journal de livres jamais ouverts.
    @Test func shelvesBecomeStatuses() throws {
        let lues = try entries()
        func statut(_ titre: String) throws -> LogStatus? {
            try #require(lues.first { $0.title == titre }).logs.first?.status
        }

        #expect(try statut("Piranesi") == .done)
        #expect(try statut("Hunger Games") == .wishlist)
        #expect(try statut("Normal People") == .inProgress)
    }

    // L'ISBN est la clé qui fait la dédup avec OpenLibrary : un livre déjà loggé dans l'app
    // ne doit pas revenir en double après l'import.
    @Test func theISBNBecomesTheKeyThatDeduplicates() throws {
        let kafka = try #require(try entries().first { $0.title == "Kafka sur le rivage" })

        #expect(kafka.externalKeys == ["isbn13:9781400079278"])
    }

    // Goodreads emballe ses ISBN en `="9781..."` pour qu'Excel ne les prenne pas pour des
    // nombres. Gardé tel quel, la clé ne correspondrait à rien.
    @Test func theExcelWrappingIsStripped() throws {
        let clés = try entries().flatMap(\.externalKeys)

        #expect(!clés.contains { $0.contains("=") || $0.contains("\"") })
    }

    @Test func aBookWithoutAnISBNIsStillImported() throws {
        let sansISBN = try #require(try entries().first { $0.title == "Un livre sans ISBN" })

        #expect(sansISBN.externalKeys.isEmpty)
        #expect(sansISBN.logs.first?.rating == 10)
    }

    // La colonne « Owned Copies » tombe pile sur la bibliothèque : un livre possédé chez
    // Goodreads arrive possédé ici.
    @Test func ownedCopiesBecomeTheLibrary() throws {
        let lues = try entries()
        func possédé(_ titre: String) throws -> Bool {
            try #require(lues.first { $0.title == titre }).owned
        }

        #expect(try possédé("Piranesi"))
        #expect(try possédé("Normal People"))
        #expect(try !possédé("Kafka sur le rivage"))
    }

    // « Original Publication Year » plutôt que « Year Published » : L'Étranger est de 1942,
    // pas de 1972 — 1972 c'est l'édition Folio qu'elle a eue en main.
    @Test func theYearIsTheWorksNotTheEditions() throws {
        let étranger = try #require(try entries().first { $0.title == "L'Étranger" })

        #expect(étranger.year == 1942)
    }

    @Test func readDatesBecomeLogDates() throws {
        let piranesi = try #require(try entries().first { $0.title == "Piranesi" })
        let jour = Calendar(identifier: .gregorian).dateComponents(
            in: TimeZone(identifier: "UTC")!, from: try #require(piranesi.logs.first?.date))

        #expect(jour.year == 2026)
        #expect(jour.month == 9)
        #expect(jour.day == 13)
    }

    // Un livre en cours ou en envie n'a pas de date de lecture : son log porte alors la date
    // d'ajout, pas aujourd'hui — sinon tout l'historique atterrirait le jour de l'import.
    @Test func aBookWithoutAReadDateFallsBackOnTheDateAdded() throws {
        let hunger = try #require(try entries().first { $0.title == "Hunger Games" })
        let jour = Calendar(identifier: .gregorian).dateComponents(
            in: TimeZone(identifier: "UTC")!, from: try #require(hunger.logs.first?.date))

        #expect(jour.year == 2026)
        #expect(jour.month == 9)
        #expect(jour.day == 30)
    }

    @Test func anEmptyFileIsNotAnError() throws {
        let entêteSeule = Data("Book Id,Title,Author,My Rating,Exclusive Shelf\n".utf8)

        #expect(try GoodreadsImporter().entries(from: entêteSeule).isEmpty)
    }

    @Test func aFileThatIsNotGoodreadsIsRefused() {
        let autre = Data("colonne,autre\n1,2\n".utf8)

        #expect(throws: ImportError.unreadable) { try GoodreadsImporter().entries(from: autre) }
    }
}

struct RatingScaleTests {
    // T-17, tel que la stratégie de test le spécifie depuis la T1.
    @Test(arguments: [(4.0, 8), (5.0, 10), (3.5, 7), (0.5, 1), (1.0, 2)])
    func fiveStarsBecomeTenPoints(étoiles: Double, attendu: Int) {
        #expect(RatingScale.fiveStars.toTen(étoiles) == attendu)
    }

    @Test(arguments: [(8.0, 8), (10.0, 10), (1.0, 1)])
    func tenPointsStayThemselves(note: Double, attendu: Int) {
        #expect(RatingScale.tenPoints.toTen(note) == attendu)
    }

    // Zéro veut dire « pas noté » sur les deux échelles, et une note hors bornes est écartée
    // plutôt que rabotée : le modèle n'accepte que 1…10.
    @Test(arguments: [0.0, -1.0, 6.0])
    func whatIsNotARatingBecomesNothing(valeur: Double) {
        #expect(RatingScale.fiveStars.toTen(valeur) == nil)
    }
}
