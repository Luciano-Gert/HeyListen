import AppKit
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var statusMenu: NSMenu?

    private let loungeClient = LoungeClient()

    public func applicationDidFinishLaunching(_ notification: Notification) {
        AppLog.info("AppDelegate", "Application launched (logFile=\(AppLog.logFileURL.path))")
        setupMenuBarItem()
    }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        AppLog.info("AppDelegate", "Application terminating; sending Lounge terminate disconnect")
        let client = loungeClient
        Task { @MainActor in
            await withTaskGroup(of: Void.self) { group in
                group.addTask {
                    await client.stop(sendTerminate: true)
                }
                group.addTask {
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                }
                await group.next()
                group.cancelAll()
            }
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func setupMenuBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let img = NSImage(systemSymbolName: "tv.and.mediabox", accessibilityDescription: "HeyListen!")
            img?.isTemplate = true
            button.image = img
            button.target = self
            button.action = #selector(handleStatusItemClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        self.statusItem = item

        let menu = NSMenu()
        let openItem = NSMenuItem(title: "Open HeyListen!", action: #selector(openPopoverFromMenu), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)
        menu.addItem(NSMenuItem.separator())
        let quitItem = NSMenuItem(title: "Quit HeyListen!", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        self.statusMenu = menu

        let pop = NSPopover()
        pop.contentSize = NSSize(width: MainView.popoverWidth, height: 420)
        pop.behavior = .transient
        pop.animates = true
        let hosting = NSHostingController(rootView: MainView(
            loungeClient: loungeClient,
            onContentSizeChange: { [weak self] size in self?.resizePopover(to: size) }
        ))
        // Sizing is driven manually (see resizePopover) instead of `.preferredContentSize`:
        // NSPopover animates preferred-size changes by moving its window while the content is
        // already laid out at the final size, which made tab switches slide/bounce.
        hosting.sizingOptions = []
        pop.contentViewController = hosting
        self.popover = pop
    }

    /// Resize the popover to fit its content in one step, without AppKit's resize animation.
    private func resizePopover(to size: CGSize) {
        guard let popover, size.width > 0, size.height > 0 else { return }
        let target = NSSize(width: ceil(size.width), height: ceil(size.height))
        guard abs(popover.contentSize.height - target.height) > 0.5
                || abs(popover.contentSize.width - target.width) > 0.5 else { return }
        let animated = popover.animates
        popover.animates = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            popover.contentSize = target
        }
        popover.animates = animated
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }
        if event.type == .rightMouseUp {
            if let menu = statusMenu, let button = statusItem?.button {
                statusItem?.menu = menu
                button.performClick(nil)
                statusItem?.menu = nil
            }
        } else {
            togglePopover()
        }
    }

    @objc private func openPopoverFromMenu() {
        guard let button = statusItem?.button, let popover = popover else { return }
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @objc private func quitApp() {
        AppLog.info("AppDelegate", "Quit selected from status bar menu")
        NSApp.terminate(nil)
    }

    @objc private func togglePopover() {
        guard let button = statusItem?.button, let popover = popover else { return }

        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
