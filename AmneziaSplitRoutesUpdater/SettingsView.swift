import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(ListUpdater.self) private var updater
    @AppStorage(AppSettings.sourceURLKey) private var sourceURL = AppSettings.defaultSourceURL.absoluteString
    @AppStorage(AppSettings.sourceURLEnabledKey) private var sourceURLEnabled = true
    @State private var extraURLs = Self.lines(AppSettings.extraSourceURLsKey, flags: AppSettings.extraSourceURLsEnabledKey)
    @State private var customEntries = Self.lines(AppSettings.customEntriesKey, flags: AppSettings.customEntriesEnabledKey)
    @State private var rebuildTask: Task<Void, Never>?
    @State private var backupFolder = AppSettings.chosenBackupFolder(from: .standard)
    @State private var isChoosingBackupFolder = false
    @State private var backupFolderError: String?
    @State private var exportFolder = AppSettings.exportFolder(from: .standard)
    // Error from choosing the folder or from the first copy into it.
    @State private var exportMessage: String?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchAtLoginError: String?
    @AppStorage(AppSettings.autoUpdateKey) private var autoUpdate = AppSettings.defaultAutoUpdate
    @AppStorage(AppSettings.autoUpdateTimeKey) private var autoUpdateTime = AppSettings.defaultAutoUpdateTime
    @AppStorage(AppSettings.showsMenuBarIconKey) private var showsMenuBarIcon = true

    // The daily time as a Date today, for the DatePicker; stored as minutes after midnight.
    private var autoUpdateTimeOfDay: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: autoUpdateTime / 60, minute: autoUpdateTime % 60, second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            autoUpdateTime = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
    }

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Launch at Login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        setLaunchAtLogin(enabled)
                    }
                Text("Starts in the background without opening this window.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let launchAtLoginError {
                    Text(launchAtLoginError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            Section("Widget") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Add the widget to the desktop:")
                    Text("1. Right-click the desktop and choose **Edit Widgets…**")
                    Text("2. Find **Amnezia Split Routes Updater** and drag the **Split Routes** widget onto the desktop.")
                }
                Toggle("Show in Menu Bar", isOn: $showsMenuBarIcon)
                Text("With the widget on the desktop, the menu bar icon can be turned off to keep the menu bar tidy. The app keeps running in the background and updates on schedule either way. To open this window, click the widget or open the app again.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Automatic Update") {
                // Animated selection: the At row and the times below fade in and out instead of jumping.
                Picker("Update", selection: $autoUpdate.animation(.easeInOut(duration: 0.25))) {
                    ForEach(AutoUpdateSchedule.allCases) { Text($0.title).tag($0) }
                }
                if autoUpdate == .daily {
                    DatePicker("At", selection: autoUpdateTimeOfDay, displayedComponents: .hourAndMinute)
                }
                Text(autoUpdate.runTimes(timeOfDay: autoUpdateTime))
                    .font(.callout.monospacedDigit())
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.25), value: autoUpdateTime)
                Text("Runs while the app is running in the background, with or without the menu bar icon. A time missed while the Mac was asleep or the app was not running is caught up right after. If the list changed and AmneziaVPN is open, it is restarted, so the VPN drops for a few seconds; if it is closed, the list is written and it stays closed.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Sources") {
                HStack {
                    Toggle("Use This List", isOn: $sourceURLEnabled)
                        .labelsHidden()
                        .toggleStyle(.checkbox)
                    TextField("List URL", text: $sourceURL)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .foregroundStyle(sourceURLEnabled ? .primary : .secondary)
                }
                if sourceURLEnabled, AppSettings.sourceURL(from: .standard) == nil {
                    invalidNote
                }
                Button("Reset", systemImage: "arrow.counterclockwise") {
                    sourceURL = AppSettings.defaultSourceURL.absoluteString
                }
                .disabled(sourceURL == AppSettings.defaultSourceURL.absoluteString)
                ForEach(extraURLs) { line in
                    HStack {
                        Toggle("Use This List", isOn: enabledBinding(line.id, in: $extraURLs))
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                        TextField("Additional List URL", text: lineBinding(line.id, in: $extraURLs))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                            .foregroundStyle(line.enabled ? .primary : .secondary)
                        Button("Remove", systemImage: "minus.circle") {
                            extraURLs.remove(id: line.id)
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                    if line.enabled, !line.text.trimmingCharacters(in: .whitespaces).isEmpty, AppSettings.parseURL(line.text) == nil {
                        invalidNote
                    }
                }
                Button("Add URL", systemImage: "plus") {
                    extraURLs.append(EditableLine(""))
                }
                Text("Update downloads every checked list and merges them into one file without duplicates. Unchecked lists are skipped from the next Update.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Additional Entries") {
                ForEach(customEntries) { line in
                    HStack {
                        Toggle("Use This Entry", isOn: enabledBinding(line.id, in: $customEntries))
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                        TextField("Domain, IP or Subnet", text: lineBinding(line.id, in: $customEntries), prompt: Text("example.ru or 10.0.0.0/8"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                            .foregroundStyle(line.enabled ? .primary : .secondary)
                        Button("Remove", systemImage: "minus.circle") {
                            customEntries.remove(id: line.id)
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                    if line.enabled, !line.text.trimmingCharacters(in: .whitespaces).isEmpty, AppSettings.normalizeEntry(line.text) == nil {
                        Text("Not a domain, IPv4 address or IPv4 subnet. This line is left out.")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                Button("Add Entry", systemImage: "plus") {
                    customEntries.append(EditableLine(""))
                }
                Text("Your own domains, IPs and subnets, put at the top of the list, before the downloaded ones; duplicates are dropped across the whole list. Unchecked entries are left out. Changes go into the saved list right away.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Export") {
                LabeledContent("Save Merged List To") {
                    if let exportFolder {
                        let path = exportFolder.path(percentEncoded: false)
                        Text(path)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(path)
                    } else {
                        Text("Not Saved").foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Button("Choose…") { chooseExportFolder() }
                    Button("Don't Save", systemImage: "xmark.circle") { setExportFolder(nil) }
                        .disabled(exportFolder == nil)
                }
                if let message = exportMessage ?? updater.exportError {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                Text("When a folder is chosen, every Update and every change of Additional Entries saves the merged list there as amnezia-ip.json (Additional Entries included, no duplicates), in the format AmneziaVPN imports, for example into AmneziaVPN on a phone. Don't Save stops that; files already saved stay.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Backup") {
                LabeledContent("Backup Folder") {
                    let path = (backupFolder ?? AppSettings.defaultBackupFolder).path(percentEncoded: false)
                    Text(path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(path)
                }
                HStack {
                    Button("Choose…") {
                        isChoosingBackupFolder = true
                    }
                    Button("Reset", systemImage: "arrow.counterclockwise") {
                        setBackupFolder(nil)
                    }
                    .disabled(backupFolder == nil)
                    Spacer()
                    Button("Open Backup Folder", systemImage: "folder") {
                        openBackupFolder()
                    }
                }
                HStack(alignment: .firstTextBaseline) {
                    backupStatus
                    Spacer()
                    Button("Back Up Now") { updater.backUpAmnezia() }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Every Update saves AmneziaVPN's current settings here as AmneziaVPN_<date>.plist before it changes them (no new file when they have not changed since the newest backup). If the backup fails, AmneziaVPN is left alone. Then AmneziaVPN is quit, its exception list (Conf.ExceptSites) is replaced with the new list, other settings stay as they are, and it is opened again. Every step is written to the macOS system log.")
                    Text("Backups are copies of AmneziaVPN's settings file (org.amneziavpn.AmneziaVPN.plist). To restore one, quit AmneziaVPN, run this in Terminal, then open AmneziaVPN again:")
                    Text(#"defaults import org.amneziavpn.AmneziaVPN "<backup file>""#)
                        .monospaced()
                    Text("This replaces all of AmneziaVPN's settings, servers included, with the ones in the backup.")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                if let backupFolderError {
                    Text(backupFolderError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            Section("Diff Since Last Update") {
                if let changes = updater.lastChanges {
                    Text(changesSummary(changes))
                    // Collapsed by default: the counts above are the summary, the entries are here on demand.
                    if !changes.isEmpty {
                        DisclosureGroup("Details") {
                            if !changes.added.isEmpty {
                                Text("Added").font(.headline)
                                entryList(changes.added)
                            }
                            if !changes.removed.isEmpty {
                                Text("Removed").font(.headline)
                                entryList(changes.removed)
                            }
                        }
                    }
                    if let file = updater.lastDiffFile, FileManager.default.fileExists(atPath: file.path) {
                        diffFileRows(file)
                    }
                } else {
                    Text("Shown after the next Update.")
                        .foregroundStyle(.secondary)
                }
                Text("Compares the new list (Additional Entries included) with the list AmneziaVPN held before the Update; if AmneziaVPN has none, everything counts as added. Entries are normalized (scheme and path stripped, lowercase) and sorted before comparing. The diff file shows the same changes in unified diff format, every entry in full.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $isChoosingBackupFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url): setBackupFolder(url)
            case .failure(let error): backupFolderError = error.localizedDescription
            }
        }
        // The grouped form scrolls when the rows outgrow the window; the window itself keeps its size.
        .frame(minWidth: 480, minHeight: 360)
        // AppStorage has no array form, so the extra rows are written by hand on every edit.
        .onChange(of: extraURLs) {
            UserDefaults.standard.set(extraURLs.texts, forKey: AppSettings.extraSourceURLsKey)
            UserDefaults.standard.set(extraURLs.enabledFlags, forKey: AppSettings.extraSourceURLsEnabledKey)
        }
        .onChange(of: customEntries) {
            UserDefaults.standard.set(customEntries.texts, forKey: AppSettings.customEntriesKey)
            UserDefaults.standard.set(customEntries.enabledFlags, forKey: AppSettings.customEntriesEnabledKey)
            scheduleRebuild()
        }
    }

    // "16 Dec 2026, 15:00: 3 added, 1 removed."
    private func changesSummary(_ changes: ListUpdater.Changes) -> String {
        let date = changes.date.formatted(date: .abbreviated, time: .shortened)
        return changes.isEmpty
            ? "\(date): nothing changed."
            : "\(date): \(changes.added.count) added, \(changes.removed.count) removed."
    }

    // Link to the diff of the last Update, a Terminal command to read it, and where to get a nicer view.
    @ViewBuilder
    private func diffFileRows(_ file: URL) -> some View {
        let command = "less \"\(file.path)\""
        HStack {
            Link(file.lastPathComponent, destination: file)
                .help("Opens the diff in the app set for .diff files")
            Spacer()
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
        }
        HStack(alignment: .firstTextBaseline) {
            Text(command)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
            Spacer()
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
            }
        }
        Text("Paste the command into Terminal to read the diff there (q quits). For a colored view, open the file in a diff viewer, for example Visual Studio Code. Every Update keeps its own file in the Diffs folder, named by the date of the Update.")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    // One entry per line, selectable; long lists are cut so the form stays responsive.
    private func entryList(_ entries: [String]) -> some View {
        let limit = 15
        return VStack(alignment: .leading, spacing: 2) {
            Text(entries.prefix(limit).joined(separator: "\n"))
                .monospaced()
                .textSelection(.enabled)
            if entries.count > limit {
                Text("…and \(entries.count - limit) more")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // Rows of a stored list with their checkboxes (checked where nothing is stored).
    private static func lines(_ key: String, flags: String) -> [EditableLine] {
        let texts = UserDefaults.standard.stringArray(forKey: key) ?? []
        return [EditableLine](texts: texts, enabled: AppSettings.enabledFlags(forKey: flags, count: texts.count, in: .standard))
    }

    // A row's checkbox, found by id like its text (see lineBinding).
    private func enabledBinding(_ id: UUID, in lines: Binding<[EditableLine]>) -> Binding<Bool> {
        Binding {
            lines.wrappedValue.isEnabled(id)
        } set: { enabled in
            lines.wrappedValue.setEnabled(enabled, of: id)
        }
    }

    // Binds a text field to a row by id, so a late commit from a removed row is dropped instead of crashing.
    private func lineBinding(_ id: UUID, in lines: Binding<[EditableLine]>) -> Binding<String> {
        Binding(
            get: { lines.wrappedValue.text(of: id) },
            set: { lines.wrappedValue.setText($0, of: id) }
        )
    }

    // Folder picker for the export folder; a separate panel because the view's .fileImporter serves the backup folder.
    private func chooseExportFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setExportFolder(url)
    }

    // Saves or clears the export folder; a newly chosen one gets the current list right away.
    private func setExportFolder(_ url: URL?) {
        do {
            try AppSettings.setExportFolder(url, in: .standard)
            exportFolder = AppSettings.exportFolder(from: .standard)
            exportMessage = nil
            if url != nil { try updater.exportList() }
        } catch {
            exportMessage = error.localizedDescription
        }
    }

    // What the last backup did in this run of the app.
    @ViewBuilder
    private var backupStatus: some View {
        switch updater.lastBackup {
        case nil:
            Text("No backup yet in this session.").foregroundStyle(.secondary)
        case .written(let file, let date):
            Text("Backed up \(date.formatted(date: .omitted, time: .shortened)): \(file.lastPathComponent)")
                .textSelection(.enabled)
        case .unchanged(let file, let date):
            Text("Checked \(date.formatted(date: .omitted, time: .shortened)): unchanged since \(file.lastPathComponent)")
                .textSelection(.enabled)
        case .nothingToBackUp:
            Text("AmneziaVPN has no settings to back up.").foregroundStyle(.secondary)
        case .failed(let message, _):
            Text("Backup failed: \(message)").foregroundStyle(.red)
        }
    }

    // Opens the folder in Finder. No backup may have been written yet, so the folder is created first;
    // a chosen folder needs its security scope for that.
    private func openBackupFolder() {
        let folder = backupFolder ?? AppSettings.defaultBackupFolder
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(folder)
            backupFolderError = nil
        } catch {
            backupFolderError = error.localizedDescription
        }
    }

    // Saves or clears the folder; shows the error instead if the system refuses the bookmark.
    private func setBackupFolder(_ url: URL?) {
        do {
            try AppSettings.setBackupFolder(url, in: .standard)
            backupFolder = AppSettings.chosenBackupFolder(from: .standard)
            backupFolderError = nil
        } catch {
            backupFolderError = error.localizedDescription
        }
    }

    // Rewrites the saved list half a second after the last keystroke, so typing does not rewrite ~13 000 entries per letter.
    private func scheduleRebuild() {
        rebuildTask?.cancel()
        rebuildTask = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            updater.rebuildWithCustomEntries()
        }
    }

    private var invalidNote: some View {
        Text("Not a valid http(s) address.")
            .font(.footnote)
            .foregroundStyle(.red)
    }

    // Registers or removes the app as a login item; reverts the toggle and shows the error if the system refuses.
    private func setLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        guard enabled != (service.status == .enabled) else { return }
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = error.localizedDescription
            launchAtLogin = service.status == .enabled
        }
    }
}

#Preview {
    SettingsView()
        .environment(ListUpdater())
}
