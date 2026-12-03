import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var cleanup: (() -> Void)?
    func applicationWillTerminate(_ notification: Notification) { cleanup?() }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct ClipNestApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup {
            ContentView().environmentObject(model)
                .onAppear { delegate.cleanup = { model.cancel() } }
                .onOpenURL { url in if url.pathExtension == "clipnest" { model.openProject(url) } else if url.isFileURL { model.importSource(url) } }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1220, height: 870)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Открыть видео…", action: model.chooseSource).keyboardShortcut("o").disabled(model.busy)
                Button("Открыть проект…", action: model.openProjectPanel).keyboardShortcut("o", modifiers: [.command, .shift]).disabled(model.busy)
            }
            CommandGroup(replacing: .saveItem) {
                Button("Сохранить проект как…", action: model.saveAs).keyboardShortcut("s").disabled(!model.hasSource || model.busy)
            }
            CommandMenu("Монтаж") {
                Button("Найти моменты", action: model.analyze).disabled(!model.hasSource || model.busy)
                Button("Добавить фрагмент", action: model.addManualClip).disabled(!model.hasSource || model.busy)
                Button("Создать название выбранного", action: model.generateSelectedTitle).disabled(model.selectedClip == nil || model.busy)
                Button("Создать названия для всех", action: model.generateAllTitles).disabled(model.project.clips.isEmpty || model.busy)
                Button("Обновить предпросмотр", action: model.refreshPreview).keyboardShortcut("r").disabled(model.selectedClip == nil || model.busy)
                Divider()
                Button("Экспортировать выбранный…", action: model.exportSelected).keyboardShortcut("e").disabled(model.selectedClip == nil || model.busy)
                Button("Экспортировать все…", action: model.exportAll).keyboardShortcut("e", modifiers: [.command, .shift]).disabled(model.selectedClip == nil || model.busy)
                Divider()
                Button("Папка данных ClipNest", action: model.revealCache)
            }
        }
    }
}
