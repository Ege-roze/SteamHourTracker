import Foundation

let result = try Checks.run(store:Data(contentsOf:URL(fileURLWithPath:"Tests/Fixtures/store.json")),
                            directory:Data(contentsOf:URL(fileURLWithPath:"Tests/Fixtures/directory.json")))
print(result)
if !result.hasPrefix("OK") { exit(1) }
let wire = try WireChecks.run()
print(wire)
if !wire.hasPrefix("OK") { exit(1) }
