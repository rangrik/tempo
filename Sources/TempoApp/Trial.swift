import Foundation

/// The parts of the trial that can be switched off in the menu, to feel the difference.
enum Trial: String, CaseIterable {
    case shrinks = "Shrink When Nothing Needs You", hidesDone = "Hide Finished Work", folds = "Fold When You Click Elsewhere"

    var isOn: Bool {
        get { !UserDefaults.standard.bool(forKey: "trialOff.\(self)") }
        nonmutating set { UserDefaults.standard.set(!newValue, forKey: "trialOff.\(self)") }
    }
}
