// SettingRows.swift
// Layer: UI / Settings. The two reusable row layouts of Settings: `SettingRow` (title and caption on
// the left, a small control on the right) and `SettingBlock` (a wide control under the title). Used by
// SettingsView and by the Accounts, Analytics and Updates settings sections.
import SwiftUI

/// A title (and optional caption) on the left, a small control on the right (steppers, switch).
/// Not private: the Accounts, Analytics and Updates sections use it too.
struct SettingRow<Control: View>: View {
    let title: String
    let caption: String?
    private let control: Control

    init(title: String, caption: String?, @ViewBuilder control: () -> Control) {
        self.title = title
        self.caption = caption
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typo.body)
                    .foregroundStyle(Tk.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let caption = caption {
                    Text(caption)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control
        }
        .padding(Sp.rowH)
    }
}

/// A title and caption with a wide control underneath (the segmented choices need the full width).
struct SettingBlock<Control: View>: View {
    let title: String
    let caption: String?
    private let control: Control

    init(title: String, caption: String?, @ViewBuilder control: () -> Control) {
        self.title = title
        self.caption = caption
        self.control = control()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typo.body)
                    .foregroundStyle(Tk.text)
                if let caption = caption {
                    Text(caption)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            control
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Sp.rowH)
    }
}
