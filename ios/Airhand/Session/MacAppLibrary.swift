import SwiftUI

struct RunningMacApp: Identifiable {
    let id: Int
    let title: String
    let bundle: String
    let active: Bool
    let icon: UIImage?

    init?(_ row: JSON) {
        guard let app = row.obj("app"), let id = row.int("id"),
              let bundle = app.str("bundle"), !bundle.isEmpty,
              let title = row.str("title"), !title.isEmpty else { return nil }
        self.id = id
        self.title = title
        self.bundle = bundle
        active = app.bool("active")
        icon = app.str("icon").flatMap { Data(base64Encoded: $0) }.flatMap { UIImage(data: $0) }
    }

    static func visible(_ apps: [Self], query: String, pins: [String]) -> [Self] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return apps.filter { q.isEmpty || $0.title.localizedStandardContains(q) }
            .sorted { a, b in
                let left = pins.firstIndex(of: a.bundle) ?? Int.max
                let right = pins.firstIndex(of: b.bundle) ?? Int.max
                if left != right { return left < right }
                if a.active != b.active { return a.active }
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
    }
}

struct MacAppLibrary: View {
    let session: RemoteSession
    let close: () -> Void
    private static let key = "airhand.pinnedMacApps"
    @State private var pins = UserDefaults.standard.stringArray(forKey: Self.key) ?? []
    @State private var query = ""
    @State private var timedOut = false
    @State private var attempt = 0

    private func refresh() {
        attempt += 1
        timedOut = false
        session.requestMacApps()
    }

    var body: some View {
        let apps = RunningMacApp.visible(session.macApps, query: query, pins: pins)
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    Image(systemName: "magnifyingglass")
                    TextField(L.t("app_search"), text: $query)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .foregroundStyle(Theme.text)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .accessibilityLabel(L.t("app_clear"))
                    }
                }
                .foregroundStyle(Theme.sub)
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(Theme.cardHi, in: RoundedRectangle(cornerRadius: 14))

                if session.macAppState == "waiting" && !timedOut {
                    Spacer()
                    ProgressView()
                    Spacer()
                } else if timedOut || session.macAppState == "failed" {
                    Spacer()
                    Text(L.t("app_switch_failed")).foregroundStyle(Theme.sub).multilineTextAlignment(.center)
                    Button(L.t("retry"), action: refresh)
                    Spacer()
                } else if apps.isEmpty {
                    Spacer()
                    Text(L.t("app_empty")).foregroundStyle(Theme.sub)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 285), spacing: 10)], spacing: 10) {
                            ForEach(apps) { app in row(app) }
                        }
                    }.scrollDismissesKeyboard(.interactively)
                }
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.bg)
            .navigationTitle(L.t("running_mac_apps"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("close"), action: close)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(action: refresh) { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel(L.t("app_refresh"))
                    .disabled(session.macAppState == "waiting" && !timedOut)
                }
            }
        }
        .tint(Theme.c3)
        .onChange(of: session.macAppState) { _, state in
            if state == "active" { close() }
        }
        .onChange(of: session.canSwitchApps) { _, allowed in if !allowed { close() } }
        .task(id: session.macAppState == "waiting" ? attempt : nil) {
            timedOut = false
            guard session.macAppState == "waiting" else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { timedOut = true }
        }
    }

    private func row(_ app: RunningMacApp) -> some View {
        let pinned = pins.contains(app.bundle)
        return HStack(spacing: 0) {
            Button {
                session.requestMacApps(selecting: app.id)
            } label: {
                HStack(spacing: 12) {
                    if let icon = app.icon {
                        Image(uiImage: icon).resizable().scaledToFit().frame(width: 38, height: 38)
                    } else {
                        Image(systemName: "macwindow").frame(width: 38, height: 38).foregroundStyle(Theme.sub)
                    }
                    Text(app.title).font(.body.weight(.medium)).foregroundStyle(Theme.text).lineLimit(1)
                    Spacer(minLength: 0)
                    if app.active {
                        Circle().fill(Theme.good).frame(width: 8, height: 8)
                            .accessibilityLabel(L.t("app_active"))
                    }
                }
                .padding(.leading, 12).frame(minHeight: 62).contentShape(Rectangle())
            }
            Button {
                if pinned { pins.removeAll { $0 == app.bundle } }
                else { pins.append(app.bundle) }
                UserDefaults.standard.set(pins, forKey: Self.key)
            } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
                    .foregroundStyle(pinned ? Theme.c3 : Theme.sub)
                    .frame(width: 48, height: 58).contentShape(Rectangle())
            }.accessibilityLabel(L.t(pinned ? "app_unpin" : "app_pin") + " " + app.title)
        }
        .buttonStyle(.plain)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }
}
