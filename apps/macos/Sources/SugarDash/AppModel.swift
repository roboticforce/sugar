import AppKit
import Foundation
import Observation

// MARK: - Sidebar filter

enum StatusFilter: String, CaseIterable, Identifiable {
    case all
    case pending
    case active
    case hold
    case completed
    case failed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All Tasks"
        case .pending: return "Pending"
        case .active: return "Active"
        case .hold: return "On Hold"
        case .completed: return "Completed"
        case .failed: return "Failed"
        }
    }

    /// `nil` for "All"; otherwise the exact `status` value used by the API.
    var statusValue: String? {
        self == .all ? nil : rawValue
    }

    var systemImage: String {
        switch self {
        case .all: return "tray.full"
        case .pending: return "circle.dashed"
        case .active: return "play.circle"
        case .hold: return "pause.circle"
        case .completed: return "checkmark.circle"
        case .failed: return "xmark.octagon"
        }
    }
}

// MARK: - Sidebar selection

/// The sidebar has one selection; task filters, the Live floor and the
/// Activity feed share it so only one row is highlighted at a time.
enum SidebarItem: Hashable {
    case status(StatusFilter)
    case live
    case activity
    case trends
    case traces
    case coverage
    case evidence
    case audit
}

/// Top-level middle-pane views. Persisted with `@AppStorage` in ContentView so
/// relaunching the app returns to the last view (default: Tasks).
enum AppSection: String, CaseIterable, Identifiable {
    case tasks
    case live
    case activity
    case trends
    case traces
    case coverage
    case evidence
    case audit

    var id: String { rawValue }

    /// Stable display name for accessibility / persistence diagnostics.
    var title: String {
        switch self {
        case .tasks: return "Tasks"
        case .live: return "Live"
        case .activity: return "Activity"
        case .trends: return "Trends"
        case .traces: return "Traces"
        case .coverage: return "Coverage"
        case .evidence: return "Evidence"
        case .audit: return "Audit"
        }
    }
}

// MARK: - Store

/// Single source of truth for the UI.
///
/// The SSE `snapshot` is authoritative: it replaces local state on connect and
/// after every reconnect. Live edits arrive as `upsert` / `delete` / `stats`
/// events. The store also applies its own write responses locally so the UI
/// reacts immediately; the next SSE event reconciles if anything differs.
@MainActor
@Observable
final class AppModel {
    enum ConnectionState: Equatable {
        case idle
        case connecting
        case connected
        case reconnecting
        case offline

        var label: String {
            switch self {
            case .idle: return "Idle"
            case .connecting: return "Connecting…"
            case .connected: return "Live"
            case .reconnecting: return "Reconnecting…"
            case .offline: return "Offline"
            }
        }
    }

    /// Where the Live floor's data comes from: a fresh presence snapshot, or
    /// the task-lease fallback for older servers / dropped presence.
    enum PresenceSource: Equatable {
        case presence(updatedAt: Date)
        case derived
    }

    static let defaultServerURL = "http://127.0.0.1:7331"
    static let serverURLDefaultsKey = "SugarDash.serverURL"
    /// Upper bound for the in-memory activity feed (the browser client uses
    /// the same 500-event window).
    static let activityLimit = 500

    // Authoritative queue state (from the SSE snapshot + deltas).
    private(set) var tasks: [Task] = []
    private(set) var stats: Stats?
    private(set) var health: Health?
    private(set) var taskTypes: [TaskType] = []
    private(set) var taskTypesError: String?

    // Live activity feed (`GET /api/activity` + SSE `activity`). Newest first;
    // the spine is a separate, optional surface (§11), so a missing endpoint
    // only degrades this pane and never raises the global error banner.
    private(set) var activityEvents: [ActivityEvent] = []
    private(set) var activityUnavailable = false
    /// Bumped whenever a batch of activity arrives (SSE or initial REST load).
    /// The Live header watches this to pulse its dot, so watchers *see* work
    /// happening even without reading a line.
    private(set) var activityPulse = 0

    // Ephemeral live presence: the latest `presence` SSE payload. Never
    // persisted server-side; replaced outright on every event and cleared when
    // switching servers. `liveAgents` falls back to task leases when absent or
    // stale (older servers); see `presenceSource(at:)`.
    private(set) var presence: PresenceSnapshot?

    // Trends (`GET /api/trends`): a separate REST surface with its own loading,
    // error and "older server" states. Only fetched while the pane is visible.
    var trendsRange: TrendsRange = .week
    var trendsDimension: TrendsDimension = .actor
    var trendsMetric: TrendsMetric = .completed
    private(set) var trends: TrendsResponse?
    private(set) var trendsLoading = false
    private(set) var trendsError: String?
    /// True when the server predates /api/trends (404) — render a clear
    /// "not available on this server" state instead of a generic error.
    private(set) var trendsUnavailable = false
    private var trendsGeneration = 0

    // Coverage (`GET /api/coverage`) — read-only Mission Control parity.
    private(set) var coverage: CoverageReport?
    private(set) var coverageLoading = false
    private(set) var coverageError: String?
    /// True when the endpoint is missing/disabled on this server (404/503).
    private(set) var coverageUnavailable = false
    /// Local fetch time (not the server's generated_at) for "updated Xs ago".
    private(set) var coverageFetchedAt: Date?
    private var coverageGeneration = 0

    // Evidence (`GET /api/evidence`) — read-only verification/policy/approval
    // feed with filters, refreshed only while the pane is visible.
    var evidenceTaskID: String = ""
    var evidenceKind: EvidenceKindFilter = .all
    var evidenceStatus: EvidenceStatusFilter = .all
    private(set) var evidence: EvidenceReport?
    private(set) var evidenceLoading = false
    private(set) var evidenceError: String?
    private(set) var evidenceUnavailable = false
    /// Local fetch time for "updated Xs ago".
    private(set) var evidenceFetchedAt: Date?
    private var evidenceGeneration = 0

    // Traces (`GET /api/traces`, `/api/traces/{id}`) — derived from the event
    // spine; a missing/failed endpoint degrades to an explicit unavailable state.
    private(set) var traces: [TraceSummary] = []
    private(set) var tracesLoading = false
    private(set) var tracesError: String?
    private(set) var tracesUnavailable = false
    private(set) var tracesFetchedAt: Date?
    private var tracesGeneration = 0
    private(set) var traceDetail: TraceDetail?
    private(set) var traceDetailLoading = false
    private(set) var traceDetailError: String?
    private(set) var traceDetailUnavailable = false
    private var traceDetailGeneration = 0
    var selectedTraceID: String?

    // Audit / observed AIBOM (`GET /api/aibom`).
    private(set) var aibom: AibomReport?
    private(set) var aibomLoading = false
    private(set) var aibomError: String?
    private(set) var aibomUnavailable = false
    private(set) var aibomFetchedAt: Date?
    private var aibomGeneration = 0

    // Remote auth. The token lives only in memory after being loaded from the
    // injected TokenStore; it is never put in UserDefaults, diagnostics, logs,
    // the activity spine or a UI string.
    private let tokenStore: TokenStore
    private var token: String?
    private(set) var hasRemoteToken = false
    private(set) var tokenPersistenceWarning: String?
    /// True when the server answered 401/403; the UI shows an explicit auth
    /// state instead of a generic connection error.
    private(set) var isUnauthorized = false
    private(set) var authorizationMessage: String?

    // Connection state.
    private(set) var connection: ConnectionState = .idle
    private(set) var hasEverConnected = false
    private(set) var lastError: String?
    private(set) var serverVersion: String?

    // UI state.
    var statusFilter: StatusFilter = .all
    var selection: Task.ID?
    var searchText: String = ""
    /// True while the sidebar's Activity row is selected; the middle pane
    /// switches from the task list to the feed. Default (false) is the task
    /// list, which keeps the existing app behaviour unchanged.
    var showsActivity = false
    /// True while the sidebar's Live row is selected; the middle pane shows the
    /// "Agents at work" floor. Mutually exclusive with `showsActivity`.
    var showsLive = false
    /// True while the sidebar's Trends row is selected; the middle pane shows
    /// the Charts-based analytics view. Mutually exclusive with the above.
    var showsTrends = false
    /// True while the sidebar's Coverage row is selected.
    var showsCoverage = false
    /// True while the sidebar's Evidence row is selected.
    var showsEvidence = false
    /// True while the sidebar's Traces row is selected.
    var showsTraces = false
    /// True while the sidebar's Audit row is selected.
    var showsAudit = false

    // Configuration.
    private(set) var serverURLString: String
    private var client: APIClient
    private let defaults: UserDefaults

    // Stream lifecycle.
    private var streamTask: AsyncTask<Void, Never>?
    private var streamGeneration = 0
    private var backoff: Double = 1
    /// Deduplicates a start()-time load against the load issued when the
    /// stream's first event arrives (both want the same REST snapshot).
    private var activityLoadInFlight = false

    init(
        defaults: UserDefaults = .standard,
        tokenStore: TokenStore = KeychainTokenStore()
    ) {
        self.defaults = defaults
        self.tokenStore = tokenStore
        let saved = defaults.string(forKey: Self.serverURLDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let initialURL = (saved?.isEmpty == false ? saved! : Self.defaultServerURL)
        self.serverURLString = initialURL
        let storedToken = tokenStore.loadToken()?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let initialToken = (storedToken?.isEmpty == false) ? storedToken : nil
        self.token = initialToken
        self.hasRemoteToken = initialToken != nil
        self.client = APIClient(
            baseURL: URL(string: initialURL) ?? URL(string: Self.defaultServerURL)!,
            token: initialToken
        )
    }

    // MARK: - Derived state

    var pendingCount: Int { count(for: .pending) }
    var activeCount: Int { count(for: .active) }
    var holdCount: Int { count(for: .hold) }
    var completedCount: Int { count(for: .completed) }
    var failedCount: Int { count(for: .failed) }

    var isReadOnly: Bool { health?.readOnly == true }

    /// True before the first successful connection, while failing to connect.
    var isUnreachable: Bool {
        tasks.isEmpty && !hasEverConnected && connection == .offline
    }

    var selectedTask: Task? {
        guard let selection else { return nil }
        return tasks.first { $0.id == selection }
    }

    var filteredTasks: [Task] {
        var result = tasks

        if let status = statusFilter.statusValue {
            result = result.filter { $0.status == status }
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !query.isEmpty {
            result = result.filter { task in
                task.title.lowercased().contains(query)
                    || task.description.lowercased().contains(query)
                    || task.type.lowercased().contains(query)
                    || (task.assignedAgent?.lowercased().contains(query) ?? false)
                    || task.id.lowercased().contains(query)
            }
        }

        return result.sorted { lhs, rhs in
            let left = lhs.createdAt ?? lhs.updatedAt ?? .distantPast
            let right = rhs.createdAt ?? rhs.updatedAt ?? .distantPast
            if left != right { return left > right }
            return lhs.id < rhs.id
        }
    }

    func count(for filter: StatusFilter) -> Int {
        guard let status = filter.statusValue else {
            return stats?.total ?? tasks.count
        }
        if let stats {
            return stats.count(status)
        }
        return tasks.filter { $0.status == status }.count
    }

    // MARK: - Live floor (presence + task-lease fallback)

    /// Fresh presence wins; otherwise derive agents from active, claimed tasks.
    /// `now` is injected so tests (and the ticking UI) control staleness.
    func presenceSource(at now: Date = Date()) -> PresenceSource {
        if let presence, let updatedAt = presence.ts, presence.isFresh(at: now) {
            return .presence(updatedAt: updatedAt)
        }
        return .derived
    }

    func liveAgents(at now: Date = Date()) -> [LiveAgent] {
        switch presenceSource(at: now) {
        case .presence:
            return presence?.agents ?? []
        case .derived:
            return LiveAgent.derived(from: tasks)
        }
    }

    /// The floor's agents, newest presence / task state at the moment of
    /// evaluation. The pane re-evaluates this inside a 1 s TimelineView.
    var liveAgents: [LiveAgent] {
        liveAgents(at: Date())
    }

    /// One group per actor, each with its cards (tasks) in working order.
    var liveAgentGroups: [LiveAgentGroup] {
        LiveAgent.groupedByActor(liveAgents)
    }

    var workingAgentsByActor: [String: [LiveAgent]] {
        Dictionary(grouping: liveAgents, by: \.actor)
    }

    /// Distinct actors currently working (what the toolbar chip counts).
    var liveAgentCount: Int {
        Set(liveAgents.map(\.actor)).count
    }

    /// Distinct active tasks currently being worked (cards on the floor).
    var liveTaskCount: Int {
        liveAgents.count
    }

    /// The currently selected top-level view (Tasks is the default).
    var activeSection: AppSection {
        if showsAudit { return .audit }
        if showsEvidence { return .evidence }
        if showsTraces { return .traces }
        if showsCoverage { return .coverage }
        if showsTrends { return .trends }
        if showsLive { return .live }
        if showsActivity { return .activity }
        return .tasks
    }

    /// Switch the middle pane; all section flags are mutually exclusive.
    func selectSection(_ section: AppSection) {
        showsLive = section == .live
        showsActivity = section == .activity
        showsTrends = section == .trends
        showsTraces = section == .traces
        showsCoverage = section == .coverage
        showsEvidence = section == .evidence
        showsAudit = section == .audit
    }

    /// Restore the view persisted by `@AppStorage` (unknown values → Tasks).
    func restoreSection(raw: String) {
        selectSection(AppSection(rawValue: raw) ?? .tasks)
    }

    /// Sidebar/toolbar entry point: show the Live floor.
    func showLive() {
        selectSection(.live)
    }

    /// Counterpart for the Activity row / empty-state escape hatch.
    func showActivity() {
        selectSection(.activity)
    }

    /// Sidebar entry point: show the Charts-based Trends view.
    func showTrends() {
        selectSection(.trends)
    }

    /// Sidebar entry point: show the Mission Control coverage matrix.
    func showCoverage() {
        selectSection(.coverage)
    }

    /// Sidebar entry point: show the derived Traces explorer.
    func showTraces() {
        selectSection(.traces)
    }

    /// Sidebar entry point: show the Audit / observed AIBOM view.
    func showAudit() {
        selectSection(.audit)
    }

    /// Sidebar entry point: show the Mission Control evidence feed.
    func showEvidence() {
        selectSection(.evidence)
    }

    // MARK: - Live action (what each agent is doing right now)

    /// Latest activity line for one agent: task-id match first, actor fallback,
    /// both constrained to a 120 s freshness window.
    func latestAction(for agent: LiveAgent, at now: Date = Date()) -> AgentAction? {
        ActivityInsight.latestAction(for: agent, in: activityEvents, now: now)
    }

    /// Last activity events for one task, newest first (task-detail strip).
    func taskActivity(forTask taskId: String, limit: Int = 5) -> [ActivityEvent] {
        ActivityInsight.recentEvents(forTask: taskId, in: activityEvents, limit: limit)
    }

    /// Activity events in the last minute, for the console's "N ev/min".
    func activityRate(at now: Date = Date()) -> Int {
        ActivityInsight.eventsPerMinute(activityEvents, now: now)
    }

    // MARK: - Trends (REST, only while visible)

    /// Changes whenever the range/dimension changes. TrendsPane binds its
    /// `.task(id:)` to this, so a change cancels the old loop/load and starts a
    /// fresh one; leaving the pane cancels it too (no polling when hidden).
    var trendsQueryKey: String {
        "\(trendsRange.rawValue)-\(trendsDimension.rawValue)"
    }

    /// Load immediately, then every ~30 s while the caller is alive. The task
    /// is cancelled by SwiftUI when the Trends pane disappears or the query changes.
    func runTrendsRefreshLoop() async {
        guard showsTrends else { return }
        while !_Concurrency.Task.isCancelled {
            await loadTrends()
            if _Concurrency.Task.isCancelled { return }
            do {
                try await _Concurrency.Task.sleep(for: .seconds(30))
            } catch {
                return
            }
        }
    }

    /// Manual refresh button / retry.
    func refreshTrends() {
        AsyncTask<Void, Never> { [weak self] in
            guard let self else { return }
            await self.loadTrends()
        }
    }

    /// Fetches `/api/trends` for the current range/dimension. Stale responses
    /// are discarded (generation token) and cancellation is silent.
    func loadTrends(now: Date = Date()) async {
        trendsGeneration += 1
        let generation = trendsGeneration
        let client = self.client
        let range = trendsRange
        let dimension = trendsDimension
        trendsLoading = true

        defer {
            if generation == trendsGeneration {
                trendsLoading = false
            }
        }

        do {
            let response = try await client.trends(
                range: range,
                dimension: dimension,
                now: now
            )
            guard generation == trendsGeneration,
                  !_Concurrency.Task.isCancelled,
                  self.client.baseURL == client.baseURL else {
                return
            }
            trends = response
            trendsError = nil
            trendsUnavailable = false
        } catch {
            guard generation == trendsGeneration else { return }
            if _Concurrency.Task.isCancelled { return }

            if let apiError = error as? APIClient.APIError,
               case .server(let status, _, _) = apiError,
               status == 404 {
                trends = nil
                trendsUnavailable = true
                trendsError = nil
            } else {
                trendsUnavailable = false
                trendsError = recordError(error)
            }
        }
    }

    // MARK: - Coverage (REST, only while visible)

    /// Immediate load, then every ~15 s while the caller is alive (matches the
    /// web Mission Control panel). SwiftUI cancels the task when the pane hides.
    func runCoverageRefreshLoop() async {
        guard showsCoverage else { return }
        while !_Concurrency.Task.isCancelled {
            await loadCoverage()
            if _Concurrency.Task.isCancelled { return }
            do {
                try await _Concurrency.Task.sleep(for: .seconds(15))
            } catch {
                return
            }
        }
    }

    func refreshCoverage() {
        AsyncTask<Void, Never> { [weak self] in
            guard let self else { return }
            await self.loadCoverage()
        }
    }

    func loadCoverage() async {
        coverageGeneration += 1
        let generation = coverageGeneration
        let client = self.client
        coverageLoading = true

        defer {
            if generation == coverageGeneration {
                coverageLoading = false
            }
        }

        do {
            let report = try await client.coverage()
            guard generation == coverageGeneration,
                  !_Concurrency.Task.isCancelled,
                  self.client.baseURL == client.baseURL else {
                return
            }
            coverage = report
            coverageError = nil
            coverageUnavailable = false
            coverageFetchedAt = Date()
        } catch {
            guard generation == coverageGeneration else { return }
            if _Concurrency.Task.isCancelled { return }

            if Self.isUnavailableEndpointError(error) {
                coverage = nil
                coverageUnavailable = true
                coverageError = nil
            } else {
                coverageUnavailable = false
                coverageError = recordError(error)
            }
        }
    }

    // MARK: - Evidence (REST, only while visible)

    var evidenceQuery: EvidenceQuery {
        EvidenceQuery(
            taskID: evidenceTaskID,
            kind: evidenceKind.queryValue,
            status: evidenceStatus.queryValue,
            limit: 100
        )
    }

    /// Restarts the visible-only refresh loop when the filters change.
    var evidenceQueryKey: String {
        "\(evidenceTaskID.trimmingCharacters(in: .whitespacesAndNewlines))|\(evidenceKind.id)|\(evidenceStatus.id)"
    }

    func runEvidenceRefreshLoop() async {
        guard showsEvidence else { return }
        while !_Concurrency.Task.isCancelled {
            await loadEvidence()
            if _Concurrency.Task.isCancelled { return }
            do {
                try await _Concurrency.Task.sleep(for: .seconds(15))
            } catch {
                return
            }
        }
    }

    func refreshEvidence() {
        AsyncTask<Void, Never> { [weak self] in
            guard let self else { return }
            await self.loadEvidence()
        }
    }

    func loadEvidence() async {
        evidenceGeneration += 1
        let generation = evidenceGeneration
        let client = self.client
        let query = evidenceQuery
        evidenceLoading = true

        defer {
            if generation == evidenceGeneration {
                evidenceLoading = false
            }
        }

        do {
            let report = try await client.evidence(query)
            guard generation == evidenceGeneration,
                  !_Concurrency.Task.isCancelled,
                  self.client.baseURL == client.baseURL else {
                return
            }
            evidence = report
            evidenceError = nil
            evidenceUnavailable = false
            evidenceFetchedAt = Date()
        } catch {
            guard generation == evidenceGeneration else { return }
            if _Concurrency.Task.isCancelled { return }

            if Self.isUnavailableEndpointError(error) {
                evidence = nil
                evidenceUnavailable = true
                evidenceError = nil
            } else {
                evidenceUnavailable = false
                evidenceError = recordError(error)
            }
        }
    }

    /// 404/405/503 mean "this server does not expose the optional endpoint";
    /// render the parity fallback instead of a generic error.
    static func isUnavailableEndpointError(_ error: Error) -> Bool {
        guard let apiError = error as? APIClient.APIError,
              case .server(let status, _, _) = apiError else {
            return false
        }
        return status == 404 || status == 405 || status == 503
    }

    /// True for HTTP 401/403 from a bearer-authenticated dashboard.
    static func isAuthorizationError(_ error: Error) -> Bool {
        guard let apiError = error as? APIClient.APIError,
              case .server(let status, _, _) = apiError else {
            return false
        }
        return status == 401 || status == 403
    }

    // MARK: - Remote token auth

    /// Applies a bearer token for remote/team dashboards. Empty input clears it.
    /// Returns false only for a token containing newlines/control characters.
    /// The token is saved to the injected TokenStore (Keychain in the app) and
    /// is never written to UserDefaults or any log/diagnostic string.
    @discardableResult
    func applyRemoteToken(_ raw: String, reconnect: Bool = true) -> Bool {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty {
            clearRemoteToken(reconnect: reconnect)
            return true
        }
        guard !cleaned.contains(where: { $0.isNewline || $0.isControlCharacter }) else {
            return false
        }

        token = cleaned
        let persisted = tokenStore.saveToken(cleaned)
        tokenPersistenceWarning = persisted
            ? nil
            : "The token is active for this session but could not be saved to Keychain."
        hasRemoteToken = true
        isUnauthorized = false
        authorizationMessage = nil
        lastError = nil
        rebuildClient()

        if reconnect {
            connect(resetBackoff: true)
            loadMetadata()
        }
        return true
    }

    func clearRemoteToken(reconnect: Bool = true) {
        tokenStore.clearToken()
        token = nil
        hasRemoteToken = false
        tokenPersistenceWarning = nil
        isUnauthorized = false
        authorizationMessage = nil
        rebuildClient()
        if reconnect {
            connect(resetBackoff: true)
            loadMetadata()
        }
    }

    private func rebuildClient() {
        guard let url = URL(string: serverURLString) else { return }
        client = APIClient(baseURL: url, token: token)
    }

    /// Web Mission Control URL. Includes the token as the documented
    /// `?token=` query parameter when one is configured; callers must warn that
    /// browser history/proxies can see it (see the Audit pane limitation).
    var webUIURL: URL? {
        guard var components = URLComponents(
            url: URL(string: serverURLString) ?? URL(string: Self.defaultServerURL)!,
            resolvingAgainstBaseURL: false
        ) else {
            return nil
        }
        if let token, !token.isEmpty {
            components.queryItems = [URLQueryItem(name: "token", value: token)]
        }
        return components.url
    }

    /// Central error hook: converts to a user-facing string and records the
    /// explicit unauthorized state for 401/403. Never includes the token.
    private func recordError(_ error: Error) -> String {
        let message = friendlyMessage(error)
        if Self.isAuthorizationError(error) {
            isUnauthorized = true
            authorizationMessage = message
        }
        return message
    }

    // MARK: - Traces (REST, only while visible)

    /// Loads the trace list, then every 20 s while the pane stays visible.
    func runTracesRefreshLoop() async {
        guard showsTraces else { return }
        while !_Concurrency.Task.isCancelled {
            await loadTraces()
            if _Concurrency.Task.isCancelled { return }
            do {
                try await _Concurrency.Task.sleep(for: .seconds(20))
            } catch {
                return
            }
        }
    }

    func refreshTraces() {
        AsyncTask<Void, Never> { [weak self] in
            guard let self else { return }
            await self.loadTraces()
        }
    }

    func loadTraces() async {
        tracesGeneration += 1
        let generation = tracesGeneration
        let client = self.client
        tracesLoading = true
        defer {
            if generation == tracesGeneration { tracesLoading = false }
        }

        do {
            let response = try await client.traces(limit: 100)
            guard generation == tracesGeneration,
                  !_Concurrency.Task.isCancelled,
                  self.client.baseURL == client.baseURL else { return }
            traces = response.traces
            tracesError = nil
            tracesUnavailable = false
            tracesFetchedAt = Date()
            isUnauthorized = false
            authorizationMessage = nil
        } catch {
            guard generation == tracesGeneration, !_Concurrency.Task.isCancelled else { return }
            if Self.isUnavailableEndpointError(error) {
                traces = []
                tracesUnavailable = true
                tracesError = nil
            } else {
                tracesUnavailable = false
                tracesError = recordError(error)
            }
        }
    }

    /// Loads one trace's detail. Stale responses are discarded by generation.
    func loadTraceDetail(id: String) async {
        traceDetailGeneration += 1
        let generation = traceDetailGeneration
        let client = self.client
        traceDetailLoading = true
        defer {
            if generation == traceDetailGeneration { traceDetailLoading = false }
        }

        do {
            let detail = try await client.traceDetail(id: id)
            guard generation == traceDetailGeneration,
                  !_Concurrency.Task.isCancelled,
                  self.client.baseURL == client.baseURL,
                  selectedTraceID == id else { return }
            traceDetail = detail
            traceDetailError = nil
            traceDetailUnavailable = false
        } catch {
            guard generation == traceDetailGeneration,
                  !_Concurrency.Task.isCancelled,
                  selectedTraceID == id else { return }
            if Self.isUnavailableEndpointError(error) {
                traceDetail = nil
                traceDetailUnavailable = true
                traceDetailError = nil
            } else {
                traceDetailUnavailable = false
                traceDetailError = recordError(error)
            }
        }
    }

    func selectTrace(_ trace: TraceSummary) {
        selectedTraceID = trace.id
        traceDetail = nil
        traceDetailError = nil
        traceDetailUnavailable = false
        AsyncTask<Void, Never> { [weak self] in
            guard let self else { return }
            await self.loadTraceDetail(id: trace.id)
        }
    }

    func clearTraceSelection() {
        selectedTraceID = nil
        traceDetail = nil
        traceDetailError = nil
        traceDetailUnavailable = false
        traceDetailGeneration += 1
    }

    // MARK: - Audit / observed AIBOM (REST, only while visible)

    func runAuditRefreshLoop() async {
        guard showsAudit else { return }
        while !_Concurrency.Task.isCancelled {
            await loadAibom()
            if _Concurrency.Task.isCancelled { return }
            do {
                try await _Concurrency.Task.sleep(for: .seconds(30))
            } catch {
                return
            }
        }
    }

    func refreshAudit() {
        AsyncTask<Void, Never> { [weak self] in
            guard let self else { return }
            await self.loadAibom()
        }
    }

    func loadAibom() async {
        aibomGeneration += 1
        let generation = aibomGeneration
        let client = self.client
        aibomLoading = true
        defer {
            if generation == aibomGeneration { aibomLoading = false }
        }

        do {
            let report = try await client.aibom()
            guard generation == aibomGeneration,
                  !_Concurrency.Task.isCancelled,
                  self.client.baseURL == client.baseURL else { return }
            aibom = report
            aibomError = nil
            aibomUnavailable = false
            aibomFetchedAt = Date()
        } catch {
            guard generation == aibomGeneration, !_Concurrency.Task.isCancelled else { return }
            if Self.isUnavailableEndpointError(error) {
                aibom = nil
                aibomUnavailable = true
                aibomError = nil
            } else {
                aibomUnavailable = false
                aibomError = recordError(error)
            }
        }
    }

    // MARK: - Lifecycle

    /// Idempotent: safe to call from `.task` every time the window appears.
    func start() {
        guard streamTask == nil else { return }
        connect(resetBackoff: true)
        loadActivityInBackground()
    }

    /// User-initiated reconnect: starts a fresh stream immediately.
    func reconnect() {
        connect(resetBackoff: true)
        loadMetadata()
    }

    /// Toolbar Refresh: drop the current stream so the server sends a fresh
    /// authoritative snapshot, and refresh health / task types over REST.
    func refresh() {
        connect(resetBackoff: true)
        loadMetadata()
    }

    func stop() {
        streamGeneration += 1
        streamTask?.cancel()
        streamTask = nil
        connection = .idle
    }

    // MARK: - Server URL

    @discardableResult
    func applyServerURL(_ raw: String) -> Bool {
        guard let normalized = Self.normalizeServerURL(raw),
              let url = URL(string: normalized) else {
            return false
        }

        let changed = normalized != serverURLString
        serverURLString = normalized
        defaults.set(normalized, forKey: Self.serverURLDefaultsKey)
        client = APIClient(baseURL: url, token: token)

        if changed {
            resetSnapshot()
        }
        connect(resetBackoff: true)
        loadMetadata()
        return true
    }

    static func normalizeServerURL(_ raw: String) -> String? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains("://") {
            trimmed = "http://" + trimmed
        }
        guard var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            return nil
        }
        if components.path.hasSuffix("/") {
            components.path = String(components.path.dropLast())
        }
        return components.url?.absoluteString
    }

    // MARK: - Reads

    func loadHealth() async {
        let client = self.client
        do {
            let fetched = try await client.health()
            guard self.client.baseURL == client.baseURL else { return }
            health = fetched
            if !fetched.version.isEmpty {
                serverVersion = fetched.version
            }
            isUnauthorized = false
            authorizationMessage = nil
            if connection == .connected {
                lastError = nil
            }
        } catch {
            guard self.client.baseURL == client.baseURL else { return }
            if tasks.isEmpty {
                lastError = recordError(error)
            }
        }
    }

    func loadTaskTypesIfNeeded() async {
        guard taskTypes.isEmpty else { return }
        await loadTaskTypes()
    }

    func loadTaskTypes(force: Bool = false) async {
        guard force || taskTypes.isEmpty else { return }
        let client = self.client
        do {
            let fetched = try await client.taskTypes()
            guard self.client.baseURL == client.baseURL else { return }
            taskTypes = fetched
            taskTypesError = nil
        } catch {
            guard self.client.baseURL == client.baseURL else { return }
            taskTypesError = recordError(error)
        }
    }

    /// Loads the recent event spine, newest first. Deliberately silent on
    /// failure: the endpoint is optional (§11 ships separately from the task
    /// board), so a 404 or a transient error just marks the feed unavailable
    /// (or leaves stale events in place) and never touches `lastError`.
    func loadActivity(limit: Int = 200) async {
        let client = self.client
        do {
            let response = try await client.activity(limit: limit)
            guard self.client.baseURL == client.baseURL else { return }
            // Contract: oldest first; the feed renders newest first.
            activityEvents = Array(response.events.reversed().prefix(Self.activityLimit))
            activityUnavailable = false
            if !activityEvents.isEmpty {
                activityPulse += 1
            }
        } catch {
            guard self.client.baseURL == client.baseURL else { return }
            // Keep whatever we already have: a short outage should not blank
            // the feed. When nothing was ever loaded the pane shows a quiet
            // "not available" state instead of an error banner.
            activityUnavailable = activityEvents.isEmpty
        }
    }

    private func loadActivityInBackground() {
        guard !activityLoadInFlight else { return }
        activityLoadInFlight = true
        AsyncTask<Void, Never> { [weak self] in
            guard let self else { return }
            await self.loadActivity()
            self.activityLoadInFlight = false
        }
    }

    /// Records *that* feedback was sent (category, destination, message length)
    /// in the local activity spine. The message itself never leaves the app
    /// except through the email/GitHub action the user chose. Best-effort.
    func recordFeedbackSent(category: String, destination: String, messageLength: Int) async {
        let event = EventIngest(
            kind: "feedback.submitted",
            actor: NSUserName(),
            actorKind: "human",
            harness: "sugardash",
            sessionId: nil,
            taskId: nil,
            project: nil,
            payload: [
                "category": .string(category),
                "destination": .string(destination),
                "message_length": .number(Double(messageLength)),
            ]
        )
        try? await client.ingestEvent(event)
    }

    // MARK: - Writes

    func createTask(from draft: TaskDraft) async throws {
        let payload = TaskCreate(
            title: draft.trimmedTitle,
            type: draft.type.isEmpty ? nil : draft.type,
            description: draft.description,
            priority: draft.priority,
            status: nil,
            assignedAgent: draft.trimmedAssignedAgent.isEmpty ? nil : draft.trimmedAssignedAgent
        )
        let created = try await client.createTask(payload)
        upsertLocal(created)
        selection = created.id
    }

    func updateTask(_ task: Task, from draft: TaskDraft) async throws {
        var patch = TaskPatch()
        patch.title = draft.trimmedTitle
        patch.description = draft.description
        patch.type = draft.type
        patch.priority = draft.priority
        patch.assignedAgent = draft.trimmedAssignedAgent
        if let status = draft.status, status != task.status {
            patch.status = status
        }
        let updated = try await client.updateTask(id: task.id, patch: patch)
        upsertLocal(updated)
        selection = updated.id
    }

    func hold(_ task: Task) async throws {
        let updated = try await client.holdTask(
            id: task.id,
            reason: "Held from the SugarDash app"
        )
        upsertLocal(updated)
    }

    func release(_ task: Task) async throws {
        let updated = try await client.releaseTask(id: task.id)
        upsertLocal(updated)
    }

    func delete(_ task: Task) async throws {
        try await client.deleteTask(id: task.id)
        removeLocal(id: task.id)
    }




    // MARK: - Event stream

    private func connect(resetBackoff: Bool) {
        streamTask?.cancel()
        streamTask = nil
        streamGeneration += 1
        let generation = streamGeneration
        if resetBackoff {
            backoff = 1
        }
        connection = tasks.isEmpty ? .connecting : .reconnecting

        streamTask = AsyncTask<Void, Never> { [weak self] in
            guard let self else { return }
            await self.runEventStream(generation: generation)
        }
    }

    /// Keeps one SSE connection alive; reconnects with 1 s → 10 s backoff.
    private func runEventStream(generation: Int) async {
        defer {
            if generation == streamGeneration {
                streamTask = nil
            }
        }

        var delay: Double = max(backoff, 1)

        while !_Concurrency.Task.isCancelled, generation == streamGeneration {
            var connectedThisAttempt = false

            do {
                try await streamOnce(generation: generation) {
                    connectedThisAttempt = true
                    delay = 1
                    self.backoff = 1
                }
            } catch is CancellationError {
                return
            } catch {
                if _Concurrency.Task.isCancelled || generation != streamGeneration {
                    return
                }
                lastError = recordError(error)
                connection = hasEverConnected ? .reconnecting : .offline
            }

            if _Concurrency.Task.isCancelled || generation != streamGeneration {
                return
            }

            if connectedThisAttempt {
                lastError = lastError ?? "The live connection dropped; reconnecting…"
                connection = .reconnecting
            }

            do {
                try await _Concurrency.Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            delay = min(delay * 2, 10)
        }
    }

    /// Consumes one `/api/events` response. Returns when the stream ends.
    private func streamOnce(
        generation: Int,
        onFirstEvent: @escaping @MainActor () -> Void
    ) async throws {
        var sawFirstEvent = false
        for try await event in client.eventStream() {
            if _Concurrency.Task.isCancelled || generation != streamGeneration {
                return
            }
            if !sawFirstEvent {
                sawFirstEvent = true
                hasEverConnected = true
                connection = .connected
                lastError = nil
                isUnauthorized = false
                authorizationMessage = nil
                onFirstEvent()
                loadMetadata()
            }
            handle(event)
        }
    }

    private func loadMetadata() {
        AsyncTask<Void, Never> { [weak self] in
            guard let self else { return }
            await self.loadHealth()
            await self.loadTaskTypes()
        }
        loadActivityInBackground()
    }

    /// Applies one SSE event. Internal (not private) so the offline tests can
    /// feed fixtures through the same code path as the live stream.
    func handle(_ event: SSEEvent) {
        let decoder = SugarJSON.makeDecoder()

        switch event.event {
        case "hello":
            if let payload = try? decoder.decode(HelloPayload.self, from: event.data) {
                serverVersion = payload.version
            }
        case "snapshot":
            guard let payload = try? decoder.decode(SnapshotPayload.self, from: event.data) else {
                return
            }
            tasks = payload.tasks
            stats = payload.stats
            reconcileSelection()
        case "upsert":
            guard let payload = try? decoder.decode(UpsertPayload.self, from: event.data) else {
                return
            }
            upsertLocal(payload.task)
        case "delete":
            guard let payload = try? decoder.decode(DeletePayload.self, from: event.data) else {
                return
            }
            removeLocal(id: payload.id)
        case "stats":
            guard let payload = try? decoder.decode(Stats.self, from: event.data) else {
                return
            }
            stats = payload
        case "presence":
            // Ephemeral live floor (§presence): the newest snapshot wins as-is.
            // Not persisted, not merged; staleness falls back to task leases.
            guard let payload = try? decoder.decode(PresenceSnapshot.self, from: event.data) else {
                return
            }
            presence = payload
        case "activity":
            // §11.3: `data: <Event>` — one append-only spine event. The feed is
            // best-effort; a malformed event is dropped, never surfaced.
            guard let activity = try? decoder.decode(ActivityEvent.self, from: event.data) else {
                return
            }
            prependActivity(activity)
        default:
            break
        }
    }

    // MARK: - Activity helpers

    private func prependActivity(_ event: ActivityEvent) {
        // Reconnect races can replay an event we already loaded over REST.
        activityEvents.removeAll { $0.id == event.id }
        activityEvents.insert(event, at: 0)
        if activityEvents.count > Self.activityLimit {
            activityEvents.removeLast(activityEvents.count - Self.activityLimit)
        }
        activityUnavailable = false
        activityPulse += 1
    }

    /// Activity/Live row → task list: select the referenced task and leave the
    /// feed. Only resets the status filter / search when the task would
    /// otherwise be hidden, so the user's filters survive normal jumps.
    func focusTask(id: String) {
        showsLive = false
        showsActivity = false
        showsTrends = false
        showsCoverage = false
        showsEvidence = false
        selection = id
        if !filteredTasks.contains(where: { $0.id == id }) {
            statusFilter = .all
            searchText = ""
        }
    }

    // MARK: - Local state helpers

    private func upsertLocal(_ task: Task) {
        if let index = tasks.firstIndex(where: { $0.id == task.id }) {
            tasks[index] = task
        } else {
            tasks.append(task)
        }
        recomputeStatsLocally()
    }

    private func removeLocal(id: String) {
        tasks.removeAll { $0.id == id }
        if selection == id {
            selection = nil
        }
        recomputeStatsLocally()
    }

    /// Keeps counters sane between the first upsert and the server's `stats`
    /// event (the contract says stats follows every batch).
    private func recomputeStatsLocally() {
        var byStatus: [String: Int] = [:]
        var byType: [String: Int] = [:]
        for task in tasks {
            byStatus[task.status, default: 0] += 1
            byType[task.type, default: 0] += 1
        }
        stats = Stats(
            total: tasks.count,
            byStatus: byStatus,
            byType: byType,
            recent24h: stats?.recent24h ?? 0
        )
    }

    private func reconcileSelection() {
        guard let selection else { return }
        if !tasks.contains(where: { $0.id == selection }) {
            self.selection = nil
        }
    }

    private func resetSnapshot() {
        tasks = []
        stats = nil
        health = nil
        taskTypes = []
        taskTypesError = nil
        activityEvents = []
        activityUnavailable = false
        activityPulse = 0
        presence = nil
        trends = nil
        trendsLoading = false
        trendsError = nil
        trendsUnavailable = false
        trendsGeneration += 1
        coverage = nil
        coverageLoading = false
        coverageError = nil
        coverageUnavailable = false
        coverageFetchedAt = nil
        coverageGeneration += 1
        evidence = nil
        evidenceLoading = false
        evidenceError = nil
        evidenceUnavailable = false
        evidenceFetchedAt = nil
        evidenceGeneration += 1
        traces = []
        tracesLoading = false
        tracesError = nil
        tracesUnavailable = false
        tracesFetchedAt = nil
        tracesGeneration += 1
        selectedTraceID = nil
        traceDetail = nil
        traceDetailLoading = false
        traceDetailError = nil
        traceDetailUnavailable = false
        traceDetailGeneration += 1
        aibom = nil
        aibomLoading = false
        aibomError = nil
        aibomUnavailable = false
        aibomFetchedAt = nil
        aibomGeneration += 1
        isUnauthorized = false
        authorizationMessage = nil
        selection = nil
        hasEverConnected = false
        serverVersion = nil
        lastError = nil
        connection = .idle
    }

    private func friendlyMessage(_ error: Error) -> String {
        if let apiError = error as? APIClient.APIError {
            return apiError.errorDescription ?? "The dashboard request failed."
        }
        if let urlError = error as? URLError {
            return "Cannot reach \(serverURLString): \(urlError.localizedDescription)"
        }
        return error.localizedDescription
    }
}

private extension Character {
    var isControlCharacter: Bool {
        guard let scalar = unicodeScalars.first else { return false }
        return scalar.value < 0x20 || scalar.value == 0x7F
    }
}
