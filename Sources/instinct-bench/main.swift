import Foundation
import InstinctCore

setvbuf(stdout, nil, _IOLBF, 0)
let arguments = Array(CommandLine.arguments.dropFirst())
let suites: [String: () throws -> [String: Any]] = ["learn": Suites.learn, "prior": Suites.prior, "router": Suites.router, "memory": Suites.memory,
                                                    "drift": Suites.drift, "gate": Suites.gate, "speed": Suites.speed, "llm": Suites.llm, "parity": Suites.parity]
guard let pick = arguments.first, let suite = suites[pick] else { print("usage: instinct-bench <\(suites.keys.sorted().joined(separator: "|"))> [output.json]"); exit(2) }
let t0 = Date(); var result = try suite(); result["seconds"] = (Date().timeIntervalSince(t0) * 10).rounded() / 10
if arguments.count > 1 { try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: arguments[1])) }
