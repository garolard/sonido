import Testing

@testable import SonidoKit

@Test func versionIsSet() {
    #expect(!SonidoKit.version.isEmpty)
}
