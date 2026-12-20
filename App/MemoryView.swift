import AskProto
import SwiftUI

/// La mémoire de Claude (outil memory) : les fichiers qu'il écrit sur l'iPhone, à lire, corriger ou effacer.
struct MemoryView: View {
    let store: MemoryStore
    @State private var files: [String] = []
    @State private var confirmErase = false

    var body: some View {
        List {
            Section {
                if files.isEmpty {
                    Text("Vide pour l'instant. Dis par exemple à Claude « retiens que… », ou écris toi-même une fiche.")
                        .foregroundStyle(.secondary)
                }
                ForEach(files, id: \.self) { name in
                    NavigationLink(name) { MemoryFileView(store: store, name: name) }
                }
                .onDelete { offsets in
                    offsets.map { files[$0] }.forEach(store.remove)
                    files = store.files()
                }
            } footer: {
                Text("Ces fichiers restent sur l'iPhone, mais Claude les lit à chaque question : ils partent donc chez "
                    + "Anthropic avec elle. N'y mets ni données de santé, ni mots de passe.")
            }
            Section {
                NavigationLink("Écrire une fiche sur moi") { MemoryFileView(store: store, name: "profil.md") }
                Button("Tout effacer", role: .destructive) { confirmErase = true }
                    .disabled(files.isEmpty)
            }
        }
        .navigationTitle("Mémoire de Claude")
        .onAppear { files = store.files() }
        .refreshable { files = store.files() }
        .confirmationDialog("Effacer toute la mémoire de Claude ?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Tout effacer", role: .destructive) {
                store.removeAll()
                files = store.files()
            }
        }
    }
}

struct MemoryFileView: View {
    let store: MemoryStore
    let name: String
    @State private var text = ""
    @State private var note: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading) {
            TextEditor(text: $text)
                .font(.body.monospaced())
                .textInputAutocapitalization(.sentences)
            if let note {
                Text(note).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding()
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Enregistrer") {
                if store.save(text, as: name) {
                    dismiss()
                } else {
                    note = "Impossible d'enregistrer (fichier trop gros : \(MemoryStore.maxFile) octets au plus)."
                }
            }
        }
        .onAppear { text = store.text(of: name) }
    }
}
