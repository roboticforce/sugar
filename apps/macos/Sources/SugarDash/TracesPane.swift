import SwiftUI

// MARK: - Traces pane

/// Trace Explorer parity: derived session traces from `GET /api/traces` and
/// `/api/traces/{id}`. Read-only and dependency-free; refreshes the list only
/// while visible (detail loads on selection).
struct TracesPane: View {
    @Environment(AppModel.self) private var model
    @State private var selection: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HSplitView {
                traceList
                    .frame(minWidth: 310, idealWidth: 400, maxWidth: 560)
                detail
                    .frame(minWidth: 380, maxWidth: .infinity)
            }
        }
        .navigationTitle("Traces")
        .task { await model.runTracesRefreshLoop() }
        .onChange(of: selection) { _, id in
            guard let id, let trace = model.traces.first(where: { $0.id == id }) else { return }
            model.selectTrace(trace)
        }
        .onChange(of: model.traces) { _, traces in
            // Keep the selection valid across refreshes; clear when it disappears.
            if let selection, !traces.contains(where: { $0.id == selection }) {
                self.selection = nil
                model.clearTraceSelection()
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Traces")
                    .font(.title3.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if model.tracesLoading {
                ProgressView().controlSize(.small)
            }
            Button {
                model.refreshTraces()
            } label: {
                Label("Refresh traces", systemImage: "arrow.clockwise")
            }
            .help("Reload the derived session traces")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var subtitle: String {
        if model.tracesUnavailable {
            return "Derived from the event spine · unavailable on this server"
        }
        if let fetched = model.tracesFetchedAt {
            return "Derived from the event spine · updated \(TaskFormat.relative(fetched))"
        }
        return "Derived from the event spine · session → turn → tool/model/approval spans"
    }

    // MARK: List

    @ViewBuilder
    private var traceList: some View {
        if model.tracesUnavailable {
            unavailableState
        } else if model.traces.isEmpty {
            if model.tracesLoading {
                loadingState
            } else if let error = model.tracesError {
                errorState(error)
            } else {
                ContentUnavailableView {
                    Label("No traces yet", systemImage: "point.3.connected.trianglepath.dotted")
                } description: {
                    Text("Emit harness telemetry or run an agent session, then refresh.")
                } actions: {
                    Button("Refresh") { model.refreshTraces() }
                }
            }
        } else {
            VStack(spacing: 0) {
                if let error = model.tracesError {
                    inlineError(error)
                }
                List(selection: $selection) {
                    ForEach(model.traces) { trace in
                        TraceRow(trace: trace)
                            .tag(trace.id)
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    private var loadingState: some View {
        VStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("Loading traces…").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var unavailableState: some View {
        ContentUnavailableView {
            Label("Traces unavailable on this server", systemImage: "point.3.connected.trianglepath.dotted")
        } description: {
            Text("This dashboard build does not expose `/api/traces`. Update Sugar and restart `sugar dashboard`, then retry.")
        } actions: {
            Button("Retry") { model.refreshTraces() }
        }
    }

    private func errorState(_ message: String) -> some View {
        ContentUnavailableView {
            Label("Couldn't load traces", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message).textSelection(.enabled)
        } actions: {
            Button("Retry") { model.refreshTraces() }
        }
    }

    private func inlineError(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(message).font(.caption).lineLimit(2)
            Spacer()
            Button("Retry") { model.refreshTraces() }.font(.caption)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.10)))
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        if let detail = model.traceDetail, detail.trace.id == model.selectedTraceID {
            TraceDetailView(detail: detail)
        } else if let id = model.selectedTraceID, id.isEmpty == false {
            VStack(spacing: 0) {
                if model.traceDetailLoading {
                    ProgressView("Loading trace…")
                        .controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error = model.traceDetailError {
                    ContentUnavailableView {
                        Label("Couldn't load trace", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error).textSelection(.enabled)
                    } actions: {
                        Button("Retry") { model.selectTrace(model.traces.first { $0.id == id } ?? TraceSummary(traceId: id)) }
                    }
                } else if model.traceDetailUnavailable {
                    ContentUnavailableView {
                        Label("Trace details unavailable", systemImage: "point.3.connected.trianglepath.dotted")
                    } description: {
                        Text("This server does not expose `/api/traces/{id}`.")
                    }
                } else {
                    ProgressView().controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        } else {
            ContentUnavailableView {
                Label("Select a trace", systemImage: "point.3.connected.trianglepath.dotted")
            } description: {
                Text("Choose a session trace to inspect its timeline and spans.")
            }
        }
    }
}

// MARK: - Trace list row

private struct TraceRow: View {
    let trace: TraceSummary

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(TracePresentation.statusColor(trace.statusLabel))
                .frame(width: 7, height: 7)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 3) {
                Text(trace.displayTitle)
                    .font(.callout.weight(.medium))
                    .lineLimit(2)
                HStack(spacing: 6) {
                    if let agent = trace.agentLabel, !agent.isEmpty {
                        Text(agent)
                    }
                    if let project = trace.project, !project.isEmpty {
                        Text(project)
                    }
                    Text(trace.statusLabel)
                        .foregroundStyle(TracePresentation.statusColor(trace.statusLabel))
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Label(trace.durationText, systemImage: "clock")
                    Label("\(trace.turns) turns", systemImage: "arrow.triangle.branch")
                    Label("\(trace.toolCalls) tools", systemImage: "wrench.and.screwdriver")
                    Label(trace.tokensText + " tok", systemImage: "number")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Trace detail

private struct TraceDetailView: View {
    let detail: TraceDetail

    private var trace: TraceSummary { detail.trace }

    var body: some View {
        VStack(spacing: 0) {
            detailHeader
            Divider()
            if detail.spans.isEmpty {
                ContentUnavailableView {
                    Label("No spans recorded", systemImage: "rectangle.stack")
                } description: {
                    Text("The trace summary exists, but no projected spans were returned.")
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(detail.spans) { span in
                            TraceSpanRow(
                                span: span,
                                depth: TracePresentation.depth(of: span, in: detail.spans)
                            )
                            Divider().padding(.leading, 52)
                        }
                    }
                }
            }
        }
    }

    private var detailHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(trace.displayTitle)
                    .font(.headline)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Text(trace.statusLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(TracePresentation.statusColor(trace.statusLabel))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(TracePresentation.statusColor(trace.statusLabel).opacity(0.12)))
            }
            Text(trace.traceId)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 12) {
                metric("agent", trace.agentLabel)
                metric("harness", trace.harness)
                metric("project", trace.project)
                metric("duration", trace.durationText)
                metric("turns", String(trace.turns))
                metric("tools", String(trace.toolCalls))
                metric("tokens", trace.tokensText)
                if !trace.models.isEmpty {
                    metric("models", trace.models.joined(separator: ", "))
                }
                if trace.subagentCount > 0 {
                    metric("subagents", String(trace.subagentCount))
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    @ViewBuilder
    private func metric(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            HStack(spacing: 3) {
                Text(label)
                Text(value).foregroundStyle(.primary).lineLimit(1)
            }
        }
    }
}

private struct TraceSpanRow: View {
    let span: TraceSpan
    let depth: Int

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: TracePresentation.kindIcon(span.kind))
                .font(.caption)
                .foregroundStyle(TracePresentation.kindColor(span.kind))
                .frame(width: 16)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(span.name)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    Text(span.kind)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 6)
                    Text(span.statusLabel)
                        .font(.caption2)
                        .foregroundStyle(TracePresentation.statusColor(span.statusLabel))
                    Text(span.durationText)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if !span.summaryPreview.isEmpty {
                    Text(span.summaryPreview)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
                HStack(spacing: 10) {
                    if let actor = span.actor, !actor.isEmpty { Text(actor) }
                    if let model = span.model, !model.isEmpty { Text(model) }
                    if let project = span.project, !project.isEmpty { Text(project) }
                    if let start = span.start { Text(TaskFormat.relative(start)) }
                }
                .font(.caption2)
                .foregroundStyle(.tertiary)
            }
        }
        .padding(.leading, 16 + CGFloat(depth) * 16)
        .padding(.trailing, 16)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

enum TracePresentation {
    static func statusColor(_ status: String) -> Color {
        switch status.lowercased() {
        case "ok", "passed", "completed", "success": return .green
        case "failed", "error", "denied": return .red
        case "running", "pending", "in_progress": return .orange
        default: return .secondary
        }
    }

    static func kindIcon(_ kind: String) -> String {
        switch kind.lowercased() {
        case "session": return "person.crop.circle"
        case "turn": return "arrow.triangle.branch"
        case "tool", "mcp": return "wrench.and.screwdriver"
        case "llm": return "sparkles"
        case "approval", "policy": return "checkmark.shield"
        case "artifact", "commit": return "shippingbox"
        case "subagent": return "person.2"
        case "task": return "checklist"
        default: return "circle.fill"
        }
    }

    static func kindColor(_ kind: String) -> Color {
        switch kind.lowercased() {
        case "session": return .blue
        case "turn": return .purple
        case "tool", "mcp": return .teal
        case "llm": return .pink
        case "approval", "policy": return .green
        case "artifact", "commit": return .brown
        case "subagent": return .indigo
        default: return .secondary
        }
    }

    /// Indentation depth from the parent chain, bounded so malformed cyclic
    /// parent ids cannot recurse forever.
    static func depth(of span: TraceSpan, in spans: [TraceSpan]) -> Int {
        var byID: [String: TraceSpan] = [:]
        for item in spans { byID[item.spanId] = item }
        var depth = 0
        var parent = span.parentSpanId
        var seen: Set<String> = [span.spanId]
        while let current = parent, let parentSpan = byID[current], !seen.contains(current), depth < 8 {
            seen.insert(current)
            depth += 1
            parent = parentSpan.parentSpanId
        }
        return depth
    }
}
