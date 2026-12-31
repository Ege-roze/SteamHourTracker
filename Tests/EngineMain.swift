import Foundation
@main struct EngineMain {
    static func main() async throws {
        let result = try await EngineChecks.run()
        print(result)
        if !result.hasPrefix("OK") { exit(1) }
    }
}
