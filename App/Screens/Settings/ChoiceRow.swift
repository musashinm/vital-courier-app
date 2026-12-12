import SwiftUI

struct ChoiceRow: View {
  /// Fixed text ("Automatic") is localized; a source name from Health is shown exactly as saved, never looked up as a key.
  let title: Text
  let isSelected: Bool
  let isSaving: Bool
  let action: () -> Void

  init(title: LocalizedStringKey, isSelected: Bool, isSaving: Bool, action: @escaping () -> Void) {
    self.init(label: Text(title), isSelected: isSelected, isSaving: isSaving, action: action)
  }

  init(verbatim name: String, isSelected: Bool, isSaving: Bool, action: @escaping () -> Void) {
    self.init(label: Text(verbatim: name), isSelected: isSelected, isSaving: isSaving, action: action)
  }

  private init(label: Text, isSelected: Bool, isSaving: Bool, action: @escaping () -> Void) {
    self.title = label
    self.isSelected = isSelected
    self.isSaving = isSaving
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      HStack {
        title.foregroundStyle(Color.vcPrimaryText)
        Spacer()
        if isSelected && isSaving {
          ProgressView()
        }
        if isSelected {
          Image(systemName: "checkmark").foregroundStyle(Color.vcAccent)
        }
      }
      .frame(minHeight: 44)
    }
    .disabled(isSaving)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}
