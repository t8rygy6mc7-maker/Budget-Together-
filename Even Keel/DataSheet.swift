import SwiftUI

// MARK: - Your data
//
// The screen that makes the privacy promise real rather than rhetorical. An app
// that keeps everything on your device has to also let you take it away and
// destroy it — otherwise "we never see your data" just means "you can't leave".
//
// Both halves live here, together and on purpose: seeing "export" immediately
// above "delete everything" is the nudge that stops someone wiping a year of
// entries they hadn't backed up.

struct DataSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var lock = AppLock.shared

    @State private var file: AppModel.ExportFile?
    @State private var confirming = false
    @State private var typed = ""
    /// Set when `eraseEverything` couldn't confirm the on-disk files were
    /// actually gone. The rows are cleared either way, but this is the one
    /// promise on this screen that's worth telling the truth about even when
    /// the truth is worse than "done".
    @State private var eraseFailed = false
    /// Why iCloud couldn't be cleared, when it couldn't. Nothing has been
    /// deleted in that case, here or there.
    @State private var cloudFailure: String?
    /// The erase is in flight. Clearing iCloud is a round trip, and a second
    /// tap in the middle of one has nothing useful to do.
    @State private var erasing = false
    @FocusState private var confirmFocused: Bool

    /// Typed rather than tapped. A destructive-role button in a dialog is one
    /// stray tap away; a word you have to spell is not.
    private static let phrase = String(localized: "DELETE", comment: "Typed in capitals to confirm deleting everything")

    var body: some View {
        Page(title: "Your data",
             subtitle: "All of it is on this phone. Here's how to take it with you, or get rid of it.",
             displayMode: .inline, surface: .sheet) {
            VStack(alignment: .leading, spacing: 0) {
                promise
                privacyPolicyLink
                syncSection
                lockSection
                exportSection
                deleteSection
            }
        }
        .sheet(item: $file) { ShareSheet(url: $0.url) }
    }

    // MARK: Sections

    private var privacyPolicyLink: some View {
        Link(destination: URL(string: "https://t8rygy6mc7-maker.github.io/budget-together/privacy/")!) {
            HStack(spacing: 12) {
                Text("Privacy Policy")
                    .appFont(14, weight: .semibold)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right.square")
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Palette.teal)
            .padding(.horizontal, Space.md)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .card()
        .padding(.bottom, Space.lg)
    }

    private var promise: some View {
        let footprint = model.dataFootprint
        return HStack(spacing: 12) {
            Image(systemName: "iphone.gen3")
                .appFont(15, weight: .semibold)
                .foregroundStyle(Palette.teal)
                .frame(width: 34, height: 34)
                .background(Palette.teal.opacity(0.16),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(String(localized: "\(footprint.entries) entries")) across \(String(localized: "\(footprint.months) months"))")
                    .appFont(13.5, weight: .semibold)
                // This line used to say the data had never been sent anywhere,
                // full stop. With iCloud mirroring that is simply untrue, and a
                // false promise on the privacy screen is worse than no promise
                // at all — so it now describes whichever is actually the case.
                Text(model.cloudStatus.isLeavingTheDevice
                     ? "No account to make, no server of ours, no analytics. Your budget goes to your own iCloud and nowhere else."
                     : "No account, no server, no analytics. Nothing here has ever been sent anywhere.")
                    .appFont(11.5).foregroundStyle(Palette.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.md).padding(.vertical, Space.sm)
        .card()
        .padding(.bottom, Space.lg)
    }

    /// Whether the budget is actually syncing — which is not the same question
    /// as whether the app was built to sync, and is invisible everywhere else.
    private var syncSection: some View {
        let status = model.cloudStatus
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle("iCloud")

            HStack(alignment: .top, spacing: 12) {
                Image(systemName: status.symbol)
                    .appFont(15, weight: .semibold)
                    .foregroundStyle(status.tint)
                    .frame(width: 34, height: 34)
                    .background(status.tint.opacity(0.16),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.title).appFont(13.5, weight: .semibold)
                    Text(status.detail)
                        .appFont(11.5).foregroundStyle(Palette.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.md).padding(.vertical, Space.sm)
            .card()
            .accessibilityElement(children: .combine)
        }
        .padding(.bottom, 26)
        .task { await model.refreshCloudStatus() }
    }

    /// The gate in front of the app. Off by default — see `AppLock` for why,
    /// and for the limits of what it covers.
    private var lockSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Lock")

            Toggle(isOn: Binding(get: { lock.isEnabled },
                                 set: { wantsOn in
                Task {
                    if wantsOn { await lock.enable() } else { lock.disable() }
                }
            })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Open this budget with \(AppLock.biometryName)")
                        .appFont(13.5, weight: .semibold)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(lock.isEnabled
                         ? "On. Asked at launch, and again after the app has been away for a minute."
                         : "Off. Anyone holding this phone unlocked can open the app and read everything in it.")
                        .appFont(11.5).foregroundStyle(Palette.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .disabled(lock.isAuthenticating)
            .padding(.horizontal, Space.md).padding(.vertical, Space.sm)
            .card()

            if let failure = lock.failure {
                Text(failure)
                    .appFont(11.5)
                    .foregroundStyle(Palette.over)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // The same instinct as the export note above: say what the thing
            // doesn't do, while it's being switched on, rather than let someone
            // infer a stronger promise from a lock icon.
            Text("This is a door on the app, not a second lock on the data. It stops someone who picks up your unlocked phone. The file underneath is encrypted with your device passcode either way.")
                .appFont(11)
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 26)
        // A message from a previous visit is about an attempt that's long over.
        .onDisappear { lock.clearFailure() }
    }

    private var exportSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Take it with you")

            exportRow(
                title: "Spreadsheet (CSV)",
                detail: "One row per transaction. Opens in Numbers, Excel, anything.",
                symbol: "tablecells",
                action: { file = model.exportCSV() }
            )

            exportRow(
                title: "Everything (JSON)",
                detail: "A complete backup: categories, limits, people, templates, the lot. Keep it somewhere safe.",
                symbol: "curlybraces",
                action: { file = model.exportJSON() }
            )

            Text("Both are written to a temporary file and handed to the share sheet. Where they go from there is entirely your call.")
                .appFont(11)
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)

            privateNote
        }
        .padding(.bottom, 26)
    }

    /// The one place the "private stays on this device" promise can be handed
    /// out of the app's control. The file keeps private entries — dropping rows
    /// would make it a bad backup — so this says plainly that it does, while
    /// the user still has the choice of who to send it to.
    @ViewBuilder
    private var privateNote: some View {
        let count = model.privateEntryCount
        if count > 0 {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "lock.fill")
                    .appFont(10, weight: .semibold)
                    .foregroundStyle(Palette.moodJoy)
                    .padding(.top, 1)
                Text("\(count) private entries will be in the file, marked private. Nobody else has seen them so far. Sharing the file is the moment that changes.")
                    .appFont(11)
                    .foregroundStyle(Palette.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 2)
            .accessibilityElement(children: .combine)
        }
    }

    private func exportRow(title: LocalizedStringResource, detail: LocalizedStringResource, symbol: String,
                           action: @escaping () -> Void) -> some View {
        Button {
            Haptics.saved()
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .appFont(15, weight: .semibold)
                    .foregroundStyle(Palette.teal)
                    .frame(width: 34, height: 34)
                    .background(Palette.teal.opacity(0.16),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).appFont(14, weight: .semibold)
                    Text(detail)
                        .appFont(11.5).foregroundStyle(Palette.sub)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "square.and.arrow.up")
                    .appFont(13, weight: .semibold)
                    .foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, Space.md).padding(.vertical, Space.sm)
            .card()
        }
        .buttonStyle(.plain)
    }

    private var deleteSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Delete everything")

            if confirming {
                confirmation
            } else {
                Button {
                    withAppAnimation(.easeInOut(duration: 0.2)) { confirming = true }
                    confirmFocused = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "trash")
                            .appFont(15, weight: .semibold)
                            .foregroundStyle(Palette.over)
                            .frame(width: 34, height: 34)
                            .background(Palette.over.opacity(0.16),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Delete everything").appFont(14, weight: .semibold)
                            Text(model.cloudStatus.isLeavingTheDevice
                                 ? "Every entry, person, category and limit, on this phone and in your iCloud. There is no undo."
                                 : "Every entry, person, category and limit. There is no undo and no copy anywhere else.")
                                .appFont(11.5).foregroundStyle(Palette.sub)
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Space.md).padding(.vertical, Space.sm)
                    .card()
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var confirmation: some View {
        let footprint = model.dataFootprint
        let matches = typed.trimmingCharacters(in: .whitespaces).uppercased() == Self.phrase.uppercased()
        return VStack(alignment: .leading, spacing: 12) {
            let entries = String(localized: "\(footprint.entries) entries")
            let people = String(localized: "\(footprint.people) people")
            // With mirroring on there *is* a copy elsewhere, and it has to go
            // too, along with everybody's access to a budget this account
            // shared out. A budget someone else owns is only left.
            Text(model.cloudStatus.isLeavingTheDevice
                 ? "This deletes \(entries) and \(people) from this phone and from your iCloud, so it goes from your other devices too. A budget you've shared stops being shared; one you were invited into is left, not deleted. None of it can be undone."
                 : "This deletes \(entries) and \(people) from this phone. It cannot be undone, and there is no copy on a server to restore from. That's the whole point of the app.")
                .appFont(12.5)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)

            if footprint.entries > 0 {
                Text("Export first if you might want any of it later.")
                    .appFont(11.5)
                    .foregroundStyle(Palette.moodJoy)
            }

            Text("Type \(Self.phrase) to confirm")
                .appFont(11.5, weight: .semibold)
                .foregroundStyle(Palette.sub)

            TextField("", text: $typed,
                      prompt: Text(Self.phrase).foregroundStyle(Palette.muted))
                .focused($confirmFocused)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
                .appFont(15, weight: .semibold, design: .monospaced)
                .padding(.horizontal, Space.md).padding(.vertical, Space.sm)
                .fieldBackground()
                .accessibilityLabel("Type \(Self.phrase) to confirm deletion")

            if eraseFailed {
                eraseFailureNotice
            }
            if let cloudFailure {
                notice("Nothing was deleted. iCloud has a copy of this budget, and it couldn't be reached to remove it. Deleting only what's on this phone would let it come straight back. Try again when you're online. (\(cloudFailure))")
            }

            Button {
                Haptics.warned()
                eraseFailed = false
                cloudFailure = nil
                erasing = true
                Task {
                    let outcome = await model.eraseEverything()
                    erasing = false
                    switch outcome {
                    case .erased:
                        dismiss()
                    case .filesRemain:
                        // The entries are gone from the app either way — this
                        // is about the file behind them, which couldn't be
                        // confirmed removed. Staying open and saying so beats
                        // a reassuring dismiss over a promise that may not hold.
                        Haptics.warned()
                        eraseFailed = true
                    case .cloudUnreachable(let why):
                        Haptics.warned()
                        cloudFailure = why
                    }
                }
            } label: {
                Text(erasing ? "Deleting…" : "Delete everything")
                    .appFont(15, weight: .bold)
                    .frame(maxWidth: .infinity).padding(15)
                    .foregroundStyle(matches ? .white : Palette.muted)
                    .background(matches ? AnyShapeStyle(Palette.over)
                                        : AnyShapeStyle(Palette.chip))
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .disabled(!matches || erasing)

            Button {
                withAppAnimation(.easeInOut(duration: 0.2)) {
                    confirming = false
                    typed = ""
                }
            } label: {
                Text("Keep my data")
                    .appFont(14, weight: .semibold)
                    .foregroundStyle(Palette.chipText)
                    .frame(maxWidth: .infinity).padding(13)
                    .fieldBackground()
            }
        }
        .padding(Space.md)
        .card(border: Palette.over.opacity(0.4))
    }

    /// Shown when the on-disk file couldn't be confirmed gone. Everything is
    /// already cleared from the app itself — this is only about the bytes
    /// behind it — so the honest fix is the one place that's guaranteed to
    /// work regardless of what went wrong here: removing the app.
    private var eraseFailureNotice: some View {
        notice("Your entries are cleared from the app, but the file on this phone couldn't be confirmed fully removed. Deleting the app itself guarantees it's gone.")
    }

    private func notice(_ text: LocalizedStringResource) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .appFont(11, weight: .semibold)
                .foregroundStyle(Palette.over)
                .padding(.top, 1)
            Text(text)
                .appFont(11.5)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Share sheet

/// Thin wrapper over `UIActivityViewController`. `ShareLink` would do for a
/// single known file, but the URL here is produced on tap rather than known up
/// front, so the sheet is presented imperatively instead.
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

#Preview {
    DataSheet()
        .environmentObject(AppModel.preview)
        .preferredColorScheme(.dark)
}
