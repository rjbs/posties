import PostiesUI
import SwiftUI

@main
struct PostiesApp: App {
  @NSApplicationDelegateAdaptor(PostiesAppDelegate.self) private var delegate

  var body: some Scene {
    PostiesScenes(model: delegate.model)
  }
}
