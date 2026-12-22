import SwiftUI

struct StrapSettingsView: View {
    var body: some View {
        SettingsPage("Bracelet") {
            SettingsNote("Connexion directe à ta WHOOP 4.0 en Bluetooth, sans abonnement.")
            StrapConnectionCard()
        }
    }
}
