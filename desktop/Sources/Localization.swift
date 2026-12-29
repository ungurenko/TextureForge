import Foundation
import SwiftUI

enum AppLanguage: String, CaseIterable {
    case system, en, ru

    static func systemLanguage(_ preferred: [String]) -> AppLanguage {
        preferred.first.map { Locale(identifier: $0).language.languageCode?.identifier == "ru" } == true ? .ru : .en
    }

    var resolved: AppLanguage {
        self == .system ? Self.systemLanguage(Locale.preferredLanguages) : self
    }

    private static let english: Bundle? = {
        #if CAPTURE
        let path = ProcessInfo.processInfo.environment["TEXTUREFORGE_CAPTURE_ROOT"] ?? FileManager.default.currentDirectoryPath
        let directory = URL(fileURLWithPath: path).appendingPathComponent("desktop/Resources")
        #else
        guard let directory = Bundle.main.resourceURL else { return nil }
        #endif
        return Bundle(url: directory.appendingPathComponent("en.lproj"))
    }()

    // Russian source labels are the fallback. Only UI strings go through this lookup.
    func text(_ key: String) -> String {
        guard resolved == .en else { return key }
        return Self.english?.localizedString(forKey: key, value: key, table: nil) ?? key
    }
}

struct PresetCatalog: Decodable {
    struct Entry: Decodable {
        let name: String
        let description: String
    }
    let presets: [String: Entry]

    static func load(root: URL) -> PresetCatalog {
        let file = root.appendingPathComponent("locales/en.json")
        guard let data = try? Data(contentsOf: file),
              let catalog = try? JSONDecoder().decode(Self.self, from: data) else {
            return PresetCatalog(presets: [:])
        }
        return catalog
    }
}

extension Editor {
    func ui(_ key: String) -> String { language.text(key) }

    // Keep source names, tags, user edits and existing project files independent of display language.
    func localized(_ item: Recipe, in requested: AppLanguage? = nil) -> Recipe {
        guard let entry = presetLabels[item.name], item.tags == entry.source.tags,
              item.origin == entry.source.origin else { return item }
        let english = (requested ?? language).resolved == .en
        var result = item
        result.name = english ? entry.english.name : entry.source.name
        if item.description == entry.source.description || item.description == entry.english.description {
            result.description = english ? entry.english.description : entry.source.description
        }
        return result
    }

    var displayName: String { localized(recipe).name }
    var nameBinding: Binding<String> {
        Binding(get: { self.displayName }, set: { name in
            guard name != self.displayName else { return }
            self.edit("name") { $0.name = name }
        })
    }

    var statusText: String {
        // Suffixes are diagnostics or device names, never localization keys.
        if let split = status.range(of: " · ") {
            return ui(String(status[..<split.lowerBound])) + status[split.lowerBound...]
        }
        return ui(status)
    }
}

struct LanguagePicker: View {
    @EnvironmentObject var editor: Editor
    var body: some View {
        Picker(editor.ui("Язык"), selection: $editor.language) {
            Text(editor.ui("Системный")).tag(AppLanguage.system)
            Text("English").tag(AppLanguage.en)
            Text("Русский").tag(AppLanguage.ru)
        }.pickerStyle(.inline)
    }
}
