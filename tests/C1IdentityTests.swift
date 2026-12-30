import Foundation

@main
enum C1IdentityTests {
    static func main() throws {
        let fs = FileManager.default
        let tmp = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fs.createDirectory(at: tmp, withIntermediateDirectories: false)
        defer { try? fs.removeItem(at: tmp) }
        let id = Identity(binary: "/Applications/ChatGPT.app/Contents/MacOS/ChatGPT",
                          data: tmp.path + "/Application Support/Codex-C1-Business")
        try fs.createDirectory(atPath: id.data, withIntermediateDirectories: true)
        let exact = id.binary + " --user-data-dir=" + id.data
        precondition(id.matches(exact))
        precondition(id.matches(exact + " --flag"))
        for wrong in [id.binary, exact + "-old", "other " + exact, id.binary + " --user-data-dir=/other"] {
            precondition(!id.matches(wrong))
        }
        precondition(id.pid() == nil)
        for bad in ["hostname-0", "hostname-1", "host-no-pid", "host-987654321012"] {
            try fs.createSymbolicLink(atPath: id.lock, withDestinationPath: bad)
            precondition(id.pid() == nil)
            try fs.removeItem(atPath: id.lock)
        }
        try fs.createSymbolicLink(atPath: id.lock, withDestinationPath: "a-host-\(getpid())")
        precondition(id.pid() == getpid())
        precondition(id.owner() == nil)
        print("C1 identity checks passed")
    }
}
