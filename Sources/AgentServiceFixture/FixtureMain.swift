import Darwin
import Foundation

@main enum AgentServiceFixture {
    static func main() async {
#if DEBUG
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            guard arguments == ["--test-control-fd", "3"] else { throw FixtureFailure.invalidArguments }
            let socket = try FixtureControlSocket(descriptor: 3)
            let session = try await FixtureProcessSession.make(socket: socket)
            try await session.run()
            return
        } catch {}
#endif
        // Release builds cannot assemble synthetic custody or a service through this development product.
        try? FileHandle.standardError.write(contentsOf: Data("Synthetic service fixture unavailable.\n".utf8))
        exit(69)
    }
}
