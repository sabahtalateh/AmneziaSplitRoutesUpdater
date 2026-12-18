import AppKit
import SwiftUI

// The menu bar icon and its menu. A real NSMenu, so Settings… and Quit are ordinary menu items that macOS draws and
// lays out itself (insets, row height, highlight, keyboard navigation, shortcuts). The first item is MenuBarView, the
// status and the Update button, as a custom view: clicks inside a custom view do not close a menu, so the menu stays
// open during an Update and its steps can be watched.
final class StatusMenu: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let header: MenuItemHostingView<MenuBarView>

    init(updater: ListUpdater) {
        header = MenuItemHostingView(rootView: MenuBarView(updater: updater))
        super.init()

        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: "Amnezia Split Routes Updater")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Amnezia Split Routes Updater"
        }

        let menu = NSMenu()
        menu.delegate = self
        let headerItem = NSMenuItem()
        headerItem.view = header
        menu.addItem(headerItem)
        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        settings.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        showImage(of: settings)
        menu.addItem(settings)
        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        showImage(of: quit)
        menu.addItem(quit)

        statusItem.menu = menu
        header.fitToContent()
    }

    // Off when the user hides the icon in Settings; the app keeps running and updating either way.
    var isVisible: Bool {
        get { statusItem.isVisible }
        set { statusItem.isVisible = newValue }
    }

    // macOS 27 hides menu item images unless an item asks to show its image.
    private func showImage(of item: NSMenuItem) {
        if #available(macOS 27, *) {
            item.preferredImageVisibility = .visible
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        header.fitToContent()
    }

    // The menu closes itself on this click. Ask Launch Services to open this app again: the reopen path opens the
    // window and the system activates a user-launched app, which a plain activate() from a menu bar item is refused
    // (measured with the earlier panel).
    @objc private func openSettings() {
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration())
    }
}

// A menu item's custom view takes its size from its frame. This one keeps the frame at the SwiftUI content's size,
// also while the menu is open (the gray line appears after the first Update, for example).
final class MenuItemHostingView<Content: View>: NSHostingView<Content> {
    func fitToContent() {
        let size = fittingSize
        if frame.size != size { setFrameSize(size) }
    }

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        DispatchQueue.main.async { [weak self] in self?.fitToContent() }
    }
}
