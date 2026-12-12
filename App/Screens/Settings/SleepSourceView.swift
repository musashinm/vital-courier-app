import SwiftUI

struct SleepSourceView: View {
  @Environment(AppModel.self) private var model

  static var footer: LocalizedStringKey {
    "Automatic uses Apple Watch when it has data, then the source with the most asleep time. If you choose a source, Vital Courier uses it when available, then the same fallback. Changing this rebuilds affected daily notes."
  }

  var body: some View {
    let sources = model.sleepSources
    List {
      Section {
        ChoiceRow(title: "Automatic", isSelected: sources.selected == nil, isSaving: sources.isSaving) {
          sources.choose(nil)
        }
        ForEach(sources.names, id: \.self) { name in
          ChoiceRow(verbatim: name, isSelected: sources.selected == name, isSaving: sources.isSaving) {
            sources.choose(name)
          }
        }
      } footer: {
        Text(Self.footer).foregroundStyle(Color.vcTertiaryText)
      }
      if let saveError = sources.saveError {
        Section {
          SymbolTextRow {
            SymbolImage("exclamationmark.circle.fill", size: SymbolSize.status, color: .vcError)
              .accessibilityHidden(true)
            Text("Sleep source couldn’t be saved").font(.headline).foregroundStyle(Color.vcPrimaryText)
          }
          .accessibilityElement(children: .combine)
          ErrorTextView(text: saveError)
        }
      }
      if let loadError = sources.loadError {
        Section { ErrorTextView(text: loadError) }
      }
    }
    .listStyle(.insetGrouped)
    .navigationTitle("Sleep source")
    .navigationBarTitleDisplayMode(.inline)
    .task { await sources.load() }
  }
}
