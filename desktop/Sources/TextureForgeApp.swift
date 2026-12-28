import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct MainWindow: View {
    @EnvironmentObject var editor: Editor
    var body: some View {
        let palette = Palette(dark: editor.dark)
        VStack(spacing: 0) {
            Header()
            HStack(spacing: 0) {
                LibraryPane()
                WorkspacePane()
                Inspector()
            }
            HStack(spacing: 8) {
                Circle().fill(editor.busy ? Color.orange : palette.accent).frame(width: 7, height: 7)
                Text(editor.exporting ? "Экспорт карт" : editor.filtering ? "Обработка изображения" : editor.status).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.muted)
                if editor.exporting && editor.batchTotal > 0 {
                    ProgressView(value: Double(editor.batchProgress), total: Double(editor.batchTotal))
                        .frame(width: 90).controlSize(.small)
                    Text("\(editor.batchProgress)/\(editor.batchTotal)")
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(palette.muted)
                }
                if editor.exporting {
                    Button("Отменить экспорт") { editor.cancelExport() }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(palette.accent)
                } else if editor.busy {
                    Button("Отмена") { editor.cancelPreview() }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(palette.accent)
                }
                Spacer()
                Text("Metal / Roughness").font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(palette.muted)
                Rectangle().fill(palette.border).frame(width: 1, height: 14)
                Button { editor.dark.toggle() } label: {
                    Image(systemName: editor.dark ? "sun.max" : "moon")
                        .foregroundStyle(palette.muted).font(.system(size: 13))
                }.buttonStyle(.plain).help("Сменить тему")
            }.padding(.horizontal, 16).frame(height: 32)
                .background(palette.panel)
                .overlay(alignment: .top) { Rectangle().fill(palette.border).frame(height: 1) }
        }
        .background(palette.bg)
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $editor.dropTargeted) { providers in
            guard let provider = providers.first else { return false }
            guard provider.canLoadObject(ofClass: NSURL.self) else { return false }
            provider.loadObject(ofClass: NSURL.self) { item, _ in
                if let url = item as? URL { Task { @MainActor in editor.receiveDrop([url]) } }
            }
            return true
        }
        .overlay {
            if editor.dropTargeted {
                ZStack {
                    RoundedRectangle(cornerRadius: 14).stroke(palette.accent, style: StrokeStyle(lineWidth: 3, dash: [8, 5]))
                    Label("Отпустите карту, модель или проект", systemImage: "arrow.down.doc")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(palette.text)
                        .padding(16).background(palette.panel, in: RoundedRectangle(cornerRadius: 12))
                }.padding(5).allowsHitTesting(false)
            }
        }
        .confirmationDialog("Куда подключить карту?", isPresented: $editor.dropPrompt, titleVisibility: .visible) {
            ForEach(MapInput.allCases) { kind in Button(kind.title) { editor.assignDrop(kind) } }
            Button("Отмена", role: .cancel) { editor.pendingDrop = nil }
        } message: { Text(editor.pendingDrop?.lastPathComponent ?? "") }
        .sheet(isPresented: $editor.batchDialog) { BatchExportSheet().environmentObject(editor) }
        .environment(\.palette, palette)
        .preferredColorScheme(editor.dark ? .dark : .light)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in editor.shutdown() }
        .frame(minWidth: 1050, minHeight: 680)
        .alert("TextureForge", isPresented: Binding(get: { editor.error != nil }, set: { if !$0 { editor.error = nil } })) {
            Button("Закрыть") { editor.error = nil }
        } message: { Text(editor.error ?? "") }
    }
}

@MainActor
final class BatchOptions: ObservableObject {
    @Published var count = 4
}

struct BatchExportSheet: View {
    @EnvironmentObject var editor: Editor
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var p
    @StateObject private var options = BatchOptions()
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Пакет вариантов").font(.system(size: 20, weight: .semibold)).foregroundStyle(p.text)
            Text(editor.recipe.name).font(.system(size: 13, weight: .medium)).foregroundStyle(p.muted)
            Stepper("Количество · \(options.count)", value: $options.count, in: 2...min(1000, max(2, 1_000_000_001 - editor.recipe.seed)))
            Text("Размер \(editor.recipe.resolution) × \(editor.recipe.resolution). Seed от \(editor.recipe.seed) до \(editor.recipe.seed + options.count - 1). Для каждого варианта будет создана папка с картами.")
                .font(.system(size: 12)).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Отмена") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Выбрать папку…") {
                    let n = options.count
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { editor.chooseBatchFolder(count: n) }
                }.buttonStyle(ForgeButton(primary: true)).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 380).background(p.panel)
    }
}

#if !CAPTURE
@main
struct TextureForgeApp: App {
    @StateObject private var editor = Editor()
    var body: some Scene {
        WindowGroup("TextureForge") {
            MainWindow().environmentObject(editor)
                .onOpenURL { editor.openURL($0) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Новый проект", action: editor.newProject).keyboardShortcut("n")
                Button("Открыть…", action: editor.open).keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Сохранить", action: editor.save).keyboardShortcut("s")
                Button("Сохранить как…", action: editor.saveAs).keyboardShortcut("s", modifiers: [.command, .shift])
                Button("Экспорт карт…", action: editor.export).keyboardShortcut("e", modifiers: [.command, .shift])
                Button("Пакетный экспорт…") { editor.batchDialog = true }
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Отменить", action: editor.undo).keyboardShortcut("z").disabled(editor.undoStack.isEmpty)
                Button("Повторить", action: editor.redo).keyboardShortcut("z", modifiers: [.command, .shift]).disabled(editor.redoStack.isEmpty)
            }
        }
    }
}

#endif
