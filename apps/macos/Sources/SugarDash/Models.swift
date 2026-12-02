import Foundation

// MARK: - Concurrency alias

/// Sugar's HTTP model is called `Task` (it mirrors the `work_items` rows the
/// backend serves), which shadows Swift concurrency's `Task` inside this
/// module. Use `AsyncTask` for unstructured concurrency in this target.
typealias AsyncTask<Success: Sendable, Failure: Error> = _Concurrency.Task<Success, Failure>

// MARK: - Loose JSON

/// Lossless-enough representation of the free-form JSON fields in the task
/// contract (`context`, `result`, `acceptance_criteria`, `blocked_by`).
/// The dashboard keeps their exact shape opaque and just renders them.
enum JSONValue: Codable, Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported JSON value"
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let value):
            try container.encode(value)
        case .number(let value):
            try container.encode(value)
        case .string(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .object(let value):
            try container.encode(value)
        }
    }

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let value) = self { return value }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case .array(let value) = self { return value }
        return nil
    }

    /// True for `null`, `[]` and `{}` — i.e. "nothing recorded".
    var isEmptyValue: Bool {
        switch self {
        case .null:
            return true
        case .array(let value):
            return value.isEmpty
        case .object(let value):
            return value.isEmpty
        case .string(let value):
            return value.isEmpty
        default:
            return false
        }
    }

    /// Pretty-printed JSON, used in the detail pane.
    var prettyString: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self),
              let string = String(data: data, encoding: .utf8) else {
            return ""
        }
        return string
    }

    /// A single human-readable line: strings verbatim, everything else as JSON.
    var displayText: String {
        switch self {
        case .string(let value):
            return value
        case .number(let value):
            if value == value.rounded() {
                return String(Int(value))
            }
            return String(value)
        case .bool(let value):
            return value ? "true" : "false"
        case .null:
            return "null"
        case .array, .object:
            return prettyString
        }
    }
}

// MARK: - Dates

/// Timestamps in the contract are ISO-8601 UTC with a trailing `Z`, e.g.
/// `2026-11-05T16:12:44Z`. Be liberal and also accept fractional seconds in
/// case a future backend revision emits them.
enum SugarDate {
    private static let plainFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let fractionalFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static func parse(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return fractionalFormatter.date(from: trimmed) ?? plainFormatter.date(from: trimmed)
    }

    static func string(from date: Date) -> String {
        plainFormatter.string(from: date)
    }
}

/// Shared JSON coders: snake_case keys on the wire, tolerant ISO-8601 dates.
enum SugarJSON {
    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            guard let date = SugarDate.parse(raw) else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Invalid ISO-8601 timestamp: \(raw)"
                )
            }
            return date
        }
        return decoder
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(SugarDate.string(from: date))
        }
        return encoder
    }
}

// MARK: - Tasks

/// A single `work_items` row, exactly as `GET /api/tasks` and the SSE stream
/// return it (see docs/local-dashboard.md §2.1). All timestamps are optional
/// because the column may be NULL; unknown `status` values are preserved.
struct Task: Identifiable, Codable, Hashable {
    var id: String
    var type: String
    var title: String
    var description: String
    var priority: Int
    var status: String
    var source: String?
    var sourceFile: String?
    var assignedAgent: String?
    /// Provenance (§10): who asked for the task. Kind is `human`, `agent`,
    /// `system` or nil; `createdBySession` carries the client version.
    var createdBy: String?
    var createdByKind: String?
    var createdBySession: String?
    /// Who is doing it right now, plus the lease that guards the claim.
    var claimedBy: String?
    var leaseExpiresAt: Date?
    var parentTaskId: String?
    var stage: String?
    var blockedBy: [JSONValue]
    var context: JSONValue
    var acceptanceCriteria: [JSONValue]
    var attempts: Int
    var createdAt: Date?
    var updatedAt: Date?
    var startedAt: Date?
    var completedAt: Date?
    var lastAttemptAt: Date?
    var errorMessage: String?
    var result: JSONValue
    var commitSha: String?
    var totalExecutionTime: Double
    var verificationStatus: String?
    var thinkingSummary: String?

    // Manual decoding keeps the client tolerant of NULLs and of newer/older
    // server revisions while staying strict about the fields we key on.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        type = try container.decodeIfPresent(String.self, forKey: .type) ?? "unknown"
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        priority = try container.decodeIfPresent(Int.self, forKey: .priority) ?? 3
        status = try container.decodeIfPresent(String.self, forKey: .status) ?? "pending"
        source = try container.decodeIfPresent(String.self, forKey: .source)
        sourceFile = try container.decodeIfPresent(String.self, forKey: .sourceFile)
        assignedAgent = try container.decodeIfPresent(String.self, forKey: .assignedAgent)
        createdBy = try container.decodeIfPresent(String.self, forKey: .createdBy)
        createdByKind = try container.decodeIfPresent(String.self, forKey: .createdByKind)
        createdBySession = try container.decodeIfPresent(String.self, forKey: .createdBySession)
        claimedBy = try container.decodeIfPresent(String.self, forKey: .claimedBy)
        leaseExpiresAt = try container.decodeIfPresent(Date.self, forKey: .leaseExpiresAt)
        parentTaskId = try container.decodeIfPresent(String.self, forKey: .parentTaskId)
        stage = try container.decodeIfPresent(String.self, forKey: .stage)
        blockedBy = try container.decodeIfPresent([JSONValue].self, forKey: .blockedBy) ?? []
        context = try container.decodeIfPresent(JSONValue.self, forKey: .context) ?? .object([:])
        acceptanceCriteria = try container.decodeIfPresent([JSONValue].self, forKey: .acceptanceCriteria) ?? []
        attempts = try container.decodeIfPresent(Int.self, forKey: .attempts) ?? 0
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
        completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
        lastAttemptAt = try container.decodeIfPresent(Date.self, forKey: .lastAttemptAt)
        errorMessage = try container.decodeIfPresent(String.self, forKey: .errorMessage)
        result = try container.decodeIfPresent(JSONValue.self, forKey: .result) ?? .object([:])
        commitSha = try container.decodeIfPresent(String.self, forKey: .commitSha)
        totalExecutionTime = try container.decodeIfPresent(Double.self, forKey: .totalExecutionTime) ?? 0
        verificationStatus = try container.decodeIfPresent(String.self, forKey: .verificationStatus)
        thinkingSummary = try container.decodeIfPresent(String.self, forKey: .thinkingSummary)
    }

    var displayTitle: String {
        title.isEmpty ? "(untitled task)" : title
    }

    var shortID: String {
        String(id.prefix(8))
    }

    var updatedOrCreatedAt: Date? {
        updatedAt ?? createdAt
    }

    /// Hold and release are only meaningful for these statuses.
    var canHold: Bool {
        status == "pending" || status == "active" || status == "failed"
    }

    var canRelease: Bool {
        status == "hold"
    }
}

// MARK: - Activity (event spine, §11)

/// One row of the append-only event spine served by `GET /api/activity` and
/// pushed over SSE as `event: activity` (docs/local-dashboard.md §11.3).
///
/// Only `id`, `kind` and `ts` are guaranteed: observability columns are filled
/// on a best-effort basis, so everything else is optional and older servers
/// simply omit the keys. `payload` stays loosely typed (`JSONValue`) because
/// its shape depends on the kind (`title`/`status`/`attempts`/…).
struct ActivityEvent: Decodable, Identifiable, Sendable, Hashable {
    var id: Int
    var ts: Date
    var kind: String
    var actor: String?
    var actorKind: String?
    var harness: String?
    var machine: String?
    var sessionId: String?
    var taskId: String?
    var runId: String?
    var project: String?
    var traceId: String?
    var source: String?
    var payload: JSONValue
    var ingestedAt: Date?

    private enum CodingKeys: String, CodingKey {
        case id
        case ts
        case kind
        case actor
        case actorKind
        case harness
        case machine
        case sessionId
        case taskId
        case runId
        case project
        case traceId
        case source
        case payload
        case ingestedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // The spine's identity: an event without these is unusable.
        id = try container.decode(Int.self, forKey: .id)
        kind = try container.decode(String.self, forKey: .kind)
        ts = try container.decode(Date.self, forKey: .ts)
        actor = try container.decodeIfPresent(String.self, forKey: .actor)
        actorKind = try container.decodeIfPresent(String.self, forKey: .actorKind)
        harness = try container.decodeIfPresent(String.self, forKey: .harness)
        machine = try container.decodeIfPresent(String.self, forKey: .machine)
        sessionId = try container.decodeIfPresent(String.self, forKey: .sessionId)
        taskId = try container.decodeIfPresent(String.self, forKey: .taskId)
        runId = try container.decodeIfPresent(String.self, forKey: .runId)
        project = try container.decodeIfPresent(String.self, forKey: .project)
        traceId = try container.decodeIfPresent(String.self, forKey: .traceId)
        source = try container.decodeIfPresent(String.self, forKey: .source)
        payload = try container.decodeIfPresent(JSONValue.self, forKey: .payload) ?? .null
        ingestedAt = try container.decodeIfPresent(Date.self, forKey: .ingestedAt)
    }

    /// `payload["title"]` when the observer recorded one (`task.*` events do).
    var payloadTitle: String? {
        guard let raw = payload.objectValue?["title"]?.stringValue else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// What the feed's title line shows: the task title when we have it,
    /// otherwise a stable short reference to the task / run.
    var feedTitle: String {
        if let payloadTitle { return payloadTitle }
        if let taskId, !taskId.isEmpty { return "Task \(String(taskId.prefix(8)))" }
        if let runId, !runId.isEmpty { return "Run \(String(runId.prefix(8)))" }
        return kind
    }

    /// Short label for the actor column; the spine allows anonymous events.
    var actorLabel: String {
        guard let actor, !actor.isEmpty else { return "unknown" }
        return actor
    }

    var hasTaskLink: Bool {
        guard let taskId else { return false }
        return !taskId.isEmpty
    }
}

/// `GET /api/activity` envelope (contract §11.3). `events` is oldest first;
/// `lastId` is the watermark for paging forward (`since_id`).
struct ActivityResponse: Decodable, Sendable {
    var events: [ActivityEvent]
    var lastId: Int

    private enum CodingKeys: String, CodingKey {
        case events
        case lastId
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        events = try container.decodeIfPresent([ActivityEvent].self, forKey: .events) ?? []
        lastId = try container.decodeIfPresent(Int.self, forKey: .lastId) ?? 0
    }
}

// MARK: - Activity insight (live "what is the agent doing")

/// A recent activity event distilled into the single line the Live floor shows
/// under an agent's card. `id` is the activity event id, so replacing the line
/// with a newer action gives SwiftUI a stable identity to animate.
struct AgentAction: Identifiable, Hashable, Sendable {
    let id: Int
    let kind: String
    let actor: String
    let taskId: String?
    let line: String
    let ts: Date
}

/// Pure derivation helpers over the activity spine: latest action per agent,
/// the human line extracted from an event payload, console lines/rate, and a
/// task's recent events.
enum ActivityInsight {
    /// Activity older than this is no longer "what the agent is doing right
    /// now". The Live card falls back to "waiting for activity…".
    static let actionFreshness: TimeInterval = 120

    /// Most recent activity event for this agent within `actionFreshness`:
    /// prefer an event whose `task_id` matches the agent's task, then fall back
    /// to a matching actor. Returns `nil` when there is nothing recent.
    static func latestAction(
        for agent: LiveAgent,
        in events: [ActivityEvent],
        now: Date = Date()
    ) -> AgentAction? {
        let fresh = events.filter { now.timeIntervalSince($0.ts) <= actionFreshness }

        let taskMatch = fresh
            .filter { event in
                guard !agent.taskId.isEmpty, let taskId = event.taskId else { return false }
                return taskId == agent.taskId
            }
            .max { lhs, rhs in lhs.ts < rhs.ts }

        let actorMatch = fresh
            .filter { actorMatches($0.actor, agent.actor) }
            .max { lhs, rhs in lhs.ts < rhs.ts }

        guard let event = taskMatch ?? actorMatch else { return nil }
        return AgentAction(
            id: event.id,
            kind: event.kind,
            actor: event.actorLabel,
            taskId: event.taskId,
            line: line(from: event),
            ts: event.ts
        )
    }

    /// What to render for an event, in priority order:
    /// `message` → `command` → `tool` (+ `file`) → payload `title` → kind.
    static func line(from event: ActivityEvent) -> String {
        let payload = event.payload.objectValue

        if let message = nonEmpty(payload?["message"]?.stringValue) {
            return message
        }
        if let command = nonEmpty(payload?["command"]?.stringValue) {
            return command
        }
        if let tool = nonEmpty(payload?["tool"]?.stringValue) {
            if let file = nonEmpty(payload?["file"]?.stringValue) {
                return "\(tool) · \(file)"
            }
            return tool
        }
        if let title = event.payloadTitle {
            return title
        }
        return event.kind
    }

    /// The last `limit` events for one task, newest first.
    static func recentEvents(
        forTask taskId: String,
        in events: [ActivityEvent],
        limit: Int = 5
    ) -> [ActivityEvent] {
        guard !taskId.isEmpty, limit > 0 else { return [] }
        return Array(
            events
                .filter { $0.taskId == taskId }
                .sorted { lhs, rhs in
                    if lhs.ts != rhs.ts { return lhs.ts > rhs.ts }
                    return lhs.id > rhs.id
                }
                .prefix(limit)
        )
    }

    /// Events in the last `window` seconds (the "N ev/min" readout).
    static func eventsPerMinute(
        _ events: [ActivityEvent],
        now: Date = Date(),
        window: TimeInterval = 60
    ) -> Int {
        events.reduce(into: 0) { count, event in
            let age = now.timeIntervalSince(event.ts)
            if age >= 0, age <= window {
                count += 1
            }
        }
    }

    private static func actorMatches(_ eventActor: String?, _ agentActor: String) -> Bool {
        guard let eventActor else { return false }
        let lhs = eventActor.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rhs = agentActor.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !lhs.isEmpty && lhs == rhs
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// MARK: - Live console

/// Client-side console filters (All plus the four categories the harness
/// payloads are grouped into).
enum ConsoleCategory: String, CaseIterable, Identifiable, Sendable {
    case all
    case tool
    case run
    case task
    case memory

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All"
        case .tool: return "tool"
        case .run: return "run"
        case .task: return "task"
        case .memory: return "memory"
        }
    }

    func includes(kind: String) -> Bool {
        switch self {
        case .all: return true
        case .tool: return kind.hasPrefix("tool.")
        case .run: return kind.hasPrefix("run.")
        case .task: return kind.hasPrefix("task.")
        case .memory: return kind.hasPrefix("memory.")
        }
    }
}

/// One fully formatted console row.
struct ConsoleLine: Identifiable, Hashable, Sendable {
    let id: Int
    let ts: Date
    let kind: String
    let actor: String
    /// Task short id (`task 1a2b3c4d`), else the tool name, else the kind.
    let context: String
    let message: String
    let taskId: String?
}

/// Presentation helpers for the streaming console. Kept pure so the tests and
/// the ticking view agree on formatting, filtering, ordering and rate.
enum LiveConsole {
    /// The in-memory activity window is 500; the console never shows more.
    static let lineLimit = 500

    static func timeString(_ date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return String(
            format: "%02d:%02d:%02d",
            parts.hour ?? 0,
            parts.minute ?? 0,
            parts.second ?? 0
        )
    }

    static func line(for event: ActivityEvent) -> ConsoleLine {
        ConsoleLine(
            id: event.id,
            ts: event.ts,
            kind: event.kind,
            actor: event.actorLabel,
            context: context(for: event),
            message: ActivityInsight.line(from: event),
            taskId: event.taskId
        )
    }

    /// Console input is the app's newest-first feed; the console renders oldest
    /// first so the newest line lands at the bottom.
    static func lines(
        from events: [ActivityEvent],
        category: ConsoleCategory = .all
    ) -> [ConsoleLine] {
        events
            .filter { category.includes(kind: $0.kind) }
            .reversed()
            .map(line(for:))
    }

    private static func context(for event: ActivityEvent) -> String {
        if let taskId = event.taskId, !taskId.isEmpty {
            return "task \(String(taskId.prefix(8)))"
        }
        if let tool = event.payload.objectValue?["tool"]?.stringValue,
           !tool.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return tool
        }
        return event.kind
    }
}

// MARK: - Live presence (ephemeral SSE `presence` event)

/// Lease health for a live agent card. The app's rule of thumb: more than a
/// minute left is healthy (green), under a minute is expiring (amber), and an
/// expired or missing lease is treated as a dead claim (red).
enum LeaseHealth: String, Hashable, Sendable {
    case healthy
    case expiring
    case expired
}

/// One agent currently working a task, as carried by the ephemeral SSE
/// `presence` event:
///
/// ```json
/// {"actor":"claude-code","task_id":"…","title":"…","status":"active",
///  "lease_expires_at":"…Z"|null,"started_at":"…Z"|null,"attempts":2}
/// ```
///
/// Presence is not persisted server-side and older servers never emit it, so
/// every field except `actor` is decoded tolerantly and the app has a
/// task-derived fallback (``LiveAgent/derived(from:)``).
struct LiveAgent: Decodable, Identifiable, Hashable, Sendable {
    var actor: String
    var taskId: String
    var title: String
    var status: String
    var leaseExpiresAt: Date?
    var startedAt: Date?
    var attempts: Int

    /// One card per task; an actor may hold several tasks. The composite key
    /// only matters for pathological payloads without a task id.
    var id: String {
        if !taskId.isEmpty { return taskId }
        return "\(actor)|\(title)|\(startedAt?.timeIntervalSince1970 ?? 0)"
    }

    var displayTitle: String {
        title.isEmpty ? "(untitled task)" : title
    }

    init(
        actor: String,
        taskId: String = "",
        title: String = "",
        status: String = "active",
        leaseExpiresAt: Date? = nil,
        startedAt: Date? = nil,
        attempts: Int = 0
    ) {
        self.actor = actor
        self.taskId = taskId
        self.title = title
        self.status = status
        self.leaseExpiresAt = leaseExpiresAt
        self.startedAt = startedAt
        self.attempts = attempts
    }

    private enum CodingKeys: String, CodingKey {
        case actor
        case taskId
        case title
        case status
        case leaseExpiresAt
        case startedAt
        case attempts
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawActor = try container.decodeIfPresent(String.self, forKey: .actor) ?? ""
        let trimmedActor = rawActor.trimmingCharacters(in: .whitespacesAndNewlines)
        actor = trimmedActor.isEmpty ? "unknown" : trimmedActor
        taskId = try container.decodeIfPresent(String.self, forKey: .taskId) ?? ""
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        status = try container.decodeIfPresent(String.self, forKey: .status) ?? "active"
        leaseExpiresAt = try container.decodeIfPresent(Date.self, forKey: .leaseExpiresAt)
        startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
        attempts = try container.decodeIfPresent(Int.self, forKey: .attempts) ?? 0
    }

    // MARK: Time helpers (pure; the UI feeds them a TimelineView date)

    /// Seconds until the lease expires; negative when already expired, `nil`
    /// when the server did not record a lease at all.
    func leaseRemaining(at now: Date = Date()) -> TimeInterval? {
        guard let leaseExpiresAt else { return nil }
        return leaseExpiresAt.timeIntervalSince(now)
    }

    func leaseHealth(at now: Date = Date()) -> LeaseHealth {
        guard let remaining = leaseRemaining(at: now) else { return .expired }
        if remaining <= 0 { return .expired }
        return remaining < 60 ? .expiring : .healthy
    }

    /// How long the agent has been on the task, clamped at zero for clock
    /// skew; `nil` when the server did not record a start time.
    func workingDuration(at now: Date = Date()) -> TimeInterval? {
        guard let startedAt else { return nil }
        return max(0, now.timeIntervalSince(startedAt))
    }

    // MARK: Fallback derivation

    /// Fallback for servers that predate the presence event: an active task
    /// that recorded who claimed it is, by definition, being worked on.
    static func derived(from tasks: [Task]) -> [LiveAgent] {
        tasks.compactMap { task in
            guard task.status == "active" else { return nil }
            guard let claimedBy = task.claimedBy?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !claimedBy.isEmpty else { return nil }
            return LiveAgent(
                actor: claimedBy,
                taskId: task.id,
                title: task.title,
                status: task.status,
                leaseExpiresAt: task.leaseExpiresAt,
                startedAt: task.startedAt,
                attempts: task.attempts
            )
        }
        .sorted(by: LiveAgent.workingOrder)
    }

    /// Longest-working first (missing start times last), then by actor/task for
    /// a stable order across presence ticks.
    static func workingOrder(_ lhs: LiveAgent, _ rhs: LiveAgent) -> Bool {
        let left = lhs.startedAt ?? .distantFuture
        let right = rhs.startedAt ?? .distantFuture
        if left != right { return left < right }
        if lhs.actor != rhs.actor {
            return lhs.actor.localizedCaseInsensitiveCompare(rhs.actor) == .orderedAscending
        }
        return lhs.taskId < rhs.taskId
    }

    /// Groups cards under their actor, with the longest-working actor first.
    static func groupedByActor(_ agents: [LiveAgent]) -> [LiveAgentGroup] {
        Dictionary(grouping: agents, by: \.actor)
            .map { actor, agents in
                LiveAgentGroup(actor: actor, agents: agents.sorted(by: LiveAgent.workingOrder))
            }
            .sorted { lhs, rhs in
                let left = lhs.agents.compactMap(\.startedAt).min() ?? .distantFuture
                let right = rhs.agents.compactMap(\.startedAt).min() ?? .distantFuture
                if left != right { return left < right }
                return lhs.actor.localizedCaseInsensitiveCompare(rhs.actor) == .orderedAscending
            }
    }
}

/// One actor heading plus the cards for the tasks it currently holds.
struct LiveAgentGroup: Identifiable, Hashable, Sendable {
    let actor: String
    let agents: [LiveAgent]

    var id: String { actor }
}

/// Queue counters carried by the presence event.
struct PresenceCounts: Decodable, Hashable, Sendable {
    var active: Int
    var pending: Int
    var hold: Int
    var total: Int

    init(active: Int = 0, pending: Int = 0, hold: Int = 0, total: Int = 0) {
        self.active = active
        self.pending = pending
        self.hold = hold
        self.total = total
    }

    private enum CodingKeys: String, CodingKey {
        case active
        case pending
        case hold
        case total
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        active = try container.decodeIfPresent(Int.self, forKey: .active) ?? 0
        pending = try container.decodeIfPresent(Int.self, forKey: .pending) ?? 0
        hold = try container.decodeIfPresent(Int.self, forKey: .hold) ?? 0
        total = try container.decodeIfPresent(Int.self, forKey: .total) ?? 0
    }
}

/// Payload of the ephemeral SSE `presence` event (cadence ~2 s, not
/// persisted). The snapshot is authoritative while fresh; the app falls back
/// to task leases when it is absent or stale.
struct PresenceSnapshot: Decodable, Hashable, Sendable {
    /// How long a presence snapshot is trusted before the app falls back to
    /// deriving agents from task leases. The server emits every ~2 s.
    static let staleAfter: TimeInterval = 10

    var ts: Date?
    var agents: [LiveAgent]
    var counts: PresenceCounts
    var uptimeS: Double

    init(
        ts: Date? = nil,
        agents: [LiveAgent] = [],
        counts: PresenceCounts = PresenceCounts(),
        uptimeS: Double = 0
    ) {
        self.ts = ts
        self.agents = agents
        self.counts = counts
        self.uptimeS = uptimeS
    }

    private enum CodingKeys: String, CodingKey {
        case ts
        case agents
        case counts
        case uptimeS
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ts = try container.decodeIfPresent(Date.self, forKey: .ts)
        agents = try container.decodeIfPresent([LiveAgent].self, forKey: .agents) ?? []
        counts = try container.decodeIfPresent(PresenceCounts.self, forKey: .counts) ?? PresenceCounts()
        uptimeS = try container.decodeIfPresent(Double.self, forKey: .uptimeS) ?? 0
    }

    func isFresh(at now: Date = Date()) -> Bool {
        guard let ts else { return false }
        // Tolerate a little clock skew: a slightly future timestamp is fresh.
        return now.timeIntervalSince(ts) <= Self.staleAfter
    }
}

/// Formatting for the live floor. Kept pure so the ticking UI and the tests
/// agree on the exact strings.
enum LiveFormat {
    /// How long an agent has been working: "45s", "3m 12s", "1h 2m".
    static func elapsed(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        if total < 60 { return "\(total)s" }
        let minutes = total / 60
        let secs = total % 60
        if minutes < 60 { return "\(minutes)m \(secs)s" }
        let hours = minutes / 60
        return "\(hours)h \(minutes % 60)m"
    }

    /// Lease countdown (rounded up so a lease is never shown as expired a
    /// fraction early): "4:32", "0:00", "1:02:03".
    static func countdown(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    /// Presence freshness: "just now", "3s ago", "1m 4s ago", "2h ago".
    static func ago(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        if total < 1 { return "just now" }
        if total < 60 { return "\(total)s ago" }
        let minutes = total / 60
        let secs = total % 60
        if minutes < 60 {
            return secs == 0 ? "\(minutes)m ago" : "\(minutes)m \(secs)s ago"
        }
        let hours = minutes / 60
        let mins = minutes % 60
        return mins == 0 ? "\(hours)h ago" : "\(hours)h \(mins)m ago"
    }
}

// MARK: - Stats / health / task types

struct Stats: Codable, Hashable {
    var total: Int
    var byStatus: [String: Int]
    var byType: [String: Int]
    var recent24h: Int

    private enum CodingKeys: String, CodingKey {
        case total
        case byStatus
        case byType
        // `convertFromSnakeCase` maps "recent_24h" to "recent24H" (the digit
        // stops the usual capitalisation rule), so map it explicitly and keep
        // a readable Swift property name.
        case recent24h = "recent24H"
    }

    init(
        total: Int = 0,
        byStatus: [String: Int] = [:],
        byType: [String: Int] = [:],
        recent24h: Int = 0
    ) {
        self.total = total
        self.byStatus = byStatus
        self.byType = byType
        self.recent24h = recent24h
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        total = try container.decodeIfPresent(Int.self, forKey: .total) ?? 0
        byStatus = try container.decodeIfPresent([String: Int].self, forKey: .byStatus) ?? [:]
        byType = try container.decodeIfPresent([String: Int].self, forKey: .byType) ?? [:]
        recent24h = try container.decodeIfPresent(Int.self, forKey: .recent24h) ?? 0
    }

    func count(_ status: String) -> Int {
        byStatus[status] ?? 0
    }
}

struct Health: Codable, Hashable {
    var ok: Bool
    var version: String
    var db: String
    var readOnly: Bool
    var uptimeS: Double
}

struct TaskType: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var description: String?
}

// MARK: - API envelopes (contract §2.2 / §3)

struct TaskListResponse: Codable {
    var tasks: [Task]
    var count: Int?
}

struct TaskResponse: Codable {
    var task: Task
}

struct TaskTypesResponse: Codable {
    var types: [TaskType]
}

struct DeleteResponse: Codable {
    var deleted: Bool
    var id: String
}

struct SnapshotPayload: Codable {
    var tasks: [Task]
    var stats: Stats
}

struct UpsertPayload: Codable {
    var task: Task
}

struct DeletePayload: Codable {
    var id: String
}

struct HelloPayload: Codable {
    var version: String?
    var server: String?
}

// MARK: - Editor draft

/// What the add/edit sheet collects. `status == nil` means "unchanged"
/// (status is only editable when editing an existing task).
struct TaskDraft {
    var title: String = ""
    var description: String = ""
    var type: String = ""
    var priority: Int = 3
    var assignedAgent: String = ""
    var status: String?

    init(
        title: String = "",
        description: String = "",
        type: String = "",
        priority: Int = 3,
        assignedAgent: String = "",
        status: String? = nil
    ) {
        self.title = title
        self.description = description
        self.type = type
        self.priority = priority
        self.assignedAgent = assignedAgent
        self.status = status
    }

    init(task: Task) {
        title = task.title
        description = task.description
        type = task.type
        priority = task.priority
        assignedAgent = task.assignedAgent ?? ""
        status = nil
    }

    var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedAssignedAgent: String {
        assignedAgent.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Formatting

enum TaskFormat {
    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter
    }()

    static func timestamp(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(date: .abbreviated, time: .standard)
    }

    static func relative(_ date: Date?) -> String {
        guard let date else { return "—" }
        return relativeFormatter.localizedString(for: date, relativeTo: Date())
    }

    static func duration(_ seconds: Double) -> String {
        guard seconds > 0 else { return "—" }
        if seconds < 60 {
            return String(format: "%.1fs", seconds)
        }
        let total = Int(seconds.rounded())
        let minutes = total / 60
        let remainingSeconds = total % 60
        if minutes < 60 {
            return "\(minutes)m \(remainingSeconds)s"
        }
        return "\(minutes / 60)h \(minutes % 60)m"
    }

    static func shortID(_ id: String) -> String {
        String(id.prefix(8))
    }
}

// MARK: - Trends (`GET /api/trends`)

/// One zero-filled bucket of trend metrics. Every metric defaults to zero so a
/// sparse/older payload still renders; only `bucket` is required for identity.
struct TrendPoint: Identifiable, Decodable, Hashable, Sendable {
    var bucket: Date
    var tasksCreated: Int
    var tasksClaimed: Int
    var tasksCompleted: Int
    var tasksFailed: Int
    var events: Int
    var tokensIn: Int
    var tokensOut: Int
    var costUsd: Double

    var id: Date { bucket }

    init(
        bucket: Date,
        tasksCreated: Int = 0,
        tasksClaimed: Int = 0,
        tasksCompleted: Int = 0,
        tasksFailed: Int = 0,
        events: Int = 0,
        tokensIn: Int = 0,
        tokensOut: Int = 0,
        costUsd: Double = 0
    ) {
        self.bucket = bucket
        self.tasksCreated = tasksCreated
        self.tasksClaimed = tasksClaimed
        self.tasksCompleted = tasksCompleted
        self.tasksFailed = tasksFailed
        self.events = events
        self.tokensIn = tokensIn
        self.tokensOut = tokensOut
        self.costUsd = costUsd
    }

    private enum CodingKeys: String, CodingKey {
        case bucket
        case tasksCreated
        case tasksClaimed
        case tasksCompleted
        case tasksFailed
        case events
        case tokensIn
        case tokensOut
        case costUsd
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bucket = try container.decode(Date.self, forKey: .bucket)
        tasksCreated = try container.decodeIfPresent(Int.self, forKey: .tasksCreated) ?? 0
        tasksClaimed = try container.decodeIfPresent(Int.self, forKey: .tasksClaimed) ?? 0
        tasksCompleted = try container.decodeIfPresent(Int.self, forKey: .tasksCompleted) ?? 0
        tasksFailed = try container.decodeIfPresent(Int.self, forKey: .tasksFailed) ?? 0
        events = try container.decodeIfPresent(Int.self, forKey: .events) ?? 0
        tokensIn = try container.decodeIfPresent(Int.self, forKey: .tokensIn) ?? 0
        tokensOut = try container.decodeIfPresent(Int.self, forKey: .tokensOut) ?? 0
        costUsd = try container.decodeIfPresent(Double.self, forKey: .costUsd) ?? 0
    }
}

/// Aggregate numbers for a range / series (same fields as a point, no bucket).
struct TrendTotals: Decodable, Hashable, Sendable {
    var tasksCreated: Int
    var tasksClaimed: Int
    var tasksCompleted: Int
    var tasksFailed: Int
    var events: Int
    var tokensIn: Int
    var tokensOut: Int
    var costUsd: Double

    var isZero: Bool {
        tasksCreated == 0
            && tasksClaimed == 0
            && tasksCompleted == 0
            && tasksFailed == 0
            && events == 0
            && tokensIn == 0
            && tokensOut == 0
            && costUsd == 0
    }

    init(
        tasksCreated: Int = 0,
        tasksClaimed: Int = 0,
        tasksCompleted: Int = 0,
        tasksFailed: Int = 0,
        events: Int = 0,
        tokensIn: Int = 0,
        tokensOut: Int = 0,
        costUsd: Double = 0
    ) {
        self.tasksCreated = tasksCreated
        self.tasksClaimed = tasksClaimed
        self.tasksCompleted = tasksCompleted
        self.tasksFailed = tasksFailed
        self.events = events
        self.tokensIn = tokensIn
        self.tokensOut = tokensOut
        self.costUsd = costUsd
    }

    private enum CodingKeys: String, CodingKey {
        case tasksCreated
        case tasksClaimed
        case tasksCompleted
        case tasksFailed
        case events
        case tokensIn
        case tokensOut
        case costUsd
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tasksCreated = try container.decodeIfPresent(Int.self, forKey: .tasksCreated) ?? 0
        tasksClaimed = try container.decodeIfPresent(Int.self, forKey: .tasksClaimed) ?? 0
        tasksCompleted = try container.decodeIfPresent(Int.self, forKey: .tasksCompleted) ?? 0
        tasksFailed = try container.decodeIfPresent(Int.self, forKey: .tasksFailed) ?? 0
        events = try container.decodeIfPresent(Int.self, forKey: .events) ?? 0
        tokensIn = try container.decodeIfPresent(Int.self, forKey: .tokensIn) ?? 0
        tokensOut = try container.decodeIfPresent(Int.self, forKey: .tokensOut) ?? 0
        costUsd = try container.decodeIfPresent(Double.self, forKey: .costUsd) ?? 0
    }
}

/// One group's trend line (`key` is the actor / project / harness name).
struct TrendSeries: Identifiable, Decodable, Hashable, Sendable {
    var key: String
    var points: [TrendPoint]
    var totals: TrendTotals
    var avgCycleTimeS: Double?

    var id: String { key }

    init(
        key: String,
        points: [TrendPoint] = [],
        totals: TrendTotals = TrendTotals(),
        avgCycleTimeS: Double? = nil
    ) {
        self.key = key
        self.points = points
        self.totals = totals
        self.avgCycleTimeS = avgCycleTimeS
    }

    private enum CodingKeys: String, CodingKey {
        case key
        case points
        case totals
        case avgCycleTimeS
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(String.self, forKey: .key)
        points = try container.decodeIfPresent([TrendPoint].self, forKey: .points) ?? []
        totals = try container.decodeIfPresent(TrendTotals.self, forKey: .totals) ?? TrendTotals()
        avgCycleTimeS = try container.decodeIfPresent(Double.self, forKey: .avgCycleTimeS)
    }

    /// Aligns a series to the response's zero-filled bucket list, inserting
    /// all-zero points for buckets the server omitted.
    func alignedPoints(buckets: [Date]) -> [TrendPoint] {
        var bySecond: [Int: TrendPoint] = [:]
        for point in points {
            bySecond[Int(point.bucket.timeIntervalSince1970.rounded())] = point
        }
        return buckets.map { bucket in
            bySecond[Int(bucket.timeIntervalSince1970.rounded())] ?? TrendPoint(bucket: bucket)
        }
    }

    func point(at bucket: Date) -> TrendPoint? {
        let target = Int(bucket.timeIntervalSince1970.rounded())
        return points.first { Int($0.bucket.timeIntervalSince1970.rounded()) == target }
    }
}

/// Frozen `GET /api/trends` response contract. Optional/absent keys fall back
/// to empty data rather than failing the whole view.
struct TrendsResponse: Decodable, Sendable {
    var since: Date?
    var until: Date?
    var bucket: String
    var groupBy: String
    var buckets: [Date]
    var series: [TrendSeries]
    var totals: TrendTotals
    var eventCount: Int
    var truncated: Bool

    init(
        since: Date? = nil,
        until: Date? = nil,
        bucket: String = "day",
        groupBy: String = "actor",
        buckets: [Date] = [],
        series: [TrendSeries] = [],
        totals: TrendTotals = TrendTotals(),
        eventCount: Int = 0,
        truncated: Bool = false
    ) {
        self.since = since
        self.until = until
        self.bucket = bucket
        self.groupBy = groupBy
        self.buckets = buckets
        self.series = series
        self.totals = totals
        self.eventCount = eventCount
        self.truncated = truncated
    }

    /// True when there is genuinely nothing to plot (used for the empty state).
    var isEmpty: Bool {
        eventCount == 0
            && totals.isZero
            && series.allSatisfy { $0.totals.isZero && $0.points.allSatisfy(\.isEmptyPoint) }
    }

    private enum CodingKeys: String, CodingKey {
        case since
        case until
        case bucket
        case groupBy
        case buckets
        case series
        case totals
        case eventCount
        case truncated
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        since = try container.decodeIfPresent(Date.self, forKey: .since)
        until = try container.decodeIfPresent(Date.self, forKey: .until)
        bucket = try container.decodeIfPresent(String.self, forKey: .bucket) ?? "day"
        groupBy = try container.decodeIfPresent(String.self, forKey: .groupBy) ?? "actor"
        buckets = try container.decodeIfPresent([Date].self, forKey: .buckets) ?? []
        series = try container.decodeIfPresent([TrendSeries].self, forKey: .series) ?? []
        totals = try container.decodeIfPresent(TrendTotals.self, forKey: .totals) ?? TrendTotals()
        eventCount = try container.decodeIfPresent(Int.self, forKey: .eventCount) ?? 0
        truncated = try container.decodeIfPresent(Bool.self, forKey: .truncated) ?? false
    }
}

private extension TrendPoint {
    var isEmptyPoint: Bool {
        tasksCreated == 0
            && tasksClaimed == 0
            && tasksCompleted == 0
            && tasksFailed == 0
            && events == 0
            && tokensIn == 0
            && tokensOut == 0
            && costUsd == 0
    }
}

/// Time range for the Trends view: the API bucket is implied (24h → hour,
/// 7d/30d → day).
enum TrendsRange: String, CaseIterable, Identifiable, Sendable {
    case day = "24h"
    case week = "7d"
    case month = "30d"

    var id: String { rawValue }
    var title: String { rawValue }

    var bucket: String {
        switch self {
        case .day: return "hour"
        case .week, .month: return "day"
        }
    }

    var duration: TimeInterval {
        switch self {
        case .day: return 24 * 60 * 60
        case .week: return 7 * 24 * 60 * 60
        case .month: return 30 * 24 * 60 * 60
        }
    }

    /// Since/until for the request, relative to an injected `now` so the window
    /// math is testable (and refresh keeps moving).
    func window(endingAt now: Date) -> (since: Date, until: Date) {
        (since: now.addingTimeInterval(-duration), until: now)
    }
}

/// Grouping dimension. The API expects `actor` / `project` / `harness`; the UI
/// labels them Agent / Project / Harness.
enum TrendsDimension: String, CaseIterable, Identifiable, Sendable {
    case actor
    case project
    case harness

    var id: String { rawValue }
    var groupBy: String { rawValue }

    var title: String {
        switch self {
        case .actor: return "Agent"
        case .project: return "Project"
        case .harness: return "Harness"
        }
    }
}

/// Which metric the main chart / bar chart plots.
enum TrendsMetric: String, CaseIterable, Identifiable, Sendable {
    case completed
    case failed
    case events
    case cost

    var id: String { rawValue }

    var title: String {
        switch self {
        case .completed: return "Tasks completed"
        case .failed: return "Tasks failed"
        case .events: return "Events"
        case .cost: return "Cost"
        }
    }

    var shortTitle: String {
        switch self {
        case .completed: return "Completed"
        case .failed: return "Failed"
        case .events: return "Events"
        case .cost: return "Cost"
        }
    }

    var isCurrency: Bool { self == .cost }

    func value(for point: TrendPoint) -> Double {
        switch self {
        case .completed: return Double(point.tasksCompleted)
        case .failed: return Double(point.tasksFailed)
        case .events: return Double(point.events)
        case .cost: return point.costUsd
        }
    }

    func total(in totals: TrendTotals) -> Double {
        switch self {
        case .completed: return Double(totals.tasksCompleted)
        case .failed: return Double(totals.tasksFailed)
        case .events: return Double(totals.events)
        case .cost: return totals.costUsd
        }
    }
}

/// Aggregations that the stat tiles need but the API only provides per-series.
enum TrendsMath {
    /// failed / (completed + failed); nil when there is no denominator.
    static func failureRate(_ totals: TrendTotals) -> Double? {
        let attempts = totals.tasksCompleted + totals.tasksFailed
        guard attempts > 0 else { return nil }
        return Double(totals.tasksFailed) / Double(attempts)
    }

    /// Weighted average cycle time: weight each series by its completed count.
    /// Returns nil ("—") when no series has a usable average.
    static func averageCycleTime(series: [TrendSeries]) -> Double? {
        var weightedSum = 0.0
        var weight = 0

        for item in series {
            guard let average = item.avgCycleTimeS, average > 0,
                  item.totals.tasksCompleted > 0 else {
                continue
            }
            weightedSum += average * Double(item.totals.tasksCompleted)
            weight += item.totals.tasksCompleted
        }

        guard weight > 0 else { return nil }
        return weightedSum / Double(weight)
    }
}

/// Display formatting for the Trends view. Fixed en_US formatting keeps the
/// output stable across machines and test runs.
enum TrendsFormat {
    private static let decimalFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        formatter.groupingSize = 3
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    private static let currencyFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .currency
        formatter.currencyCode = "USD"
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    private static let tinyCurrencyFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .currency
        formatter.currencyCode = "USD"
        formatter.minimumFractionDigits = 4
        formatter.maximumFractionDigits = 4
        return formatter
    }()

    static func count(_ value: Int) -> String {
        decimalFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func count(_ value: Double) -> String {
        count(Int(value.rounded()))
    }

    static func currency(_ value: Double) -> String {
        if value != 0, abs(value) < 0.01 {
            return tinyCurrencyFormatter.string(from: NSNumber(value: value))
                ?? String(format: "$%.4f", value)
        }
        return currencyFormatter.string(from: NSNumber(value: value))
            ?? String(format: "$%.2f", value)
    }

    static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        let percentage = value * 100
        if percentage.truncatingRemainder(dividingBy: 1) == 0 {
            return String(format: "%.0f%%", percentage)
        }
        return String(format: "%.1f%%", percentage)
    }

    static func duration(_ seconds: Double?) -> String {
        guard let seconds, seconds > 0 else { return "—" }
        return LiveFormat.elapsed(seconds)
    }

    /// Compact bucket label for chart axes: hour → "14:00", day/week → "Nov 9".
    static func bucketLabel(
        _ date: Date,
        bucket: String,
        timeZone: TimeZone = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = bucket == "hour" ? "HH:mm" : "MMM d"
        return formatter.string(from: date)
    }
}

// MARK: - Coverage (`GET /api/coverage`)

/// Adapter fidelity level in the Phase-0 telemetry matrix (L0–L3).
enum CoverageFidelity: String, CaseIterable, Sendable, Identifiable {
    case l3 = "L3"
    case l2 = "L2"
    case l1 = "L1"
    case l0 = "L0"

    var id: String { rawValue }

    /// Unknown/missing fidelities degrade to L0 (board/leases only), exactly
    /// like the web Mission Control panel.
    static func normalize(_ raw: String?) -> CoverageFidelity {
        guard let raw else { return .l0 }
        return CoverageFidelity(rawValue: raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()) ?? .l0
    }

    /// Short explanation shown as a tooltip on the summary chips.
    var help: String {
        switch self {
        case .l3: return "tool args/results"
        case .l2: return "tool names/status"
        case .l1: return "session/turn/run"
        case .l0: return "board/leases only"
        }
    }
}

/// Counts per fidelity level. Derived from `summary` when present, otherwise
/// from the harness rows (older/smaller payloads).
struct CoverageCounts: Hashable, Sendable {
    var l3: Int = 0
    var l2: Int = 0
    var l1: Int = 0
    var l0: Int = 0

    var total: Int { l3 + l2 + l1 + l0 }
    /// Harnesses instrumented above L0 (what the web badge calls "covered").
    var aboveL0: Int { l3 + l2 + l1 }

    func count(_ level: CoverageFidelity) -> Int {
        switch level {
        case .l3: return l3
        case .l2: return l2
        case .l1: return l1
        case .l0: return l0
        }
    }

    mutating func add(_ level: CoverageFidelity) {
        switch level {
        case .l3: l3 += 1
        case .l2: l2 += 1
        case .l1: l1 += 1
        case .l0: l0 += 1
        }
    }
}

/// `summary` maps fidelity level → harness ids. Decoded as a raw dictionary so
/// unknown levels and missing keys are tolerated and key casing never bites.
struct CoverageSummary: Decodable, Hashable, Sendable {
    var levels: [String: [String]]

    init(levels: [String: [String]] = [:]) {
        self.levels = levels
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        levels = (try? container.decode([String: [String]].self)) ?? [:]
    }

    func harnesses(at level: CoverageFidelity) -> [String] {
        levels[level.rawValue] ?? []
    }
}

/// One harness row in the adapter coverage matrix.
struct CoverageHarness: Decodable, Identifiable, Hashable, Sendable {
    var harness: String
    var displayName: String
    var detected: Bool
    var installed: Bool
    var fidelity: String
    var transport: String
    var lastEventAt: Date?
    var events24h: Int
    var adapterVersion: String?
    var notes: String?

    var id: String { harness.isEmpty ? displayName : harness }

    var fidelityLevel: CoverageFidelity { CoverageFidelity.normalize(fidelity) }

    /// "detected · installed" / "detected · not installed" / etc.
    var statusText: String {
        switch (detected, installed) {
        case (true, true): return "detected · installed"
        case (true, false): return "detected · not installed"
        case (false, true): return "not detected · installed"
        case (false, false): return "not detected"
        }
    }

    var title: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let harnessTrimmed = harness.trimmingCharacters(in: .whitespacesAndNewlines)
        return harnessTrimmed.isEmpty ? "Unknown harness" : harnessTrimmed
    }

    init(
        harness: String,
        displayName: String = "",
        detected: Bool = false,
        installed: Bool = false,
        fidelity: String = "L0",
        transport: String = "",
        lastEventAt: Date? = nil,
        events24h: Int = 0,
        adapterVersion: String? = nil,
        notes: String? = nil
    ) {
        self.harness = harness
        self.displayName = displayName
        self.detected = detected
        self.installed = installed
        self.fidelity = fidelity
        self.transport = transport
        self.lastEventAt = lastEventAt
        self.events24h = events24h
        self.adapterVersion = adapterVersion
        self.notes = notes
    }

    private enum CodingKeys: String, CodingKey {
        case harness
        case displayName
        case detected
        case installed
        case fidelity
        case transport
        case lastEventAt
        // `convertFromSnakeCase` maps "events_24h" -> "events24H" (the digit
        // stops the usual capitalisation), so map it explicitly.
        case events24h = "events24H"
        case adapterVersion
        case notes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        harness = try container.decodeIfPresent(String.self, forKey: .harness) ?? ""
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName) ?? ""
        detected = try container.decodeIfPresent(Bool.self, forKey: .detected) ?? false
        installed = try container.decodeIfPresent(Bool.self, forKey: .installed) ?? false
        fidelity = try container.decodeIfPresent(String.self, forKey: .fidelity) ?? "L0"
        transport = try container.decodeIfPresent(String.self, forKey: .transport) ?? ""
        lastEventAt = try container.decodeIfPresent(Date.self, forKey: .lastEventAt)
        events24h = try container.decodeIfPresent(Int.self, forKey: .events24h) ?? 0
        adapterVersion = try container.decodeIfPresent(String.self, forKey: .adapterVersion)
        notes = try container.decodeIfPresent(String.self, forKey: .notes)
    }
}

/// `GET /api/coverage` response: generated timestamp, fidelity summary and the
/// per-harness adapter matrix. Tolerant of missing/extra fields.
struct CoverageReport: Decodable, Sendable {
    var generatedAt: Date?
    var summary: CoverageSummary
    var harnesses: [CoverageHarness]

    init(
        generatedAt: Date? = nil,
        summary: CoverageSummary = CoverageSummary(),
        harnesses: [CoverageHarness] = []
    ) {
        self.generatedAt = generatedAt
        self.summary = summary
        self.harnesses = harnesses
    }

    /// Summary arrays are authoritative when present; otherwise derive counts
    /// from each harness row's fidelity.
    var counts: CoverageCounts {
        let summaryHasData = CoverageFidelity.allCases.contains {
            !summary.harnesses(at: $0).isEmpty
        }
        if summaryHasData {
            return CoverageCounts(
                l3: summary.harnesses(at: .l3).count,
                l2: summary.harnesses(at: .l2).count,
                l1: summary.harnesses(at: .l1).count,
                l0: summary.harnesses(at: .l0).count
            )
        }

        var counts = CoverageCounts()
        for item in harnesses {
            counts.add(item.fidelityLevel)
        }
        return counts
    }

    var isEmpty: Bool {
        harnesses.isEmpty && counts.total == 0
    }

    private enum CodingKeys: String, CodingKey {
        case generatedAt
        case summary
        case harnesses
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        generatedAt = try container.decodeIfPresent(Date.self, forKey: .generatedAt)
        summary = try container.decodeIfPresent(CoverageSummary.self, forKey: .summary) ?? CoverageSummary()
        harnesses = try container.decodeIfPresent([CoverageHarness].self, forKey: .harnesses) ?? []
    }
}

// MARK: - Evidence (`GET /api/evidence`)

/// Summary counters from `GET /api/evidence`.
struct EvidenceSummary: Decodable, Hashable, Sendable {
    var total: Int
    var byStatus: [String: Int]
    var byKind: [String: Int]

    init(
        total: Int = 0,
        byStatus: [String: Int] = [:],
        byKind: [String: Int] = [:]
    ) {
        self.total = total
        self.byStatus = byStatus
        self.byKind = byKind
    }

    func statusCount(_ status: String) -> Int {
        byStatus[status.lowercased()] ?? 0
    }

    func kindCount(_ kind: String) -> Int {
        byKind[kind] ?? 0
    }

    private enum CodingKeys: String, CodingKey {
        case total
        case byStatus
        case byKind
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        total = try container.decodeIfPresent(Int.self, forKey: .total) ?? 0
        byStatus = try container.decodeIfPresent([String: Int].self, forKey: .byStatus) ?? [:]
        byKind = try container.decodeIfPresent([String: Int].self, forKey: .byKind) ?? [:]
    }
}

/// One canonical evidence event from the spine. Only `id`, `ts` and `kind` are
/// guaranteed; the nested `payload.payload` object carries check/command/commit
/// /title/status and is decoded loosely as `JSONValue`.
struct EvidenceEvent: Decodable, Identifiable, Hashable, Sendable {
    var id: Int
    var ts: Date
    var kind: String
    var actor: String?
    var actorKind: String?
    var harness: String?
    var taskId: String?
    var payload: JSONValue
    var ingestedAt: Date?

    /// `payload.payload` — the canonical evidence detail object.
    var innerPayload: [String: JSONValue]? {
        payload.objectValue?["payload"]?.objectValue
    }

    /// `payload.payload.status` then `payload.status`, trimmed + lowercased.
    var status: String? {
        let inner = innerPayload?["status"]?.stringValue
        let outer = payload.objectValue?["status"]?.stringValue
        for raw in [outer, inner] {
            guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            return raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        return nil
    }

    /// One-line human summary mirroring the web panel's extraction order.
    var summaryText: String {
        let inner = innerPayload
        let fields = ["check", "command", "title", "message", "summary", "commit", "name", "path", "reason"]
        for field in fields {
            if let value = inner?[field]?.stringValue {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        let outer = payload.objectValue
        if let tool = outer?["tool_name"]?.stringValue {
            let trimmed = tool.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        if let status { return status }
        return kind
    }

    var actorLabel: String {
        guard let actor, !actor.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "unknown"
        }
        return actor
    }

    var kindGroup: String {
        kind.split(separator: ".").first.map(String.init) ?? kind
    }

    var timestamp: Date { ts }

    init(
        id: Int,
        ts: Date,
        kind: String,
        actor: String? = nil,
        actorKind: String? = nil,
        harness: String? = nil,
        taskId: String? = nil,
        payload: JSONValue = .null,
        ingestedAt: Date? = nil
    ) {
        self.id = id
        self.ts = ts
        self.kind = kind
        self.actor = actor
        self.actorKind = actorKind
        self.harness = harness
        self.taskId = taskId
        self.payload = payload
        self.ingestedAt = ingestedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case ts
        case kind
        case actor
        case actorKind
        case harness
        case taskId
        case payload
        case ingestedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        ts = try container.decode(Date.self, forKey: .ts)
        kind = try container.decode(String.self, forKey: .kind)
        actor = try container.decodeIfPresent(String.self, forKey: .actor)
        actorKind = try container.decodeIfPresent(String.self, forKey: .actorKind)
        harness = try container.decodeIfPresent(String.self, forKey: .harness)
        taskId = try container.decodeIfPresent(String.self, forKey: .taskId)
        payload = try container.decodeIfPresent(JSONValue.self, forKey: .payload) ?? .null
        ingestedAt = try container.decodeIfPresent(Date.self, forKey: .ingestedAt)
    }
}

/// `GET /api/evidence` response: oldest-first page + summary counters.
struct EvidenceReport: Decodable, Sendable {
    var events: [EvidenceEvent]
    var lastId: Int
    var summary: EvidenceSummary

    init(
        events: [EvidenceEvent] = [],
        lastId: Int = 0,
        summary: EvidenceSummary = EvidenceSummary()
    ) {
        self.events = events
        self.lastId = lastId
        self.summary = summary
    }

    var isEmpty: Bool { events.isEmpty }

    private enum CodingKeys: String, CodingKey {
        case events
        case lastId
        case summary
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        events = try container.decodeIfPresent([EvidenceEvent].self, forKey: .events) ?? []
        lastId = try container.decodeIfPresent(Int.self, forKey: .lastId) ?? 0
        summary = try container.decodeIfPresent(EvidenceSummary.self, forKey: .summary) ?? EvidenceSummary()
    }
}

/// Kind filter chips for the Evidence view. Raw values match the frozen API.
enum EvidenceKindFilter: String, CaseIterable, Identifiable, Sendable {
    case all = ""
    case testRun = "verification.test_run"
    case checkResult = "verification.check_result"
    case review = "verification.review"
    case policyDecision = "policy.decision"
    case approvalGranted = "approval.granted"
    case approvalDenied = "approval.denied"
    case artifactCreated = "artifact.created"
    case commitLinked = "commit.linked"

    var id: String { rawValue.isEmpty ? "all" : rawValue }
    var title: String { self == .all ? "All kinds" : rawValue }
    var queryValue: String? { rawValue.isEmpty ? nil : rawValue }
}

/// Status filter for the Evidence view (same vocabulary as the web panel).
enum EvidenceStatusFilter: String, CaseIterable, Identifiable, Sendable {
    case all = ""
    case passed
    case failed
    case blocked
    case ok
    case error

    var id: String { rawValue.isEmpty ? "all" : rawValue }
    var title: String { self == .all ? "All statuses" : rawValue }
    var queryValue: String? { rawValue.isEmpty ? nil : rawValue }
}

/// Typed `GET /api/evidence` query. Builds a percent-encoded URL via
/// `URLComponents`, which is also what the tests pin.
struct EvidenceQuery: Hashable, Sendable {
    var taskID: String?
    var kind: String?
    var status: String?
    var limit: Int
    var offset: Int

    init(
        taskID: String? = nil,
        kind: String? = nil,
        status: String? = nil,
        limit: Int = 100,
        offset: Int = 0
    ) {
        self.taskID = Self.normalized(taskID)
        self.kind = Self.normalized(kind)
        self.status = Self.normalized(status)
        self.limit = min(max(limit, 1), 500)
        self.offset = max(offset, 0)
    }

    var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset)),
        ]
        if let taskID { items.append(URLQueryItem(name: "task_id", value: taskID)) }
        if let kind { items.append(URLQueryItem(name: "kind", value: kind)) }
        if let status { items.append(URLQueryItem(name: "status", value: status)) }
        return items
    }

    func url(relativeTo baseURL: URL) -> URL {
        let base = baseURL.appendingPathComponent("api/evidence")
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)
        components?.queryItems = queryItems
        return components?.url ?? base
    }

    private static func normalized(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// MARK: - Traces (`GET /api/traces`, `/api/traces/{id}`)

/// One derived session trace summary. Fields are tolerant: older servers may
/// omit newer additions (`parent_trace_id`, `child_trace_ids`, `subagent_count`).
struct TraceSummary: Decodable, Identifiable, Hashable, Sendable {
    var traceId: String
    var harness: String?
    /// Optional actor (agent/user) if a server includes it in the summary;
    /// current Sugar summaries do not, so the UI falls back to harness.
    var actor: String?
    var project: String?
    var cwd: String?
    var title: String?
    var startedAt: Date?
    var endedAt: Date?
    var durationMs: Int?
    var events: Int
    var turns: Int
    var toolCalls: Int
    var models: [String]
    var tokensTotal: Int
    var status: String
    var parentTraceId: String?
    var childTraceIds: [String]
    var subagentCount: Int

    var id: String { traceId }

    var displayTitle: String {
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? traceId : trimmed
    }

    var shortID: String {
        let trimmed = traceId.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > 18 ? String(trimmed.prefix(18)) + "…" : trimmed
    }

    var statusLabel: String {
        let normalized = status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized.isEmpty ? "unknown" : normalized
    }

    /// Prefer an explicit actor when a server supplies one; otherwise show the
    /// harness as the agent identity (current summaries have no actor field).
    var agentLabel: String? {
        let explicit = actor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !explicit.isEmpty { return explicit }
        let harnessName = harness?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return harnessName.isEmpty ? nil : harnessName
    }

    var durationText: String {
        guard let durationMs, durationMs > 0 else { return "—" }
        return TaskFormat.duration(Double(durationMs) / 1000)
    }

    var tokensText: String {
        TraceFormat.tokens(tokensTotal)
    }

    init(
        traceId: String,
        harness: String? = nil,
        actor: String? = nil,
        project: String? = nil,
        cwd: String? = nil,
        title: String? = nil,
        startedAt: Date? = nil,
        endedAt: Date? = nil,
        durationMs: Int? = nil,
        events: Int = 0,
        turns: Int = 0,
        toolCalls: Int = 0,
        models: [String] = [],
        tokensTotal: Int = 0,
        status: String = "unknown",
        parentTraceId: String? = nil,
        childTraceIds: [String] = [],
        subagentCount: Int = 0
    ) {
        self.traceId = traceId
        self.harness = harness
        self.actor = actor
        self.project = project
        self.cwd = cwd
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationMs = durationMs
        self.events = events
        self.turns = turns
        self.toolCalls = toolCalls
        self.models = models
        self.tokensTotal = tokensTotal
        self.status = status
        self.parentTraceId = parentTraceId
        self.childTraceIds = childTraceIds
        self.subagentCount = subagentCount
    }

    private enum CodingKeys: String, CodingKey {
        case traceId
        case harness
        case actor
        case project
        case cwd
        case title
        case startedAt
        case endedAt
        case durationMs
        case events
        case turns
        case toolCalls
        case models
        case tokensTotal
        case status
        case parentTraceId
        case childTraceIds
        case subagentCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        traceId = try container.decodeIfPresent(String.self, forKey: .traceId) ?? ""
        harness = try container.decodeIfPresent(String.self, forKey: .harness)
        actor = try container.decodeIfPresent(String.self, forKey: .actor)
        project = try container.decodeIfPresent(String.self, forKey: .project)
        cwd = try container.decodeIfPresent(String.self, forKey: .cwd)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
        endedAt = try container.decodeIfPresent(Date.self, forKey: .endedAt)
        durationMs = try container.decodeIfPresent(Int.self, forKey: .durationMs)
        events = try container.decodeIfPresent(Int.self, forKey: .events) ?? 0
        turns = try container.decodeIfPresent(Int.self, forKey: .turns) ?? 0
        toolCalls = try container.decodeIfPresent(Int.self, forKey: .toolCalls) ?? 0
        models = try container.decodeIfPresent([String].self, forKey: .models) ?? []
        tokensTotal = try container.decodeIfPresent(Int.self, forKey: .tokensTotal) ?? 0
        status = try container.decodeIfPresent(String.self, forKey: .status) ?? "unknown"
        parentTraceId = try container.decodeIfPresent(String.self, forKey: .parentTraceId)
        childTraceIds = try container.decodeIfPresent([String].self, forKey: .childTraceIds) ?? []
        subagentCount = try container.decodeIfPresent(Int.self, forKey: .subagentCount) ?? 0
    }
}

/// `GET /api/traces` envelope.
struct TraceListResponse: Decodable, Sendable {
    var traces: [TraceSummary]

    init(traces: [TraceSummary] = []) {
        self.traces = traces
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        traces = try container.decodeIfPresent([TraceSummary].self, forKey: .traces) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case traces
    }
}

/// One span in a derived trace. `input`, `output` and `attributes` are deliberately
/// loosely typed: the server bounds/projects them, and the UI only previews a
/// few fields rather than promising a stable schema for every harness.
struct TraceSpan: Decodable, Identifiable, Hashable, Sendable {
    var spanId: String
    var parentSpanId: String?
    var kind: String
    var name: String
    var actor: String?
    var harness: String?
    var model: String?
    var status: String
    var start: Date?
    var end: Date?
    var durationMs: Int?
    var project: String?
    var cwd: String?
    var input: JSONValue
    var output: JSONValue
    var attributes: JSONValue

    var id: String { spanId }

    var statusLabel: String {
        let normalized = status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized.isEmpty ? "unknown" : normalized
    }

    var durationText: String {
        guard let durationMs, durationMs > 0 else { return "—" }
        return TaskFormat.duration(Double(durationMs) / 1000)
    }

    /// Short attribute preview used by the timeline row: the first scalar
    /// attribute/input value, never dumping nested prompt or payload blobs.
    var summaryPreview: String {
        if let attributesObject = attributes.objectValue {
            for key in ["event_kind", "status", "tool_name", "model", "summary"] {
                if let value = attributesObject[key]?.scalarText, !value.isEmpty {
                    return value
                }
            }
        }
        if let inputObject = input.objectValue {
            for key in ["command", "query", "path", "file", "description", "title"] {
                if let value = inputObject[key]?.scalarText, !value.isEmpty {
                    return value
                }
            }
        }
        return ""
    }

    init(
        spanId: String,
        parentSpanId: String? = nil,
        kind: String,
        name: String,
        actor: String? = nil,
        harness: String? = nil,
        model: String? = nil,
        status: String = "unknown",
        start: Date? = nil,
        end: Date? = nil,
        durationMs: Int? = nil,
        project: String? = nil,
        cwd: String? = nil,
        input: JSONValue = .null,
        output: JSONValue = .null,
        attributes: JSONValue = .null
    ) {
        self.spanId = spanId
        self.parentSpanId = parentSpanId
        self.kind = kind
        self.name = name
        self.actor = actor
        self.harness = harness
        self.model = model
        self.status = status
        self.start = start
        self.end = end
        self.durationMs = durationMs
        self.project = project
        self.cwd = cwd
        self.input = input
        self.output = output
        self.attributes = attributes
    }

    private enum CodingKeys: String, CodingKey {
        case spanId
        case parentSpanId
        case kind
        case name
        case actor
        case harness
        case model
        case status
        case start
        case end
        case durationMs
        case project
        case cwd
        case input
        case output
        case attributes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        spanId = try container.decodeIfPresent(String.self, forKey: .spanId) ?? ""
        parentSpanId = try container.decodeIfPresent(String.self, forKey: .parentSpanId)
        kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? "event"
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? kind
        actor = try container.decodeIfPresent(String.self, forKey: .actor)
        harness = try container.decodeIfPresent(String.self, forKey: .harness)
        model = try container.decodeIfPresent(String.self, forKey: .model)
        status = try container.decodeIfPresent(String.self, forKey: .status) ?? "unknown"
        start = try container.decodeIfPresent(Date.self, forKey: .start)
        end = try container.decodeIfPresent(Date.self, forKey: .end)
        durationMs = try container.decodeIfPresent(Int.self, forKey: .durationMs)
        project = try container.decodeIfPresent(String.self, forKey: .project)
        cwd = try container.decodeIfPresent(String.self, forKey: .cwd)
        input = try container.decodeIfPresent(JSONValue.self, forKey: .input) ?? .null
        output = try container.decodeIfPresent(JSONValue.self, forKey: .output) ?? .null
        attributes = try container.decodeIfPresent(JSONValue.self, forKey: .attributes) ?? .null
    }
}

/// `GET /api/traces/{id}` envelope.
struct TraceDetail: Decodable, Sendable {
    var trace: TraceSummary
    var spans: [TraceSpan]

    init(trace: TraceSummary, spans: [TraceSpan] = []) {
        self.trace = trace
        self.spans = spans
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        trace = try container.decode(TraceSummary.self, forKey: .trace)
        spans = try container.decodeIfPresent([TraceSpan].self, forKey: .spans) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case trace
        case spans
    }
}

/// Pure trace presentation helpers (tested without a UI).
enum TraceFormat {
    static func tokens(_ value: Int) -> String {
        if value <= 0 { return "0" }
        if value >= 1_000_000 {
            return String(format: "%.1fM", Double(value) / 1_000_000)
        }
        if value >= 1_000 {
            return String(format: "%.1fk", Double(value) / 1_000)
        }
        return String(value)
    }

    /// Flatten a bounded JSON object into a short one-line preview. Arrays of
    /// scalars are joined; nested objects are summarized by key count.
    static func preview(_ value: JSONValue, maxLength: Int = 180) -> String {
        let text: String
        if let scalar = value.scalarText {
            text = scalar
        } else if let object = value.objectValue {
            let parts = object.keys.sorted().prefix(6).compactMap { key -> String? in
                guard let value = object[key]?.scalarText, !value.isEmpty else { return nil }
                return "\(key)=\(value)"
            }
            text = parts.joined(separator: " · ")
        } else if let array = value.arrayValue {
            text = array.compactMap(\.scalarText).prefix(10).joined(separator: ", ")
        } else {
            text = ""
        }
        return text.count > maxLength ? String(text.prefix(maxLength)) + "…" : text
    }
}

// MARK: - Audit / observed AIBOM (`GET /api/aibom`)

struct AibomScope: Decodable, Hashable, Sendable {
    var project: String?
    var since: String?

    init(project: String? = nil, since: String? = nil) {
        self.project = project
        self.since = since
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        project = try container.decodeIfPresent(String.self, forKey: .project)
        since = try container.decodeIfPresent(String.self, forKey: .since)
    }

    private enum CodingKeys: String, CodingKey {
        case project
        case since
    }
}

struct AibomComponent: Decodable, Identifiable, Hashable, Sendable {
    var type: String
    var name: String
    var events: Int
    var projects: [String]
    var firstSeen: String?
    var lastSeen: String?

    var id: String { "\(type)|\(name)" }

    init(
        type: String,
        name: String,
        events: Int = 0,
        projects: [String] = [],
        firstSeen: String? = nil,
        lastSeen: String? = nil
    ) {
        self.type = type
        self.name = name
        self.events = events
        self.projects = projects
        self.firstSeen = firstSeen
        self.lastSeen = lastSeen
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case name
        case events
        case projects
        case firstSeen
        case lastSeen
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decodeIfPresent(String.self, forKey: .type) ?? "component"
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "unknown"
        events = try container.decodeIfPresent(Int.self, forKey: .events) ?? 0
        projects = try container.decodeIfPresent([String].self, forKey: .projects) ?? []
        firstSeen = try container.decodeIfPresent(String.self, forKey: .firstSeen)
        lastSeen = try container.decodeIfPresent(String.self, forKey: .lastSeen)
    }
}

struct AibomCoverage: Decodable, Hashable, Sendable {
    var byHarness: [String: Int]
    var byFidelity: [String: Int]

    init(byHarness: [String: Int] = [:], byFidelity: [String: Int] = [:]) {
        self.byHarness = byHarness
        self.byFidelity = byFidelity
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        byHarness = try container.decodeIfPresent([String: Int].self, forKey: .byHarness) ?? [:]
        byFidelity = try container.decodeIfPresent([String: Int].self, forKey: .byFidelity) ?? [:]
    }

    private enum CodingKeys: String, CodingKey {
        case byHarness
        case byFidelity
    }
}

/// `GET /api/aibom` response (`sugar.aibom.v0`). Observed runtime inventory only;
/// the limitations array is required for the "not a complete AIBOM" caveat.
struct AibomReport: Decodable, Sendable {
    var schema: String
    var generatedAt: Date?
    var scope: AibomScope
    var components: [AibomComponent]
    var coverage: AibomCoverage
    var limitations: [String]
    var eventsScanned: Int
    var componentLimit: Int
    var truncated: Bool

    var isEmpty: Bool { components.isEmpty }

    /// Count by component type, e.g. model/harness/tool/mcp_server/artifact.
    var countsByType: [(type: String, count: Int)] {
        let counts = Dictionary(grouping: components, by: \.type).mapValues(\.count)
        return counts.sorted { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            return lhs.key < rhs.key
        }.map { (type: $0.key, count: $0.value) }
    }

    init(
        schema: String = "sugar.aibom.v0",
        generatedAt: Date? = nil,
        scope: AibomScope = AibomScope(),
        components: [AibomComponent] = [],
        coverage: AibomCoverage = AibomCoverage(),
        limitations: [String] = [],
        eventsScanned: Int = 0,
        componentLimit: Int = 250,
        truncated: Bool = false
    ) {
        self.schema = schema
        self.generatedAt = generatedAt
        self.scope = scope
        self.components = components
        self.coverage = coverage
        self.limitations = limitations
        self.eventsScanned = eventsScanned
        self.componentLimit = componentLimit
        self.truncated = truncated
    }

    private enum CodingKeys: String, CodingKey {
        case schema
        case generatedAt
        case scope
        case components
        case coverage
        case limitations
        case eventsScanned
        case componentLimit
        case truncated
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schema = try container.decodeIfPresent(String.self, forKey: .schema) ?? "sugar.aibom.v0"
        generatedAt = try container.decodeIfPresent(Date.self, forKey: .generatedAt)
        scope = try container.decodeIfPresent(AibomScope.self, forKey: .scope) ?? AibomScope()
        components = try container.decodeIfPresent([AibomComponent].self, forKey: .components) ?? []
        coverage = try container.decodeIfPresent(AibomCoverage.self, forKey: .coverage) ?? AibomCoverage()
        limitations = try container.decodeIfPresent([String].self, forKey: .limitations) ?? []
        eventsScanned = try container.decodeIfPresent(Int.self, forKey: .eventsScanned) ?? 0
        componentLimit = try container.decodeIfPresent(Int.self, forKey: .componentLimit) ?? 250
        truncated = try container.decodeIfPresent(Bool.self, forKey: .truncated) ?? false
    }
}

extension JSONValue {
    /// Scalar text for previews; objects/arrays/nil produce `nil`.
    var scalarText: String? {
        switch self {
        case .string(let value): return value
        case .number(let value):
            return value == value.rounded() ? String(Int(value)) : String(value)
        case .bool(let value): return value ? "true" : "false"
        case .null, .array, .object: return nil
        }
    }
}
