import SwiftUI

struct WorkoutSourceView: View {
  @Environment(AppModel.self) private var model

  static var footer: LocalizedStringKey {
    "When workouts from different apps overlap, Automatic keeps the one from Apple Watch, then the one with the most total workout time. If you choose a source, Vital Courier keeps its workout when it has one, then the same fallback. Workouts that don't overlap are always kept. Your JSON and CSV files keep every workout. Changing this rebuilds affected daily notes."
  }

  var body: some View {
    let sources = model.workoutSources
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
            Text("Workout source couldn’t be saved").font(.headline).foregroundStyle(Color.vcPrimaryText)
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
    .navigationTitle("Workout source")
    .navigationBarTitleDisplayMode(.inline)
    .task { await sources.load() }
  }
}
