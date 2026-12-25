import AppKit

@MainActor
protocol CameraChooserPresenting {
    func present()
}

@MainActor
final class MenuCameraChooser: CameraChooserPresenting {
    func makeMenu() -> NSMenu {
        let menu = NSMenu(title: "Choose Camera")
        let item = NSMenuItem(title: "Choose Camera", action: nil, keyEquivalent: "")
        item.identifier = NSMenuItem.importFromDeviceIdentifier
        menu.addItem(item)
        return menu
    }

    func present() {
        let menu = makeMenu()
        NSApp.activate(ignoringOtherApps: true)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}
