import AppKit
import SwiftUI

/// The app delegate, which owns the model so that it can tell the model
/// when the app is quitting.
@MainActor
public final class PostiesAppDelegate: NSObject, NSApplicationDelegate {
  public let model = AppModel()

  override public init() {}

  public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    model.isTerminating = true
    return .terminateNow
  }
}

/// Every scene Posties has: the notes list, a window per sticky, and the
/// account settings.
public struct PostiesScenes: Scene {
  let model: AppModel

  public init(model: AppModel) {
    self.model = model
  }

  public var body: some Scene {
    Window("Notes", id: "notes") {
      NotesView()
        .environment(model)
    }
    .commands {
      // A sticky is opened for a note, never empty, so there is no
      // File > New Window.
      CommandGroup(replacing: .newItem) {}
    }

    WindowGroup("Sticky", for: StickyRef.self) { $ref in
      StickyView(ref: ref)
        .environment(model)
    }
    // Posties reopens stickies itself, from the database, so that the
    // set open survives however the app last quit.
    .restorationBehavior(.disabled)
    .defaultSize(width: 240, height: 200)

    Settings {
      AccountsSettings()
        .environment(model)
    }
  }
}
