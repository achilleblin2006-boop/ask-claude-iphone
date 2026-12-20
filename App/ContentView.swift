import SwiftUI

struct ContentView: View {
    @StateObject private var echo = EchoModel()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("1. Nothing X connecté à la montre.")
                    Text("2. Touche « Lancer l'écho ».")
                    Text("3. Sur la montre : Apps, puis Ask Claude.")
                } header: {
                    Text("Phase 4 : écho")
                }
                Section {
                    Button(echo.running ? "Écho en cours…" : "Lancer l'écho") { echo.start() }
                        .disabled(echo.running)
                    if let r = echo.result {
                        Text(r).font(.headline)
                    }
                }
                Section("Journal") {
                    ForEach(Array(echo.lines.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.footnote.monospaced())
                    }
                }
            }
            .navigationTitle("Ask Claude")
        }
    }
}
