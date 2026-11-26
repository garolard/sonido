import Foundation

/// What Sonido remembers between launches: the install's client id, the plex.tv account token
/// and the chosen server connection.
public struct AccountStore: Sendable {
    private let store: any SecureStore

    private enum Key {
        static let clientIdentifier = "clientIdentifier"
        static let accountToken = "accountToken"
        static let server = "server"
    }

    public init(store: any SecureStore = KeychainStore()) {
        self.store = store
    }

    /// Created on first access and kept forever (survives sign-out), so Plex sees one device.
    public var clientIdentifier: String {
        if let data = store.data(for: Key.clientIdentifier), let id = String(data: data, encoding: .utf8) {
            return id
        }
        let id = UUID().uuidString
        store.set(Data(id.utf8), for: Key.clientIdentifier)
        return id
    }

    public var accountToken: String? {
        get { store.data(for: Key.accountToken).flatMap { String(data: $0, encoding: .utf8) } }
        nonmutating set { store.set(newValue.map { Data($0.utf8) }, for: Key.accountToken) }
    }

    public var server: ServerConnection? {
        get { store.data(for: Key.server).flatMap { try? JSONDecoder().decode(ServerConnection.self, from: $0) } }
        nonmutating set { store.set(newValue.flatMap { try? JSONEncoder().encode($0) }, for: Key.server) }
    }

    public var isSignedIn: Bool { accountToken != nil && server != nil }

    public func signOut() {
        accountToken = nil
        server = nil
    }
}
