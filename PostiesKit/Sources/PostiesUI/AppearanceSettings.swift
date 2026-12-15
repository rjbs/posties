import AppKit
import SwiftUI

/// The appearance pane of Settings: the size of every sticky's text,
/// shown in both the proportional face and the monospaced one a sticky
/// can be switched to.
struct AppearanceSettings: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var model = model
    Form {
      LabeledContent("Text size") {
        HStack {
          TextField("Text size", value: $model.fontSize, format: .number)
            .labelsHidden()
            .frame(width: 48)
          Stepper("Text size", value: $model.fontSize, in: 8...48, step: 1)
            .labelsHidden()
        }
      }
      Section("Preview") {
        preview(monospaced: false)
        preview(monospaced: true)
      }
    }
    .formStyle(.grouped)
    .frame(width: 440)
  }

  private func preview(monospaced: Bool) -> some View {
    Text("The quick brown fox jumps over the lazy dog.")
      .font(Font(model.textFont(monospaced: monospaced)))
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(8)
      .background(Color(hex: 0xFEF49C))
      .foregroundStyle(.black)
  }
}
