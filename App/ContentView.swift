import SwiftUI

struct ContentView: View {
    @StateObject private var host = WatchHost()
    @StateObject private var echo = EchoModel()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("1. Nothing X connecté à la montre.")
                    Text("2. Touche « Activer l'écoute » (pastille orange : le micro reste ouvert).")
                    Text("3. Sur la montre : Apps, Ask Claude. Appuie sur la couronne, parle, réappuie.")
                    Button(host.active ? "Arrêter l'écoute" : "Activer l'écoute") {
                        host.active ? host.stop() : host.start()
                    }
                    .disabled(echo.running)
                    if let w = host.watch {
                        Label(w, systemImage: "applewatch.radiowaves.left.and.right")
                    }
                } header: {
                    Text("Phase 5 : écoute")
                }
                Section("Enregistrements") {
                    if host.recordings.isEmpty {
                        Text("Aucun pour l'instant.").foregroundStyle(.secondary)
                    }
                    ForEach(host.recordings, id: \.self) { url in
                        HStack {
                            Button {
                                host.play(url)
                            } label: {
                                Label(url.lastPathComponent, systemImage: "play.circle")
                                    .font(.footnote)
                            }
                            Spacer()
                            ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                                .buttonStyle(.borderless)
                        }
                    }
                    .onDelete { offsets in offsets.map { host.recordings[$0] }.forEach(host.delete) }
                }
                Section("Journal") {
                    ForEach(Array(host.lines.enumerated().reversed()), id: \.offset) { _, line in
                        Text(line).font(.footnote.monospaced())
                    }
                }
                Section {
                    Button(echo.running ? "Écho en cours…" : "Lancer l'écho") { echo.start() }
                        .disabled(echo.running || host.active)
                    if let r = echo.result {
                        Text(r).font(.headline)
                    }
                    ForEach(Array(echo.lines.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.footnote.monospaced())
                    }
                } header: {
                    Text("Diagnostic : écho (phase 4)")
                }
            }
            .navigationTitle("Ask Claude")
            .refreshable { host.refresh() }
        }
    }
}
