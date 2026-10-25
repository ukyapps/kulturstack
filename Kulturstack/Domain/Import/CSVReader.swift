import Foundation

// Un lecteur CSV qui respecte les guillemets, parce que les commentaires de lecture en sont
// pleins : une virgule dans « Lu d'une traite, un dimanche » décalerait toutes les colonnes
// suivantes et la note atterrirait dans l'éditeur.
enum CSVReader {
    // Rend chaque ligne comme un dictionnaire colonne → valeur. Les colonnes inconnues sont
    // gardées : un fichier qui gagne une colonne ne casse rien.
    static func rows(from text: String) -> [[String: String]] {
        var lignes = records(in: text)
        guard !lignes.isEmpty else { return [] }
        let entête = lignes.removeFirst()
        return lignes.compactMap { champs in
            guard champs.contains(where: { !$0.isEmpty }) else { return nil }
            var ligne: [String: String] = [:]
            for (index, colonne) in entête.enumerated() where index < champs.count {
                ligne[colonne] = champs[index]
            }
            return ligne
        }
    }

    // Découpe en respectant RFC 4180 : guillemets, guillemets doublés à l'intérieur, et
    // retours à la ligne au milieu d'un champ.
    private static func records(in text: String) -> [[String]] {
        var records: [[String]] = []
        var champs: [String] = []
        var champ = ""
        var entreGuillemets = false
        var index = text.startIndex

        func finirChamp() {
            champs.append(champ.trimmingCharacters(in: .whitespaces))
            champ = ""
        }
        func finirLigne() {
            finirChamp()
            records.append(champs)
            champs = []
        }

        while index < text.endIndex {
            let caractère = text[index]
            if entreGuillemets {
                if caractère == "\"" {
                    let suivant = text.index(after: index)
                    if suivant < text.endIndex, text[suivant] == "\"" {
                        champ.append("\"")
                        index = suivant
                    } else {
                        entreGuillemets = false
                    }
                } else {
                    champ.append(caractère)
                }
            } else {
                switch caractère {
                case "\"": entreGuillemets = true
                case ",": finirChamp()
                case "\n": finirLigne()
                case "\r": break
                default: champ.append(caractère)
                }
            }
            index = text.index(after: index)
        }
        if !champ.isEmpty || !champs.isEmpty { finirLigne() }
        return records
    }
}
