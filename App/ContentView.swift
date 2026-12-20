import AskProto
import SwiftUI

struct ContentView: View {
    @StateObject private var host = WatchHost()
    @StateObject private var echo = EchoModel()
    @AppStorage("model") private var model = Claude.defaultModel
    @AppStorage("answerTokens") private var maxTokens = Claude.defaultMaxTokens
    @AppStorage("memory") private var memoryOn = true
    @AppStorage("keepRecordings") private var keepRecordings = false
    @State private var keyField = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("1. Nothing X connecté à la montre.")
                    Text("2. Touche « Activer l'écoute » (pastille orange : le micro reste ouvert).")
                    Text("3. Sur la montre : Apps, Ask Claude. Appuie sur la couronne, pose ta question, réappuie.")
                    Button(host.active ? "Arrêter l'écoute" : "Activer l'écoute") {
                        host.active ? host.stop() : host.start()
                    }
                    .disabled(echo.running)
                    if let w = host.watch {
                        Label(w, systemImage: "applewatch.radiowaves.left.and.right")
                    }
                } header: {
                    Text("Ask Claude")
                }
                Section {
                    Label(host.hasKey ? "Clé API enregistrée" : "Aucune clé API",
                          systemImage: host.hasKey ? "key.fill" : "key.slash")
                    SecureField(host.hasKey ? "Nouvelle clé (remplace l'ancienne)" : "Colle ta clé API ici", text: $keyField)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    HStack {
                        Button("Enregistrer la clé") {
                            host.saveKey(keyField)
                            keyField = ""
                        }
                        .disabled(keyField.isEmpty)
                        Spacer()
                        if host.hasKey {
                            Button("Effacer", role: .destructive) { host.saveKey("") }
                                .buttonStyle(.borderless)
                        }
                    }
                    Picker("Modèle", selection: $model) {
                        ForEach(Claude.models, id: \.self) { Text($0).tag($0) }
                    }
                    Stepper("Longueur max : \(maxTokens) jetons", value: $maxTokens, in: 256...2048, step: 256)
                    Toggle("Mémoire", isOn: $memoryOn)
                    NavigationLink("Voir la mémoire de Claude") { MemoryView(store: WatchHost.memory) }
                    Toggle("Garder les enregistrements", isOn: $keepRecordings)
                } header: {
                    Text("Claude")
                } footer: {
                    Text("La clé reste dans le trousseau de l'iPhone ; elle n'est jamais affichée. Avec la mémoire, Claude "
                        + "retient ce qu'il apprend sur toi (1 à 3 s de plus par question). La montre affiche 16 pages au plus.")
                }
                Section("Journal") {
                    ForEach(Array(host.lines.enumerated().reversed()), id: \.offset) { _, line in
                        Text(line).font(.footnote.monospaced())
                    }
                }
                if !host.recordings.isEmpty {
                    Section("Enregistrements") {
                        ForEach(host.recordings, id: \.self) { url in
                            HStack {
                                Button {
                                    host.play(url)
                                } label: {
                                    Label(url.lastPathComponent, systemImage: "play.circle").font(.footnote)
                                }
                                Spacer()
                                ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                                    .buttonStyle(.borderless)
                            }
                        }
                        .onDelete { offsets in offsets.map { host.recordings[$0] }.forEach(host.delete) }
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
