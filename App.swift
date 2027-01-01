import AppKit
import SwiftUI

@main
@MainActor
final class PaperApp: NSObject, NSApplicationDelegate {
  private let library = Library()
  private var window: NSWindow!
  private var pendingURLs: [URL] = []
  private var menuItem: NSStatusItem!

  static func main() {
    let app = NSApplication.shared
    let delegate = PaperApp()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    let available = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
    let height = min(660, available.height - 24)
    let frame = NSRect(
      x: available.maxX - 393, y: available.midY - height / 2, width: 380, height: height)
    window = NSWindow(
      contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.maxSize = NSSize(width: 650, height: 4000)
    window.title = "PaperSide"
    window.titleVisibility = .hidden
    window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    window.contentView = NSHostingView(rootView: Sidebar(library: library))
    window.setFrame(frame, display: false)
    window.setFrameAutosaveName("PaperSide.Sidebar")
    library.showPanel = { [weak self] activate in self?.show(activate) }
    setupMenus()
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self, event.window === self.window else { return event }
      return self.library.handleKey(event) ? nil : event
    }
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(switched(_:)),
      name: NSWorkspace.didActivateApplicationNotification, object: nil)
    show(true)
    library.configureWatcher()
    for url in pendingURLs { library.receive(url) }
    pendingURLs = []
  }
  func application(_ application: NSApplication, open urls: [URL]) {
    if window == nil {
      pendingURLs.append(contentsOf: urls)
    } else {
      for url in urls { library.receive(url) }
    }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    show(true)
    return true
  }
  func applicationWillTerminate(_ notification: Notification) {
    if library.busy { library.cancel() }
  }
  @objc private func switched(_ note: Notification) {
    guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    else { return }
    window.level =
      (app.bundleIdentifier == "com.apple.Preview" && library.paper != nil) ? .floating : .normal
  }
  private func show(_ activate: Bool) {
    if window.isMiniaturized { window.deminiaturize(nil) }
    if activate {
      NSApp.activate(ignoringOtherApps: true)
      window.makeKeyAndOrderFront(nil)
    } else {
      window.orderFrontRegardless()
    }
  }
  @objc private func reopen() { show(true) }
  @objc private func choose() {
    show(true)
    library.choose()
  }
  @objc private func ask() { library.ask() }
  private func setupMenus() {
    func menu(_ title: String, _ items: [(String, Selector, String)]) -> NSMenu {
      let menu = NSMenu(title: title)
      for (label, action, key) in items {
        let item = menu.addItem(withTitle: label, action: action, keyEquivalent: key)
        if [#selector(reopen), #selector(choose), #selector(ask)].contains(action) {
          item.target = self
        }
      }
      return menu
    }
    let actions: [(String, Selector, String)] = [
      ("Show PaperSide", #selector(reopen), "1"), ("Open PDF…", #selector(choose), "o"),
    ]
    let quit = ("Quit PaperSide", #selector(NSApplication.terminate(_:)), "q")
    let main = NSMenu()
    for sub in [
      menu("PaperSide", [("Hide PaperSide", #selector(NSApplication.hide(_:)), "h"), quit]),
      menu(
        "File",
        actions + [
          ("Send Question", #selector(ask), "\r"),
          ("Close Window", #selector(NSWindow.performClose(_:)), "w"),
        ]),
      menu(
        "Edit",
        [
          ("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"),
          ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
          ("Paste", #selector(NSText.paste(_:)), "v"),
          ("Select All", #selector(NSText.selectAll(_:)), "a"),
        ]),
    ] {
      let item = NSMenuItem()
      item.submenu = sub
      main.addItem(item)
    }
    NSApp.mainMenu = main
    menuItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    menuItem.button?.image = NSImage(
      systemSymbolName: "book.pages", accessibilityDescription: "PaperSide")
    menuItem.button?.toolTip = "PaperSide"
    menuItem.menu = menu("PaperSide", actions + [quit])
  }
}
