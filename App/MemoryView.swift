import AskProto
import SwiftUI

/// La mémoire de Claude (outil memory) : les fichiers qu'il écrit sur l'iPhone, à lire, corriger, compléter ou effacer.
struct MemoryView: View {
    let store: MemoryStore
    @State private var files: [String] = []
    @State private var confirmErase = false

    var body: some View {
        List {
            Section {
                if files.isEmpty {
                    Text("Vide pour l'instant. Dis par exemple à Claude « retiens que… », ou écris toi-même un fichier.")
                        .foregroundStyle(.secondary)
                }
                ForEach(files, id: \.self) { name in
                    NavigationLink {
                        MemoryFileView(store: store, name: name)
                    } label: {
                        LabeledContent(name, value: size(name))
                    }
                }
                .onDelete { offsets in
                    offsets.map { files[$0] }.forEach(store.remove)
                    files = store.files()
                }
            } footer: {
                Text("Range tes infos par sujet (profil, physique, maths…) : Claude voit la liste et n'ouvre que les "
                    + "fichiers utiles à la question, ce qui reste rapide. Ces fichiers restent sur l'iPhone, mais ceux "
                    + "que Claude ouvre partent chez Anthropic avec la question : ni données de santé, ni mots de passe.")
            }
            Section {
                NavigationLink("Nouveau fichier") { MemoryFileView(store: store, name: nil) }
                if !files.contains("profil.md") {
                    NavigationLink("Écrire une fiche sur moi") { MemoryFileView(store: store, name: "profil.md") }
                }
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

    private func size(_ name: String) -> String {
        let n = MemoryStore.bytes(store.text(of: name))
        return n < 1000 ? "\(n) o" : String(format: "%.1f ko", Double(n) / 1000)
    }
}

/// Un fichier de la mémoire. `name` nil : nouveau fichier, nom à saisir.
struct MemoryFileView: View {
    let store: MemoryStore
    let name: String?
    @State private var typedName = ""
    @State private var text = ""
    @State private var note: String?
    @Environment(\.dismiss) private var dismiss

    /// Au-delà, le fichier reste lisible en entier, mais chaque question qui l'ouvre devient plus lente.
    static let comfortable = 8_000

    private var bytes: Int { MemoryStore.bytes(text) }
    private var fileName: String? { name ?? MemoryStore.fileName(typedName) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if name == nil {
                TextField("Nom du fichier (ex. : maths)", text: $typedName)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            TextEditor(text: $text)
                .font(.body.monospaced())
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
            counter
            if let note {
                Text(note).font(.footnote).foregroundStyle(.red)
            }
        }
        .padding()
        .navigationTitle(name ?? "Nouveau fichier")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Enregistrer", action: save)
                .disabled(fileName == nil || bytes > MemoryStore.maxFile)
        }
        .onAppear {
            if let name { text = store.text(of: name) }
        }
    }

    private var counter: some View {
        let max = MemoryStore.maxFile
        let (color, hint): (Color, String) =
            bytes > max ? (.red, "trop long : Claude ne peut pas garder un fichier de plus de \(max) octets ; coupe-le en plusieurs")
            : bytes > Self.comfortable ? (.orange, "long : Claude le lira en entier, mais un peu plus lentement ; pense à le découper par sujet")
            : (.secondary, "")
        return Text("\(bytes) / \(max) octets" + (hint.isEmpty ? "" : " : " + hint))
            .font(.footnote)
            .foregroundStyle(color)
    }

    private func save() {
        guard let fileName else { return }
        if name == nil && store.files().contains(fileName) {
            note = "« \(fileName) » existe déjà : ouvre-le depuis la liste, ou choisis un autre nom."
            return
        }
        if store.save(text, as: fileName) {
            dismiss()
        } else {
            note = "Impossible d'enregistrer « \(fileName) » (nom refusé, fichier trop long ou mémoire pleine)."
        }
    }
}
