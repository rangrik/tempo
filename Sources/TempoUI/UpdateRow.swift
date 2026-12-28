import SwiftUI

/// Where a new version of Tempo stands.
public enum Update: Equatable {
    /// "0.2"
    case ready(String)
    case installing
    /// Why it didn't work.
    case failed(String)
}

/// The rail's last line, only while there is a new version.
struct UpdateRow: View {
    let update: Update
    let install: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(line).font(Theme.small).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let button { Press(button, action: install) }
        }
        .frame(minHeight: Theme.target)
        .padding(.leading, 10)
        .padding(.top, 4)
    }

    private var line: String {
        switch update {
        case .ready: "A new version of Tempo is ready."
        case .installing: "Updating. Tempo will close and open again by itself."
        case .failed(let why): "Tempo didn't update. \(why)"
        }
    }

    private var button: String? {
        switch update {
        case .ready: "Update"
        case .installing: nil
        case .failed: "Try again"
        }
    }
}
