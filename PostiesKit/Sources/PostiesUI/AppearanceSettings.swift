import AppKit
import SwiftUI

/// The appearance pane of Settings: the typeface and size of every
/// sticky's text.
struct AppearanceSettings: View {
  @Environment(AppModel.self) private var model

  private static let families = NSFontManager.shared.availableFontFamilies.sorted()

  var body: some View {
    @Bindable var model = model
    Form {
      Picker("Typeface", selection: $model.fontFamily) {
        Text("System").tag(String?.none)
        Divider()
        ForEach(Self.families, id: \.self) { family in
          Text(family).tag(String?.some(family))
        }
      }
      LabeledContent("Size") {
        HStack {
          TextField("Size", value: $model.fontSize, format: .number)
            .labelsHidden()
            .frame(width: 48)
          Stepper("Size", value: $model.fontSize, in: 8...48, step: 1)
            .labelsHidden()
        }
      }
      Section("Preview") {
        Text("The quick brown fox jumps over the lazy dog.")
          .font(Font(model.textFont))
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(8)
          .background(Color(hex: 0xFEF49C))
          .foregroundStyle(.black)
      }
    }
    .formStyle(.grouped)
    .frame(width: 440)
  }
}
