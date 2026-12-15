import AppKit
import PostiesKit
import SwiftUI

/// A sticky's window: borderless, so that it is a plain colored
/// rectangle with square corners, but able to become key, as a
/// borderless window otherwise cannot.
final class StickyWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }

  /// File > Close, and Cmd-W.  A window without a close button cannot be
  /// closed this way, so a borderless one has to say how.
  override func performClose(_ sender: Any?) {
    if delegate?.windowShouldClose?(self) ?? true { close() }
  }
}

/// One sticky's window, and its layout on this Mac.
///
/// A sticky with no `ref` is a draft: a new sticky whose note will be
/// made only once it has a title.  A draft saves no layout, as there is
/// no note to keep it for.
///
/// Sticky windows are made with AppKit rather than as a SwiftUI scene,
/// because nearly everything a sticky does is something SwiftUI offers
/// only per scene or not at all: an exact frame restored from the
/// database, floating per window, collapsing to the title bar, and being
/// reopened at launch without a view to do it from.  What is inside the
/// window is SwiftUI.
@MainActor @Observable
final class StickyWindowController: NSObject, NSWindowDelegate {
  static let titleBarHeight: CGFloat = 20
  static let defaultSize = CGSize(width: 240, height: 200)
  /// How opaque a translucent sticky is.
  static let translucentAlpha: CGFloat = 0.7

  private(set) var ref: StickyRef?
  var isDraft: Bool { ref == nil }
  /// The account a draft's note is to be made in, or nil for the default
  /// account.
  @ObservationIgnored var draftAccount: String?
  private(set) var layout: StickyLayout
  @ObservationIgnored let window: StickyWindow
  @ObservationIgnored private weak var model: AppModel?
  /// The editor in the window, whose unsaved edits must be saved before
  /// the window goes.
  @ObservationIgnored weak var editor: NoteEditor?
  /// Whether the body takes the cursor when the window first shows, as
  /// for a new sticky.
  @ObservationIgnored var focusesBody = false
  /// Set to ask the title bar to start renaming, as from the Sticky menu.
  var renameRequested = false
  @ObservationIgnored private var pendingSave: Task<Void, Never>?

  init(ref: StickyRef?, layout: StickyLayout, model: AppModel, cascadeIndex: Int) {
    self.ref = ref
    self.model = model
    var layout = layout
    let expanded = Self.placement(for: layout.frame, cascadeIndex: cascadeIndex)
    layout.frame = expanded
    self.layout = layout
    window = StickyWindow(
      contentRect: layout.isCollapsed ? Self.collapsed(expanded) : expanded,
      styleMask: layout.isCollapsed ? [.borderless] : [.borderless, .resizable],
      backing: .buffered,
      defer: false
    )
    super.init()

    window.isReleasedWhenClosed = false
    window.hasShadow = true
    window.minSize = CGSize(width: 120, height: Self.titleBarHeight)
    window.level = layout.isFloating ? .floating : .normal
    window.alphaValue = layout.isTranslucent ? Self.translucentAlpha : 1
    window.delegate = self
    let host = NSHostingView(rootView: StickyView(controller: self).environment(model))
    // The window's frame is the database's, not whatever SwiftUI would
    // like the content to be.
    host.sizingOptions = []
    window.contentView = host
  }

  func show() {
    window.makeKeyAndOrderFront(nil)
    // SwiftUI can focus the title field of a draft only from a hosting
    // view that is first responder.
    if isDraft { window.makeFirstResponder(window.contentView) }
  }

  func close() {
    window.close()
  }

  /// Makes a draft an ordinary sticky, now that its note exists, with the
  /// cursor in its body.
  func becomeSticky(_ ref: StickyRef) {
    focusesBody = true
    self.ref = ref
    save()
  }

  // MARK: - Collapsing, floating and translucency

  func toggleCollapsed() {
    guard let expanded = layout.frame else { return }
    layout.isCollapsed.toggle()
    if layout.isCollapsed {
      window.styleMask.remove(.resizable)
      window.setFrame(Self.collapsed(expanded), display: true, animate: true)
    } else {
      window.styleMask.insert(.resizable)
      window.setFrame(expanded, display: true, animate: true)
    }
    save()
  }

  func toggleFloating() {
    layout.isFloating.toggle()
    window.level = layout.isFloating ? .floating : .normal
    save()
  }

  func toggleTranslucent() {
    layout.isTranslucent.toggle()
    window.alphaValue = layout.isTranslucent ? Self.translucentAlpha : 1
    save()
  }

  func toggleMonospaced() {
    layout.isMonospaced.toggle()
    save()
  }

  // MARK: - NSWindowDelegate

  func windowDidMove(_ notification: Notification) {
    recordFrame()
  }

  func windowDidResize(_ notification: Notification) {
    recordFrame()
  }

  func windowDidBecomeKey(_ notification: Notification) {
    model?.frontSticky = self
  }

  func windowDidResignKey(_ notification: Notification) {
    if model?.frontSticky === self { model?.frontSticky = nil }
  }

  func windowWillClose(_ notification: Notification) {
    if model?.frontSticky === self { model?.frontSticky = nil }
    pendingSave?.cancel()
    let editor = editor
    Task { await editor?.flush() }
    model?.stickyDidClose(self)
  }

  /// Takes the window's frame as the expanded frame.  While collapsed,
  /// the window is the expanded frame's top strip, so only its top-left
  /// corner moves; the expanded height is kept.
  private func recordFrame() {
    let frame = window.frame
    if layout.isCollapsed, let expanded = layout.frame {
      layout.frame = CGRect(
        x: frame.minX, y: frame.maxY - expanded.height,
        width: frame.width, height: expanded.height
      )
    } else {
      layout.frame = frame
    }
    save()
  }

  /// Saves the layout once moving or resizing has paused, rather than on
  /// every step of a drag.
  private func save() {
    pendingSave?.cancel()
    guard let ref else { return }
    let layout = layout
    pendingSave = Task { [weak model] in
      try? await Task.sleep(for: .milliseconds(300))
      guard !Task.isCancelled else { return }
      await model?.saveLayout(layout, of: ref)
    }
  }

  // MARK: - Geometry

  static func collapsed(_ expanded: CGRect) -> CGRect {
    CGRect(
      x: expanded.minX, y: expanded.maxY - titleBarHeight,
      width: expanded.width, height: titleBarHeight
    )
  }

  /// Where a sticky goes: where it was, if that is still on a screen, or
  /// otherwise near the top left of the main screen, stepped down and
  /// right by `cascadeIndex` so that new stickies don't hide each other.
  static func placement(for saved: CGRect?, cascadeIndex: Int) -> CGRect {
    if let saved, NSScreen.screens.contains(where: { $0.visibleFrame.intersects(saved) }) {
      return saved
    }
    let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1024, height: 768)
    let step = CGFloat(cascadeIndex % 10) * 24
    return CGRect(
      x: screen.minX + 60 + step,
      y: screen.maxY - 60 - step - defaultSize.height,
      width: defaultSize.width,
      height: defaultSize.height
    )
  }
}
