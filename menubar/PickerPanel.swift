import SwiftUI

final class PickerPanel: NSPopover, NSPopoverDelegate {
    private var keyMonitor: Any?
    var isVisible: Bool { isShown }
    var frame: NSRect { contentViewController?.view.window?.frame ?? .zero }

    override init() {
        super.init()
        delegate = self
        behavior = .transient
        animates = false
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }

    static func shouldCopy(_ key: UInt16, modifiers: NSEvent.ModifierFlags, composing: Bool) -> Bool {
        (key == 36 || key == 76) && !composing &&
            modifiers.intersection([.command, .control, .option, .shift]).isEmpty
    }

    func popoverDidClose(_ notification: Notification) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private func handleReturn(in controller: NSViewController, picker: MenuPicker) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        // Only intercept Return in this popover. Leave composition to the input method.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak controller] event in
            guard let self, self.isShown, let host = controller?.view.window,
                  event.window === host || (event.window == nil && host.isKeyWindow) else { return event }
            let composing = (host.firstResponder as? NSTextView)?.hasMarkedText() ?? false
            guard Self.shouldCopy(event.keyCode, modifiers: event.modifierFlags, composing: composing)
            else { return event }
            if !event.isARepeat { picker.commit(picker.model.selected) }
            return nil
        }
    }

    static func placement(anchor: NSRect, visible: NSRect) -> NSRect {
        let bounds = visible.insetBy(dx: 6, dy: 6)
        let width = min(bounds.width, 440)
        let top = anchor.minY >= visible.maxY - 80 ? min(bounds.maxY, anchor.minY - 6) : bounds.maxY
        let height = min(474, top - bounds.minY)
        let x = min(max(bounds.minX, floor(anchor.midX - width / 2)), bounds.maxX - width)
        return NSRect(x: x, y: top - height, width: width, height: height)
    }

    func present(_ view: MenuPicker, from button: NSStatusBarButton) {
        guard let window = button.window else { return }
        let point = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) })
                ?? window.screen ?? NSScreen.main else { return }
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        // A mirrored or hidden status item may report a window below the screen.
        let valid = window.screen == screen && anchor.minY >= screen.visibleFrame.maxY - 80
        let target = valid ? anchor : NSRect(x: point.x, y: screen.frame.maxY - button.bounds.height,
                                             width: 0, height: button.bounds.height)
        let rect = Self.placement(anchor: target, visible: screen.visibleFrame)
        let size = NSSize(width: rect.width, height: max(180, min(rect.height, screen.visibleFrame.height - 50)))
        let controller = NSHostingController(rootView: view.frame(width: size.width, height: size.height))
        contentViewController = controller
        contentSize = size
        NSApp.activate()
        show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        controller.view.window?.makeKey()
        if isShown { handleReturn(in: controller, picker: view) }
        DispatchQueue.main.async { [weak self, weak controller] in
            guard let self, self.isShown, let popup = controller?.view.window,
                  self.contentViewController === controller else { return }
            let bounds = screen.visibleFrame.insetBy(dx: 4, dy: 4)
            guard !valid || !bounds.contains(popup.frame) else { return }
            let x = max(bounds.minX, min(target.midX - popup.frame.width / 2, bounds.maxX - popup.frame.width))
            let y = max(bounds.minY, min(target.minY, bounds.maxY) - popup.frame.height)
            popup.setFrameOrigin(NSPoint(x: x, y: y))
        }
    }
}
