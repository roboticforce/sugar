import XCTest
@testable import SugarDash

// MARK: - Trace decoding

final class TraceDecodingTests: XCTestCase {

    private let traceSummaryJSON = """
    {
      "trace_id": "dsh:s1",
      "harness": "dsh",
      "project": "sugar",
      "cwd": "/work/sugar",
      "title": "Fix flaky claim test",
      "started_at": "2026-12-01T10:00:00Z",
      "ended_at": "2026-12-01T10:00:05Z",
      "duration_ms": 5000,
      "events": 12,
      "turns": 3,
      "tool_calls": 4,
      "models": ["deepseek-flash", "claude-sonnet"],
      "tokens_total": 15300,
      "status": "ok",
      "parent_trace_id": null,
      "child_trace_ids": ["dsh:s2"],
      "subagent_count": 1
    }
    """

    func testTraceSummaryDecodesFullPayload() throws {
        let data = Data(traceSummaryJSON.utf8)
        let summary = try SugarJSON.makeDecoder().decode(TraceSummary.self, from: data)

        XCTAssertEqual(summary.traceId, "dsh:s1")
        XCTAssertEqual(summary.harness, "dsh")
        XCTAssertEqual(summary.project, "sugar")
        XCTAssertEqual(summary.displayTitle, "Fix flaky claim test")
        XCTAssertEqual(summary.durationMs, 5000)
        XCTAssertEqual(summary.durationText, "5.0s")
        XCTAssertEqual(summary.turns, 3)
        XCTAssertEqual(summary.toolCalls, 4)
        XCTAssertEqual(summary.tokensTotal, 15300)
        XCTAssertEqual(summary.tokensText, "15.3k")
        XCTAssertEqual(summary.models.count, 2)
        XCTAssertEqual(summary.statusLabel, "ok")
        XCTAssertEqual(summary.childTraceIds, ["dsh:s2"])
        XCTAssertEqual(summary.subagentCount, 1)
        XCTAssertNil(summary.parentTraceId)
    }

    func testTraceSummaryToleratesSparsePayload() throws {
        let data = Data(#"{"trace_id":"dsh:sparse"}"#.utf8)
        let summary = try SugarJSON.makeDecoder().decode(TraceSummary.self, from: data)

        XCTAssertEqual(summary.displayTitle, "dsh:sparse")
        XCTAssertEqual(summary.durationText, "—")
        XCTAssertEqual(summary.tokensText, "0")
        XCTAssertEqual(summary.statusLabel, "unknown")
        XCTAssertEqual(summary.models, [])
        XCTAssertEqual(summary.childTraceIds, [])
        XCTAssertEqual(summary.subagentCount, 0)
    }

    func testTraceListAndDetailDecode() throws {
        let listJSON = """
        {"traces": [
          {"trace_id":"dsh:s1","harness":"dsh","status":"failed"},
          {"trace_id":"dsh:s2","harness":"claude-code","status":"running"}
        ]}
        """
        let list = try SugarJSON.makeDecoder().decode(TraceListResponse.self, from: Data(listJSON.utf8))
        XCTAssertEqual(list.traces.map(\.traceId), ["dsh:s1", "dsh:s2"])

        let detailJSON = """
        {
          "trace": \(traceSummaryJSON),
          "spans": [
            {"span_id":"s1","parent_span_id":null,"kind":"session","name":"Session","status":"ok",
             "start":"2026-12-01T10:00:00Z","duration_ms":5000,"input":{},"output":{},"attributes":{"event_kind":"session.started"}},
            {"span_id":"s2","parent_span_id":"s1","kind":"tool","name":"Bash","status":"ok",
             "duration_ms":1000,"input":{"command":"pytest -q"},"output":{"result":"3 passed"},"attributes":{"event_kind":"tool.completed"}}
          ]
        }
        """
        let detail = try SugarJSON.makeDecoder().decode(TraceDetail.self, from: Data(detailJSON.utf8))
        XCTAssertEqual(detail.trace.traceId, "dsh:s1")
        XCTAssertEqual(detail.spans.count, 2)
        XCTAssertEqual(detail.spans[0].kind, "session")
        XCTAssertEqual(detail.spans[1].spanId, "s2")
        XCTAssertEqual(detail.spans[1].parentSpanId, "s1")
        XCTAssertEqual(detail.spans[1].name, "Bash")
        XCTAssertEqual(detail.spans[1].durationMs, 1000)
        XCTAssertEqual(detail.spans[1].summaryPreview, "tool.completed")
        XCTAssertEqual(TracePresentation.depth(of: detail.spans[1], in: detail.spans), 1)
        XCTAssertEqual(TracePresentation.depth(of: detail.spans[0], in: detail.spans), 0)
        XCTAssertEqual(TracePresentation.kindIcon("tool"), "wrench.and.screwdriver")
        XCTAssertEqual(TracePresentation.statusColor("failed"), .red)
    }

    func testTraceFormatPreviewIsBoundedAndScalarOnly() {
        let value = JSONValue.object([
            "command": .string("pytest -q"),
            "nested": .object(["secret": .string("ignored")]),
        ])
        XCTAssertEqual(TraceFormat.preview(value), "command=pytest -q")
        XCTAssertEqual(TraceFormat.tokens(999), "999")
        XCTAssertEqual(TraceFormat.tokens(1_500), "1.5k")
        XCTAssertEqual(TraceFormat.tokens(2_250_000), "2.2M")
    }
}

// MARK: - AIBOM decoding

final class AibomDecodingTests: XCTestCase {
    private let aibomJSON = """
    {
      "schema": "sugar.aibom.v0",
      "generated_at": "2026-12-01T10:00:00Z",
      "scope": {"project": "sugar", "since": "2026-11-01"},
      "components": [
        {"type":"model","name":"deepseek-flash","events":4,"projects":["sugar"],"first_seen":"2026-11-30T10:00:00Z","last_seen":"2026-12-01T09:00:00Z"},
        {"type":"tool","name":"Bash","events":2,"projects":["sugar"]},
        {"type":"harness","name":"dsh","events":6,"projects":[]}
      ],
      "coverage": {"by_harness":{"dsh":6},"by_fidelity":{"L3":6}},
      "limitations": ["Observed runtime inventory only; not a complete declared AIBOM"],
      "events_scanned": 6,
      "component_limit": 250,
      "truncated": false
    }
    """

    func testAibomReportDecodesCountsCoverageAndLimitations() throws {
        let report = try SugarJSON.makeDecoder().decode(AibomReport.self, from: Data(aibomJSON.utf8))

        XCTAssertEqual(report.schema, "sugar.aibom.v0")
        XCTAssertEqual(report.scope.project, "sugar")
        XCTAssertEqual(report.components.count, 3)
        XCTAssertEqual(report.eventsScanned, 6)
        XCTAssertFalse(report.truncated)
        XCTAssertFalse(report.isEmpty)
        XCTAssertEqual(report.coverage.byHarness["dsh"], 6)
        XCTAssertEqual(report.coverage.byFidelity["L3"], 6)
        XCTAssertTrue(report.limitations.contains { $0.contains("not a complete") })
        XCTAssertEqual(report.countsByType.map(\.type), ["harness", "model", "tool"])
        XCTAssertEqual(report.countsByType.map(\.count), [1, 1, 1])
    }

    func testAibomReportToleratesMissingFields() throws {
        let report = try SugarJSON.makeDecoder().decode(
            AibomReport.self,
            from: Data(#"{"components":[{"type":"artifact","name":"audit.zip"}]}"#.utf8)
        )

        XCTAssertEqual(report.components.first?.events, 0)
        XCTAssertEqual(report.components.first?.name, "audit.zip")
        XCTAssertEqual(report.coverage.byHarness, [:])
        XCTAssertEqual(report.limitations, [])
        XCTAssertEqual(report.schema, "sugar.aibom.v0")
    }
}

// MARK: - App section/state migration

@MainActor
final class TracesAuditAppModelTests: XCTestCase {
    func testTraceAndAuditSectionsAreRestorableAndMutuallyExclusive() {
        let model = AppModel()

        model.restoreSection(raw: AppSection.traces.rawValue)
        XCTAssertEqual(model.activeSection, .traces)
        XCTAssertTrue(model.showsTraces)
        XCTAssertFalse(model.showsAudit)

        model.restoreSection(raw: AppSection.audit.rawValue)
        XCTAssertEqual(model.activeSection, .audit)
        XCTAssertTrue(model.showsAudit)
        XCTAssertFalse(model.showsTraces)
        XCTAssertFalse(model.showsEvidence)
        XCTAssertFalse(model.showsCoverage)

        model.selectSection(.tasks)
        XCTAssertEqual(model.activeSection, .tasks)
        XCTAssertFalse(model.showsTraces)
        XCTAssertFalse(model.showsAudit)
    }

    func testTraceAndAuditStartEmpty() {
        let model = AppModel()
        XCTAssertNil(model.aibom)
        XCTAssertNil(model.aibomError)
        XCTAssertFalse(model.aibomLoading)
        XCTAssertFalse(model.aibomUnavailable)
        XCTAssertTrue(model.traces.isEmpty)
        XCTAssertNil(model.traceDetail)
        XCTAssertNil(model.selectedTraceID)
        XCTAssertFalse(model.tracesLoading)
        XCTAssertFalse(model.tracesUnavailable)
    }
}
