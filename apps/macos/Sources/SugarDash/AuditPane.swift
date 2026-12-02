import SwiftUI

// MARK: - Audit / observed AIBOM pane

/// Audit parity: observed runtime inventory from `GET /api/aibom` plus its
/// coverage snapshot and limitations. Deliberately explicit that this is not a
/// complete AIBOM. The audit-package download is not implemented in SugarDash;
/// use the web Mission Control deep link for that flow.
struct AuditPane: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .navigationTitle("Audit")
        .task { await model.runAuditRefreshLoop() }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Audit / observed AIBOM")
                    .font(.title3.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if model.aibomLoading {
                ProgressView().controlSize(.small)
            }
            Button {
                model.refreshAudit()
            } label: {
                Label("Refresh audit", systemImage: "arrow.clockwise")
            }
            .help("Reload the observed inventory")
            Button {
                if let url = model.webUIURL { openURL(url) }
            } label: {
                Label("Open in Web UI", systemImage: "safari")
            }
            .disabled(model.webUIURL == nil)
            .help("Open the browser Mission Control for audit-package download and review")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var subtitle: String {
        if model.aibomUnavailable {
            return "Observed runtime inventory · unavailable on this server"
        }
        if let fetched = model.aibomFetchedAt {
            return "Observed runtime inventory · updated \(TaskFormat.relative(fetched))"
        }
        return "Observed runtime inventory from the event spine · not a complete AIBOM"
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if let report = model.aibom {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    summaryCards(report)
                    caveat
                    if report.truncated {
                        Text("Inventory truncated at \(report.componentLimit) components; evidence links and scope are in the web UI.")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    coverageSection(report)
                    componentsSection(report)
                    limitationsSection(report)
                    webUINote
                }
                .padding(16)
            }
        } else if model.aibomUnavailable {
            unavailableState
        } else if let error = model.aibomError {
            errorState(error)
        } else {
            loadingState
        }
    }

    private func summaryCards(_ report: AibomReport) -> some View {
        HStack(spacing: 10) {
            statCard("components", "\(report.components.count)", "shippingbox")
            statCard("events scanned", "\(report.eventsScanned)", "list.bullet.rectangle")
            statCard("harnesses", "\(report.coverage.byHarness.count)", "point.3.connected.trianglepath.dotted")
            statCard("schema", report.schema, "chevron.left.forwardslash.chevron.right")
        }
    }

    private func statCard(_ label: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(label, systemImage: icon)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.secondary.opacity(0.06)))
    }

    private var caveat: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill").foregroundStyle(.orange)
            Text("Observed runtime inventory only — **not a complete AIBOM**. Models, harnesses, tools, MCP servers and artifacts are derived from telemetry that reached the event spine; there is no declared inventory, model weights, training data, licenses or suppliers here.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.orange.opacity(0.08)))
    }

    private func coverageSection(_ report: AibomReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Coverage snapshot")
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 6) {
                ForEach(report.coverage.byHarness.sorted(by: { $0.key < $1.key }), id: \.key) { item in
                    Text("\(item.key) · \(item.value)")
                        .font(.caption2)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.10)))
                }
                if report.coverage.byHarness.isEmpty {
                    Text("No harness events recorded")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 6) {
                ForEach(report.coverage.byFidelity.sorted(by: { $0.key < $1.key }), id: \.key) { item in
                    Text("\(item.key) · \(item.value)")
                        .font(.caption2)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.10)))
                }
                if report.coverage.byFidelity.isEmpty {
                    Text("No fidelity telemetry recorded")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func componentsSection(_ report: AibomReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Observed components")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(report.components.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if report.components.isEmpty {
                Text("No components observed yet. Run a harness session with telemetry, then refresh.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(report.components) { component in
                        HStack(spacing: 8) {
                            Text(component.type)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 74, alignment: .leading)
                            Text(component.name)
                                .font(.callout)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                            Spacer(minLength: 8)
                            Text("\(component.events) ev")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            if let project = component.projects.first, !project.isEmpty {
                                Text(project)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                        Divider()
                    }
                }
            }
        }
    }

    private func limitationsSection(_ report: AibomReport) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Limitations")
                .font(.subheadline.weight(.semibold))
            ForEach(report.limitations, id: \.self) { limitation in
                Label(limitation, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var webUINote: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Audit packages are not downloaded in SugarDash yet.")
                .font(.caption.weight(.semibold))
            Text("Use **Open in Web UI** for the Audit package download, evidence links and full filters. The deep link includes the token as `?token=` when one is configured, so it can appear in browser history or proxy logs; use a read-scope token and clear it when done.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var loadingState: some View {
        VStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("Loading observed inventory…").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var unavailableState: some View {
        ContentUnavailableView {
            Label("Audit unavailable on this server", systemImage: "doc.text.magnifyingglass")
        } description: {
            Text("This dashboard build does not expose `/api/aibom`. Update Sugar and restart `sugar dashboard`, then retry.")
        } actions: {
            Button("Retry") { model.refreshAudit() }
        }
    }

    private func errorState(_ message: String) -> some View {
        ContentUnavailableView {
            Label("Couldn't load audit inventory", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message).textSelection(.enabled)
        } actions: {
            Button("Retry") { model.refreshAudit() }
        }
    }
}
