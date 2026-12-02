import XCTest
@testable import SugarDash

/// Remote bearer auth: request headers, Keychain-store injection/persistence,
/// reconnect/rebuild seams and unauthorized state mapping.
@MainActor
final class RemoteAuthTests: XCTestCase {

    func testAPIClientAddsBearerToRESTAndSSE() {
        let client = APIClient(baseURL: URL(string: "https://dash.example.test")!, token: "read-token")

        let rest = client.makeRequest(path: "api/traces", method: "GET")
        XCTAssertEqual(rest.value(forHTTPHeaderField: "Authorization"), "Bearer read-token")
        XCTAssertEqual(rest.value(forHTTPHeaderField: "Accept"), "application/json")

        let stream = client.makeStreamRequest()
        XCTAssertEqual(stream.value(forHTTPHeaderField: "Authorization"), "Bearer read-token")
        XCTAssertEqual(stream.value(forHTTPHeaderField: "Accept"), "text/event-stream")
    }

    func testAPIClientOmitsAuthHeaderWithoutToken() {
        let client = APIClient(baseURL: URL(string: "http://127.0.0.1:7331")!)

        XCTAssertNil(client.makeRequest(path: "api/health", method: "GET")
            .value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(client.makeStreamRequest().value(forHTTPHeaderField: "Authorization"))
    }

    func testAPIClientNormalizesEmptyTokenToNoHeader() {
        let client = APIClient(baseURL: URL(string: "http://127.0.0.1:7331")!, token: "   ")

        XCTAssertNil(client.makeRequest(path: "api/health", method: "GET")
            .value(forHTTPHeaderField: "Authorization"))
    }

    func testAuthErrorMapping() {
        XCTAssertTrue(AppModel.isAuthorizationError(
            APIClient.APIError.server(status: 401, code: "unauthorized", message: "no")
        ))
        XCTAssertTrue(AppModel.isAuthorizationError(
            APIClient.APIError.server(status: 403, code: "forbidden", message: "no")
        ))
        XCTAssertFalse(AppModel.isAuthorizationError(
            APIClient.APIError.server(status: 500, code: "internal", message: "no")
        ))
        XCTAssertFalse(AppModel.isAuthorizationError(APIClient.APIError.transport("offline")))
    }

    func test401And403MessagesAreActionable() {
        let unauthorized = APIClient.serverErrorForTesting(status: 401, data: Data())
        XCTAssertTrue(unauthorized.errorDescription?.contains("Authentication required") == true)
        let forbidden = APIClient.serverErrorForTesting(status: 403, data: Data())
        XCTAssertTrue(forbidden.errorDescription?.contains("read-only") == true)
    }

    func testAppModelPersistsTokenThroughInjectedStore() {
        let defaults = isolatedDefaults()
        let store = InMemoryTokenStore()
        let model = AppModel(defaults: defaults, tokenStore: store)

        XCTAssertFalse(model.hasRemoteToken)
        XCTAssertTrue(model.applyRemoteToken("  read-token  ", reconnect: false))
        XCTAssertTrue(model.hasRemoteToken)
        XCTAssertEqual(store.storedToken, "read-token")
        XCTAssertNil(model.tokenPersistenceWarning)

        // A fresh model loads the saved token (Keychain in the real app).
        let reloaded = AppModel(defaults: defaults, tokenStore: store)
        XCTAssertTrue(reloaded.hasRemoteToken)

        reloaded.clearRemoteToken(reconnect: false)
        XCTAssertFalse(reloaded.hasRemoteToken)
        XCTAssertNil(store.storedToken)
    }

    func testApplyTokenRejectsControlCharactersAndPlainEmptyClears() {
        let model = AppModel(defaults: isolatedDefaults(), tokenStore: InMemoryTokenStore())

        XCTAssertFalse(model.applyRemoteToken("bad\ntoken", reconnect: false))
        XCTAssertFalse(model.hasRemoteToken)

        XCTAssertTrue(model.applyRemoteToken("valid-token", reconnect: false))
        XCTAssertTrue(model.hasRemoteToken)
        XCTAssertTrue(model.applyRemoteToken("", reconnect: false))
        XCTAssertFalse(model.hasRemoteToken)
    }

    func testKeychainFailureKeepsSessionTokenAndWarns() {
        let store = InMemoryTokenStore()
        store.saveSucceeds = false
        let model = AppModel(defaults: isolatedDefaults(), tokenStore: store)

        XCTAssertTrue(model.applyRemoteToken("session-token", reconnect: false))
        XCTAssertTrue(model.hasRemoteToken)
        XCTAssertNotNil(model.tokenPersistenceWarning)
        XCTAssertFalse(model.tokenPersistenceWarning?.contains("session-token") ?? true)
    }

    func testKeychainStoreRoundTripWhenAvailable() throws {
        let service = "io.roboticforce.sugardash.tests.\(UUID().uuidString)"
        let store = KeychainTokenStore(service: service)
        defer { store.clearToken() }

        guard store.saveToken("round-trip-token") else {
            throw XCTSkip("Keychain unavailable in this test environment")
        }
        XCTAssertEqual(store.loadToken(), "round-trip-token")
        store.clearToken()
        XCTAssertNil(store.loadToken())
    }

    func testWebUIURLIncludesTokenOnlyWhenConfigured() {
        let model = AppModel(defaults: isolatedDefaults(), tokenStore: InMemoryTokenStore())
        model.applyServerURL("http://127.0.0.1:7331")
        XCTAssertEqual(model.webUIURL?.absoluteString, "http://127.0.0.1:7331")

        model.applyRemoteToken("read token", reconnect: false)
        XCTAssertEqual(model.webUIURL?.absoluteString, "http://127.0.0.1:7331?token=read%20token")
    }

    private func isolatedDefaults() -> UserDefaults {
        let name = "SugarDashTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}
