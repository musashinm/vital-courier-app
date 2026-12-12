import Foundation
import Observation
import VitalCourierCore

/// Settings → Workout source (spec, Settings: Workout source). nil means Automatic.
@MainActor @Observable
final class WorkoutSourceModel {
  let environment: AppEnvironment
  var names: [String] = []
  var selected: String?
  var isSaving = false
  var saveError: String?
  var loadError: String?
  /// Called after a choice is saved, to start a run that rewrites the affected notes.
  var onSaved: () -> Void = {}
  /// Bumped when a choice starts and when its save finishes. A load that started before either must not overwrite the choice.
  private var choiceGeneration = 0

  init(environment: AppEnvironment) {
    self.environment = environment
  }

  var selectedDisplayName: String {
    selected ?? String(localized: "Automatic")
  }

  func load() async {
    let environment = self.environment
    let generation = choiceGeneration
    do {
      let (sourceNames, preference) = try await Task.detached {
        let store = try environment.readyStore()
        return (try store.workoutSourceNames(), try store.workoutSourcePreference())
      }.value
      // A saved choice stays listed even after Clear local copy removed its samples.
      let appliesPreference = generation == choiceGeneration && !isSaving
      let listedChoice = appliesPreference ? preference : selected
      names = Self.listing(sourceNames, including: listedChoice)
      if appliesPreference { selected = preference }
      loadError = nil
    } catch {
      loadError = String(describing: error)
    }
  }

  private static func listing(_ names: [String], including choice: String?) -> [String] {
    guard let choice, !names.contains(choice) else { return names }
    // The same order as `LocalStore.workoutSourceNames()`: case-insensitive, then plain `<` on a case-only tie.
    return (names + [choice]).sorted {
      let order = $0.caseInsensitiveCompare($1)
      return order == .orderedSame ? $0 < $1 : order == .orderedAscending
    }
  }

  /// The checkmark moves at once; on failure it moves back and the real error shows.
  func choose(_ choice: String?) {
    guard choice != selected, !isSaving else { return }
    let previous = selected
    choiceGeneration += 1
    selected = choice
    isSaving = true
    saveError = nil
    let environment = self.environment
    Task {
      do {
        try await environment.setWorkoutSourcePreference(choice)
        choiceGeneration += 1
        isSaving = false
        onSaved()
      } catch {
        selected = previous
        names = Self.listing(names, including: previous)
        choiceGeneration += 1
        isSaving = false
        saveError = String(describing: error)
      }
    }
  }
}
