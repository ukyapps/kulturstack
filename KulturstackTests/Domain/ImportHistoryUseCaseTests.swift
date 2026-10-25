import Foundation
import SwiftData
import Testing
@testable import Kulturstack

@MainActor
struct ImportHistoryUseCaseTests {
    private func atelier() throws -> (ImportHistoryUseCase, SwiftDataMediaRepository, ModelContainer) {
        let container = try ModelContainerFactory.inMemory()
        let media = SwiftDataMediaRepository(context: container.mainContext)
        return (ImportHistoryUseCase(media: media), media, container)
    }

    private func goodreads() throws -> [ImportedEntry] {
        try GoodreadsImporter().entries(from: try Fixtures.data("goodreads-library-export", extension: "csv"))
    }

    @Test func writesTheWholeFileIntoAnEmptyBase() throws {
        let (useCase, media, container) = try atelier()

        let bilan = try useCase.write(try goodreads())

        #expect(bilan.itemsAdded == 6)
        #expect(bilan.itemsMerged == 0)
        #expect(try media.allItems().count == 6)
        #expect(bilan.logsAdded == 6)
        withExtendedLifetime(container) {}
    }

    // Deux fois le même fichier n'ajoute rien : les logs importés n'ont pas d'identifiant,
    // c'est le couple jour + statut qui dit « c'est déjà le même ».
    @Test func importingTwiceAddsNothingTheSecondTime() throws {
        let (useCase, media, container) = try atelier()
        try useCase.write(try goodreads())

        let bilan = try useCase.write(try goodreads())

        #expect(bilan.itemsAdded == 0)
        #expect(bilan.logsAdded == 0)
        #expect(bilan.logsAlreadyThere == 6)
        #expect(try media.allItems().count == 6)
        withExtendedLifetime(container) {}
    }

    // Un livre déjà cherché dans l'app porte sa clé ISBN : l'import doit le reconnaître et
    // lui ajouter son log, pas créer un deuxième « Kafka sur le rivage ».
    @Test func aBookAlreadyInTheAppIsMergedByItsISBN() throws {
        let (useCase, media, container) = try atelier()
        let déjàLà = MediaItem(kind: .book, title: "Kafka sur le rivage", year: 2002)
        try media.add(déjàLà, refs: [ExternalRef(provider: "isbn13", value: "9781400079278")])

        let bilan = try useCase.write(try goodreads())

        #expect(try media.allItems().count == 6)
        #expect(bilan.itemsMerged == 1)
        #expect(déjàLà.logs.count == 1)
        #expect(déjàLà.logs.first?.rating == 8)
        withExtendedLifetime(container) {}
    }

    // Sans ISBN, c'est le titre qui dédoublonne — accents et casse ignorés.
    @Test func aBookWithoutAnISBNIsMatchedOnItsTitle() throws {
        let (useCase, media, container) = try atelier()
        let déjàLà = MediaItem(kind: .book, title: "un livre sans isbn", year: 2019)
        try media.add(déjàLà, refs: [])

        let bilan = try useCase.write(try goodreads())

        #expect(try media.allItems().count == 6)
        #expect(bilan.itemsMerged == 1)
        withExtendedLifetime(container) {}
    }

    // « to-read » arrive en Envie : l'import ne doit pas remplir le Journal de livres jamais
    // ouverts.
    @Test func wishesArriveAsWishesNotAsReadBooks() throws {
        let (useCase, media, container) = try atelier()

        try useCase.write(try goodreads())

        let hunger = try #require(try media.allItems().first { $0.title == "Hunger Games" })
        #expect(hunger.logs.map(\.status) == [.wishlist])
        withExtendedLifetime(container) {}
    }

    @Test func ownedBooksLandInTheLibrary() throws {
        let (useCase, media, container) = try atelier()

        let bilan = try useCase.write(try goodreads())

        let possédés = try media.ownedItems().map(\.title).sorted()
        #expect(possédés == ["L'Étranger", "Normal People", "Piranesi", "Un livre sans ISBN"])
        #expect(bilan.ownedAdded == 4)
        withExtendedLifetime(container) {}
    }

    @Test func pageCountsSurviveSoTheSheetIsNotEmpty() throws {
        let (useCase, media, container) = try atelier()

        try useCase.write(try goodreads())

        let piranesi = try #require(try media.allItems().first { $0.title == "Piranesi" })
        #expect((piranesi.details as? BookDetails)?.pageCount == 245)
        withExtendedLifetime(container) {}
    }

    // Un statut que le type n'accepte pas est écarté plutôt qu'écrit : la règle du modèle
    // vaut aussi pour ce qui vient d'un fichier extérieur.
    @Test func aStatusTheKindRefusesIsSkipped() throws {
        let (useCase, media, container) = try atelier()
        let concert = ImportedEntry(kind: .concert, title: "Un concert", year: 2024,
                                    logs: [ImportedLog(date: .now, status: .inProgress)])

        let bilan = try useCase.write([concert])

        #expect(bilan.itemsAdded == 1)
        #expect(bilan.logsAdded == 0)
        #expect(try media.allItems().first?.logs.isEmpty == true)
        withExtendedLifetime(container) {}
    }

    @Test func anEmptyFileWritesNothing() throws {
        let (useCase, media, container) = try atelier()

        let bilan = try useCase.write([])

        #expect(bilan == ImportHistoryUseCase.Result())
        #expect(try media.allItems().isEmpty)
        withExtendedLifetime(container) {}
    }
}
