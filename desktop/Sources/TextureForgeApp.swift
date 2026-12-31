import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct MainWindow: View {
    @EnvironmentObject var editor: Editor
    var body: some View {
        let palette = Palette(dark: editor.dark)
        Group {
            if editor.inComposer {
                ComposerWorkspace().environmentObject(editor.composer)
            } else if editor.inVFX, let effects = editor.effects {
                VFXWorkspace().environmentObject(effects)
            } else if editor.inLibrary {
                LibraryWorkspace(studio: editor.studio)
            } else if editor.inStudio {
                StudioWorkspace().environmentObject(editor.studio)
            } else {
                standardEditor(palette)
            }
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
                    Label(editor.ui(editor.inVFX ? "Отпустите проект или рецепт" : "Отпустите карту, модель или проект"), systemImage: "arrow.down.doc")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(palette.text)
                        .padding(16).background(palette.panel, in: RoundedRectangle(cornerRadius: 12))
                }.padding(5).allowsHitTesting(false)
            }
        }
        .confirmationDialog(editor.ui("Куда подключить карту?"), isPresented: $editor.dropPrompt, titleVisibility: .visible) {
            ForEach(MapInput.allCases) { kind in Button(editor.ui(kind.title)) { editor.assignDrop(kind) } }
            Button(editor.ui("Отмена"), role: .cancel) { editor.pendingDrop = nil }
        } message: { Text(editor.pendingDrop?.lastPathComponent ?? "") }
        .sheet(isPresented: $editor.batchDialog) { BatchExportSheet().environmentObject(editor) }
        .environment(\.locale, Locale(identifier: editor.language.resolved.rawValue))
        .environment(\.palette, palette)
        .preferredColorScheme(editor.dark ? .dark : .light)
        .frame(minWidth: 1050, minHeight: 680)
        .alert("TextureForge", isPresented: Binding(get: { editor.error != nil }, set: { if !$0 { editor.error = nil } })) {
            Button(editor.ui("Закрыть")) { editor.error = nil }
        } message: { Text(editor.error ?? "") }
    }

    private func standardEditor(_ palette: Palette) -> some View {
        VStack(spacing: 0) {
            Header()
            HStack(spacing: 0) {
                if editor.showsHairStudio {
                    HairShelf()
                    HairWorkspace(settings: editor.hairPreview)
                    HairInspector()
                } else {
                    LibraryPane()
                    WorkspacePane()
                    Inspector()
                }
            }
            HStack(spacing: 8) {
                Circle().fill(editor.busy ? Color.orange : palette.accent).frame(width: 7, height: 7)
                Text(editor.exporting ? editor.ui("Экспорт карт") : editor.filtering ? editor.ui("Обработка изображения") : editor.statusText).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.muted)
                if editor.exporting && editor.batchTotal > 0 {
                    ProgressView(value: Double(editor.batchProgress), total: Double(editor.batchTotal))
                        .frame(width: 90).controlSize(.small)
                    Text("\(editor.batchProgress)/\(editor.batchTotal)")
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(palette.muted)
                }
                if editor.exporting {
                    Button(editor.ui("Отменить экспорт")) { editor.cancelExport() }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(palette.accent)
                } else if editor.busy {
                    Button(editor.ui("Отмена")) { editor.cancelPreview() }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(palette.accent)
                }
                Spacer()
                Menu {
                    LanguagePicker()
                } label: {
                    Label(editor.language.resolved == .ru ? "Русский" : "English", systemImage: "globe")
                        .font(.system(size: 11, weight: .medium))
                }
                .menuStyle(.borderlessButton).fixedSize().help(editor.ui("Язык"))
                Rectangle().fill(palette.border).frame(width: 1, height: 14)
                Text(editor.showsHairStudio ? "RGBA / Hair Cards" : "Metal / Roughness").font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(palette.muted)
                Rectangle().fill(palette.border).frame(width: 1, height: 14)
                Button { editor.dark.toggle() } label: {
                    Image(systemName: editor.dark ? "sun.max" : "moon")
                        .foregroundStyle(palette.muted).font(.system(size: 13))
                }.buttonStyle(.plain).help(editor.ui("Сменить тему"))
            }.padding(.horizontal, 16).frame(height: 32)
                .background(palette.panel)
                .overlay(alignment: .top) { Rectangle().fill(palette.border).frame(height: 1) }
        }
    }
}

struct BatchExportSheet: View {
    @EnvironmentObject var editor: Editor
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var p
    @StudioState private var count = 4
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(editor.ui("Пакет вариантов")).font(.system(size: 20, weight: .semibold)).foregroundStyle(p.text)
            Text(editor.displayName).font(.system(size: 13, weight: .medium)).foregroundStyle(p.muted)
            Stepper(editor.ui("Количество") + " · \(count)", value: $count, in: 2...min(1000, max(2, 1_000_000_001 - editor.recipe.seed)))
            Text(String(format: editor.ui("Размер %d × %d. Seed от %d до %d. Для каждого варианта будет создана папка с картами."),
                        editor.recipe.resolution, editor.recipe.resolution, editor.recipe.seed, editor.recipe.seed + count - 1))
                .font(.system(size: 12)).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(editor.ui("Отмена")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(editor.ui("Выбрать папку…")) {
                    let n = count
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { editor.chooseBatchFolder(count: n) }
                }.buttonStyle(ForgeButton(primary: true)).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 380).background(p.panel)
    }
}

#if !CAPTURE
final class TextureForgeAppDelegate: NSObject, NSApplicationDelegate {
    var onTerminate: (@MainActor () -> Void)?
    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { onTerminate?() }
    }
}

@main
struct TextureForgeApp: App {
    @NSApplicationDelegateAdaptor(TextureForgeAppDelegate.self) private var delegate
    @StateObject private var editor = Editor()
    var body: some Scene {
        WindowGroup("TextureForge") {
            MainWindow().environmentObject(editor)
                .onOpenURL { editor.openURL($0) }
                .onAppear { delegate.onTerminate = { editor.shutdown() } }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 820)
        .commands {
            CommandGroup(after: .appSettings) {
                Menu(editor.ui("Язык")) { LanguagePicker().environmentObject(editor) }
            }
            EditorCommands(editor: editor, studio: editor.studio)
        }
        Window("Combat Studio", id:"combat") {
            CombatWorkspace().environmentObject(editor)
        }.defaultSize(width:1170,height:820)
    }
}

struct EditorCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var editor: Editor
    @ObservedObject var studio: MaterialStudio

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Material Library") { editor.toggleLibrary() }.keyboardShortcut("l")
            Divider()
            if editor.inComposer {
                Button(editor.ui("Новая композиция")) { editor.composer.replace(Composition()) }.keyboardShortcut("n")
            } else if editor.inVFX, let effects = editor.effects {
                Button(editor.ui("Создать копию эффекта"), action: effects.duplicate).keyboardShortcut("n")
            } else {
                Button(editor.ui("Новый проект")) {
                    editor.inLibrary = false
                    if editor.inStudio { studio.newProject() } else { editor.newProject() }
                }.keyboardShortcut("n")
            }
            Button(editor.ui("Открыть…")) {
                editor.inLibrary = false
                if editor.inStudio { studio.chooseFile() } else { editor.open() }
            }.keyboardShortcut("o")
            Divider()
            Button(editor.inStudio ? editor.ui("К библиотеке") : "Material Studio") {
                editor.inLibrary = false
                if editor.inStudio { editor.inStudio = false } else { editor.enterMaterialStudio() }
            }.keyboardShortcut("m", modifiers: [.command, .shift])
            Button("Combat Studio") { openWindow(id:"combat") }.keyboardShortcut("j", modifiers:[.command,.shift])
            Button("VFX Composer", action: editor.enterComposer).keyboardShortcut("k", modifiers: [.command, .shift])
            Button(editor.inVFX && !editor.inComposer ? editor.ui("К материалам") : "VFX Studio") {
                if editor.inVFX && !editor.inComposer { editor.leaveEffects() } else { editor.enterVFX() }
            }.keyboardShortcut("v", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .saveItem) {
            if editor.inComposer {
                Button(editor.ui("Сохранить")) { editor.composer.save() }.keyboardShortcut("s")
                Button(editor.ui("Сохранить как…")) { editor.composer.save(as:true) }.keyboardShortcut("s", modifiers:[.command,.shift])
                Button(editor.ui("Экспорт для Unity…"), action:editor.composer.export).keyboardShortcut("e", modifiers:[.command,.shift])
            } else if editor.inVFX, let effects = editor.effects {
                VFXSaveCommands(studio: effects)
            } else if editor.inStudio {
                Button(editor.ui("Сохранить")) { studio.save() }.keyboardShortcut("s")
                    .disabled(studio.project == nil || studio.loading)
                Button(editor.ui("Сохранить как…")) { studio.save(as: true) }
                    .keyboardShortcut("s", modifiers: [.command, .shift]).disabled(studio.project == nil || studio.loading)
                Button(editor.ui("Экспорт комплекта"), action: studio.chooseExport)
                    .keyboardShortcut("e", modifiers: [.command, .shift]).disabled(studio.project == nil || studio.exporting || studio.loading)
            } else {
                Button(editor.ui("Сохранить"), action: editor.save).keyboardShortcut("s")
                Button(editor.ui("Сохранить как…"), action: editor.saveAs).keyboardShortcut("s", modifiers: [.command, .shift])
                Button(editor.ui("Сохранить рецепт JSON…"), action: editor.saveRecipe)
                Button(editor.ui("Экспорт для Unity…"), action: editor.exportUnity)
                Button(editor.ui("Показать файлы для Unity в Finder"), action: editor.revealUnityKit)
                Divider()
                Button(editor.ui("Экспорт карт…"), action: editor.export).keyboardShortcut("e", modifiers: [.command, .shift])
                Button(editor.ui("Пакетный экспорт…")) { editor.batchDialog = true }
            }
        }
        CommandGroup(replacing: .undoRedo) {
            if editor.inComposer {
                Button(editor.ui("Отменить")) { editor.composer.undo() }.keyboardShortcut("z")
                Button(editor.ui("Повторить")) { editor.composer.undo(true) }.keyboardShortcut("z", modifiers:[.command,.shift])
            } else if editor.inVFX, let effects = editor.effects {
                VFXUndoCommands(studio: effects)
            } else if editor.inStudio {
                Button(editor.ui("Отменить"), action: studio.undo).keyboardShortcut("z").disabled(studio.undoStack.isEmpty)
                Button(editor.ui("Повторить"), action: studio.redo).keyboardShortcut("z", modifiers: [.command, .shift]).disabled(studio.redoStack.isEmpty)
            } else {
                Button(editor.ui("Отменить"), action: editor.undo).keyboardShortcut("z").disabled(editor.undoStack.isEmpty)
                Button(editor.ui("Повторить"), action: editor.redo).keyboardShortcut("z", modifiers: [.command, .shift]).disabled(editor.redoStack.isEmpty)
            }
        }
    }
}

#endif
