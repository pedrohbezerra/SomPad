import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import AppKit

// MARK: - Modelo

struct Pad: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var path: String
    var duration: Double = 0
}

struct Column: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var pads: [Pad] = []
}

let palette: [Color] = [
    Color(red: 0.24, green: 0.52, blue: 0.96),
    Color(red: 0.93, green: 0.42, blue: 0.27),
    Color(red: 0.30, green: 0.72, blue: 0.45),
    Color(red: 0.66, green: 0.40, blue: 0.90),
    Color(red: 0.95, green: 0.70, blue: 0.20),
    Color(red: 0.20, green: 0.70, blue: 0.75),
    Color(red: 0.90, green: 0.35, blue: 0.55),
]

func isAudioFile(_ url: URL) -> Bool {
    guard let t = UTType(filenameExtension: url.pathExtension.lowercased()) else { return false }
    return t.conforms(to: .audio) || t.conforms(to: .audiovisualContent)
}

func formatTime(_ t: Double) -> String {
    let s = max(0, Int(t.rounded()))
    return String(format: "%d:%02d", s / 60, s % 60)
}

// MARK: - Armazenamento

final class Store: ObservableObject {
    @Published var columns: [Column] = [] { didSet { save() } }
    private let fileURL: URL

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SomPad", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("dados.json")
        if let data = try? Data(contentsOf: fileURL),
           let cols = try? JSONDecoder().decode([Column].self, from: data) {
            columns = cols
        }
        if columns.isEmpty { columns = [Column(title: "1º Bloco")] }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(columns) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func addColumn() {
        columns.append(Column(title: "\(columns.count + 1)º Bloco"))
    }

    func removeColumn(_ id: UUID) {
        columns.removeAll { $0.id == id }
        if columns.isEmpty { addColumn() }
    }

    func moveColumn(_ id: UUID, by offset: Int) {
        guard let i = columns.firstIndex(where: { $0.id == id }) else { return }
        let j = i + offset
        guard j >= 0, j < columns.count else { return }
        columns.swapAt(i, j)
    }

    func renameColumn(_ id: UUID, to title: String) {
        guard let i = columns.firstIndex(where: { $0.id == id }) else { return }
        columns[i].title = title
    }

    /// Expande pastas e filtra apenas arquivos de áudio.
    private func expand(_ urls: [URL]) -> [URL] {
        var out: [URL] = []
        for url in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
                out += expand(items.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending })
            } else if isAudioFile(url) {
                out.append(url)
            }
        }
        return out
    }

    func addFiles(_ urls: [URL], to colID: UUID, before padID: UUID? = nil) {
        guard let ci = columns.firstIndex(where: { $0.id == colID }) else { return }
        let pads: [Pad] = expand(urls).map { url in
            let dur = (try? AVAudioPlayer(contentsOf: url))?.duration ?? 0
            return Pad(name: url.deletingPathExtension().lastPathComponent, path: url.path, duration: dur)
        }
        guard !pads.isEmpty else { return }
        if let padID, let pi = columns[ci].pads.firstIndex(where: { $0.id == padID }) {
            columns[ci].pads.insert(contentsOf: pads, at: pi)
        } else {
            columns[ci].pads.append(contentsOf: pads)
        }
    }

    func movePad(_ padID: UUID, to colID: UUID, before targetID: UUID? = nil) {
        guard padID != targetID else { return }
        var cols = columns
        var moving: Pad?
        for i in cols.indices {
            if let pi = cols[i].pads.firstIndex(where: { $0.id == padID }) {
                moving = cols[i].pads.remove(at: pi)
            }
        }
        guard let pad = moving, let ci = cols.firstIndex(where: { $0.id == colID }) else { return }
        if let targetID, let ti = cols[ci].pads.firstIndex(where: { $0.id == targetID }) {
            cols[ci].pads.insert(pad, at: ti)
        } else {
            cols[ci].pads.append(pad)
        }
        columns = cols
    }

    func removePad(_ padID: UUID) {
        for i in columns.indices { columns[i].pads.removeAll { $0.id == padID } }
    }

    func renamePad(_ padID: UUID, to name: String) {
        for i in columns.indices {
            if let pi = columns[i].pads.firstIndex(where: { $0.id == padID }) {
                columns[i].pads[pi].name = name
            }
        }
    }
}

// MARK: - Player

final class Player: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var playingID: UUID?
    @Published var elapsed: Double = 0
    @Published var duration: Double = 0
    @Published var errorMessage: String?
    @Published var volume: Float = 1 { didSet { player?.volume = volume } }

    private var player: AVAudioPlayer?
    private var timer: Timer?

    /// Clicar no áudio que está tocando para; clicar em outro troca para ele.
    func toggle(_ pad: Pad) {
        if playingID == pad.id { stop() } else { play(pad) }
    }

    func play(_ pad: Pad) {
        stop()
        let url = URL(fileURLWithPath: pad.path)
        guard FileManager.default.fileExists(atPath: pad.path) else {
            errorMessage = "Arquivo não encontrado:\n\(pad.path)"
            return
        }
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            p.volume = volume
            p.numberOfLoops = 0 // toca uma vez só e para
            p.prepareToPlay()
            p.play()
            player = p
            playingID = pad.id
            duration = p.duration
            elapsed = 0
            timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                guard let self, let p = self.player else { return }
                self.elapsed = p.currentTime
            }
        } catch {
            errorMessage = "Não foi possível tocar \"\(pad.name)\".\n\(error.localizedDescription)"
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
        playingID = nil
        elapsed = 0
        duration = 0
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.player === player else { return }
            self.stop()
        }
    }
}

// MARK: - Drop

func handleDrop(_ providers: [NSItemProvider], store: Store, column: UUID, before: UUID?) -> Bool {
    var handled = false
    for provider in providers {
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            handled = true
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async { store.addFiles([url], to: column, before: before) }
            }
        } else if provider.canLoadObject(ofClass: NSString.self) {
            handled = true
            _ = provider.loadObject(ofClass: NSString.self) { obj, _ in
                guard let s = obj as? String, let id = UUID(uuidString: s) else { return }
                DispatchQueue.main.async { store.movePad(id, to: column, before: before) }
            }
        }
    }
    return handled
}

// MARK: - Views

struct PadView: View {
    let pad: Pad
    let index: Int
    let color: Color
    let columnID: UUID
    @EnvironmentObject var store: Store
    @EnvironmentObject var player: Player
    @Binding var renaming: Pad?
    @State private var targeted = false
    @State private var hovering = false

    var isPlaying: Bool { player.playingID == pad.id }
    var missing: Bool { !FileManager.default.fileExists(atPath: pad.path) }

    var body: some View {
        Button { player.toggle(pad) } label: {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(color.opacity(isPlaying ? 0.95 : (hovering ? 0.55 : 0.40)))
                if isPlaying, player.duration > 0 {
                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.white.opacity(0.22))
                            .frame(width: geo.size.width * min(1, player.elapsed / player.duration))
                    }
                }
                HStack(spacing: 10) {
                    Text("\(index + 1)")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Color.black.opacity(0.25)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pad.name)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(missing ? "Arquivo não encontrado"
                             : isPlaying ? "\(formatTime(player.elapsed)) / \(formatTime(player.duration))"
                             : formatTime(pad.duration))
                            .font(.system(size: 11, design: .monospaced))
                            .opacity(0.8)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: isPlaying ? "stop.fill" : (missing ? "exclamationmark.triangle.fill" : "play.fill"))
                        .font(.system(size: 14))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 10)
            }
            .frame(height: 58)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isPlaying ? Color.white : (targeted ? Color.white.opacity(0.8) : .clear), lineWidth: 2)
            )
            .overlay(alignment: .top) {
                if targeted { Rectangle().fill(Color.white).frame(height: 3).offset(y: -5) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .onDrag { NSItemProvider(object: pad.id.uuidString as NSString) }
        .onDrop(of: [.fileURL, .text], isTargeted: $targeted) { providers in
            handleDrop(providers, store: store, column: columnID, before: pad.id)
        }
        .contextMenu {
            Button("Renomear…") { renaming = pad }
            Menu("Mover para") {
                ForEach(store.columns) { col in
                    Button(col.title) { store.movePad(pad.id, to: col.id) }
                }
            }
            Button("Mostrar no Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: pad.path)])
            }
            Divider()
            Button("Remover", role: .destructive) {
                if isPlaying { player.stop() }
                store.removePad(pad.id)
            }
        }
    }
}

struct ColumnView: View {
    let column: Column
    let colorIndex: Int
    @EnvironmentObject var store: Store
    @EnvironmentObject var player: Player
    @Binding var renaming: Pad?
    @State private var targeted = false
    @State private var confirmDelete = false
    @State private var title = ""

    var color: Color { palette[colorIndex % palette.count] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 10, height: 10)
                TextField("Nome da coluna", text: $title, onCommit: {
                    store.renameColumn(column.id, to: title)
                })
                .textFieldStyle(.plain)
                .font(.system(size: 16, weight: .bold))
                .onAppear { title = column.title }
                .onChange(of: title) { store.renameColumn(column.id, to: $0) }
                Menu {
                    Button("Mover para a esquerda") { store.moveColumn(column.id, by: -1) }
                    Button("Mover para a direita") { store.moveColumn(column.id, by: 1) }
                    Divider()
                    Button("Excluir coluna", role: .destructive) { confirmDelete = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 24)
            }
            Text("\(column.pads.count) áudio(s)")
                .font(.caption).foregroundColor(.secondary)

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(Array(column.pads.enumerated()), id: \.element.id) { i, pad in
                        PadView(pad: pad, index: i, color: color, columnID: column.id, renaming: $renaming)
                    }
                    Button { openPanel() } label: {
                        HStack {
                            Image(systemName: "plus")
                            Text("Adicionar áudios")
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundColor(.secondary)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5]))
                                .foregroundColor(.secondary.opacity(0.6))
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 6)
            }
        }
        .padding(12)
        .frame(width: 260)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(targeted ? color : Color.gray.opacity(0.2), lineWidth: targeted ? 2 : 1)
        )
        .onDrop(of: [.fileURL, .text], isTargeted: $targeted) { providers in
            handleDrop(providers, store: store, column: column.id, before: nil)
        }
        .confirmationDialog("Excluir a coluna \"\(column.title)\"?", isPresented: $confirmDelete) {
            Button("Excluir", role: .destructive) {
                if column.pads.contains(where: { $0.id == player.playingID }) { player.stop() }
                store.removeColumn(column.id)
            }
        } message: {
            Text("Os arquivos de áudio não serão apagados do seu Mac.")
        }
    }

    func openPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.audio, .audiovisualContent]
        panel.prompt = "Adicionar"
        if panel.runModal() == .OK {
            store.addFiles(panel.urls, to: column.id)
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var player: Player
    @State private var renaming: Pad?
    @State private var renameText = ""

    var playingPad: Pad? {
        guard let id = player.playingID else { return nil }
        return store.columns.flatMap(\.pads).first { $0.id == id }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Barra superior
            HStack(spacing: 14) {
                Button { player.stop() } label: {
                    Label("Parar", systemImage: "stop.fill")
                        .frame(minWidth: 70)
                }
                .keyboardShortcut(.escape, modifiers: [])
                .controlSize(.large)
                .tint(.red)
                .buttonStyle(.borderedProminent)
                .disabled(player.playingID == nil)

                VStack(alignment: .leading, spacing: 4) {
                    Text(playingPad.map { "Tocando: \($0.name)" } ?? "Nada tocando")
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    ProgressView(value: player.duration > 0 ? min(1, player.elapsed / player.duration) : 0)
                        .progressViewStyle(.linear)
                }
                .frame(maxWidth: 420)

                if player.playingID != nil {
                    Text("-\(formatTime(player.duration - player.elapsed))")
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                }

                Spacer()

                Image(systemName: "speaker.fill").foregroundColor(.secondary)
                Slider(value: $player.volume, in: 0...1).frame(width: 120)
                Image(systemName: "speaker.wave.3.fill").foregroundColor(.secondary)

                Button { store.addColumn() } label: {
                    Label("Nova coluna", systemImage: "rectangle.stack.badge.plus")
                }
                .controlSize(.large)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.bar)

            Divider()

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(Array(store.columns.enumerated()), id: \.element.id) { i, col in
                        ColumnView(column: col, colorIndex: i, renaming: $renaming)
                    }
                }
                .padding(16)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(minWidth: 700, minHeight: 450)
        .onChange(of: renaming) { p in renameText = p?.name ?? "" }
        .alert("Renomear áudio", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Nome", text: $renameText)
            Button("Salvar") {
                if let p = renaming, !renameText.trimmingCharacters(in: .whitespaces).isEmpty {
                    store.renamePad(p.id, to: renameText)
                }
                renaming = nil
            }
            Button("Cancelar", role: .cancel) { renaming = nil }
        }
        .alert("Erro", isPresented: Binding(get: { player.errorMessage != nil }, set: { if !$0 { player.errorMessage = nil } })) {
            Button("OK") { player.errorMessage = nil }
        } message: {
            Text(player.errorMessage ?? "")
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct SomPadApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store = Store()
    @StateObject private var player = Player()

    var body: some Scene {
        WindowGroup("SomPad") {
            ContentView()
                .environmentObject(store)
                .environmentObject(player)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Nova coluna") { store.addColumn() }
                    .keyboardShortcut("n")
            }
        }
    }
}
