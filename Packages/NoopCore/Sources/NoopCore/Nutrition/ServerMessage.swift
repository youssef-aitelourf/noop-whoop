/// The server answers in French: its API is public and stays as it is. Known messages are shown in the
/// app's language, unknown ones as received.
enum ServerMessage {
    static func localized(_ message: String) -> String {
        guard AppLanguage.current != .french else { return message }
        return switch message {
        case "Connexion requise.": coreText("Connexion requise.")
        case "Session expirée. Reconnecte-toi.": coreText("Session expirée. Reconnecte-toi.")
        case "E-mail ou mot de passe incorrect.": coreText("E-mail ou mot de passe incorrect.")
        case "Trop d'essais. Attends quelques minutes.": coreText("Trop d'essais. Attends quelques minutes.")
        case "Demande invalide.": coreText("Demande invalide.")
        case "Envoi trop volumineux.": coreText("Envoi trop volumineux.")
        case "Fichier abîmé pendant l'envoi.": coreText("Fichier abîmé pendant l'envoi.")
        case "Fichier vide.": coreText("Fichier vide.")
        case "Plus assez de place sur le serveur.": coreText("Plus assez de place sur le serveur.")
        case "Enregistrement illisible. Réessaie.": coreText("Enregistrement illisible. Réessaie.")
        case "Enregistrement vide. Réessaie.": coreText("Enregistrement vide. Réessaie.")
        case "Un objectif commence aujourd'hui.": coreText("Un objectif commence aujourd'hui.")
        case "Profil à compléter.": coreText("Profil à compléter.")
        case "Vérifie ta date de naissance.": coreText("Vérifie ta date de naissance.")
        case "Date impossible.": coreText("Date impossible.")
        case "Heure impossible.": coreText("Heure impossible.")
        case "Aliment introuvable.": coreText("Aliment introuvable.")
        case "Repas introuvable.": coreText("Repas introuvable.")
        case "Produit inconnu.": coreText("Produit inconnu.")
        case "Les macros dépassent 100 g pour 100 g. Vérifie les valeurs.":
            coreText("Les macros dépassent 100 g pour 100 g. Vérifie les valeurs.")
        case "Une portion a besoin d'un nom et d'un poids.": coreText("Une portion a besoin d'un nom et d'un poids.")
        case "Tu as atteint la limite de produits ajoutés.": coreText("Tu as atteint la limite de produits ajoutés.")
        case "La saisie en phrase n'est pas activée sur ton serveur. Cherche l'aliment dans la base.":
            coreText("La saisie en phrase n'est pas activée sur ton serveur. Cherche l'aliment dans la base.")
        case "Limite de phrases atteinte pour aujourd'hui. Cherche l'aliment dans la base.":
            coreText("Limite de phrases atteinte pour aujourd'hui. Cherche l'aliment dans la base.")
        case "Le modèle ne répond pas. Réessaie, ou cherche l'aliment dans la base.":
            coreText("Le modèle ne répond pas. Réessaie, ou cherche l'aliment dans la base.")
        case "Date de copie dans le futur. Vérifie l'heure de ton iPhone.":
            coreText("Date de copie dans le futur. Vérifie l'heure de ton iPhone.")
        case "Le serveur a une copie plus récente.": coreText("Le serveur a une copie plus récente.")
        case "Aucune copie.": coreText("Aucune copie.")
        case "Ce modèle n'est pas proposé par ton serveur. Choisis-en un dans la liste.":
            coreText("Ce modèle n'est pas proposé par ton serveur. Choisis-en un dans la liste.")
        case "Le coach n'est pas activé sur ton serveur.":
            coreText("Le coach n'est pas activé sur ton serveur.")
        case "Limite de messages au coach atteinte pour aujourd'hui. Reviens demain.":
            coreText("Limite de messages au coach atteinte pour aujourd'hui. Reviens demain.")
        case "Le modèle ne répond pas. Réessaie, ou choisis un autre modèle.":
            coreText("Le modèle ne répond pas. Réessaie, ou choisis un autre modèle.")
        case "Rapide et économique":
            coreText("Rapide et économique")
        case "Plus fin, plus cher":
            coreText("Plus fin, plus cher")
        case "Le moins cher":
            coreText("Le moins cher")
        case "Équilibré": coreText("Équilibré")
        default: period(message) ?? message
        }
    }

    /// The only message with a number in it.
    private static func period(_ message: String) -> String? {
        guard let match = message.wholeMatch(of: /Choisis une période de 1 à (\d+) jours\./),
              let days = Int(match.output.1) else { return nil }
        return coreText("Choisis une période de 1 à \(days) jours.")
    }
}
