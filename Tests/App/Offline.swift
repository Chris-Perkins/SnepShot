import Darwin
import Foundation

func verifyBlock(_ type: Int32, _ operation: String, _ attempt: (Int32, UnsafePointer<sockaddr>, socklen_t) -> Int32) {
    let descriptor = socket(AF_INET, type, 0)
    guard descriptor >= 0 else {
        precondition(errno == EPERM || errno == EACCES)
        print("PASS \(operation) denied at socket creation")
        return
    }
    defer { close(descriptor) }
    var endpoint = sockaddr_in()
    endpoint.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    endpoint.sin_family = sa_family_t(AF_INET)
    endpoint.sin_port = UInt16(9).bigEndian
    endpoint.sin_addr.s_addr = inet_addr("127.0.0.1")
    withUnsafePointer(to: &endpoint) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
            let result = attempt(descriptor, address, socklen_t(MemoryLayout<sockaddr_in>.size))
            let code = errno
            precondition(result == -1 && (code == EPERM || code == EACCES), "\(operation) result \(result) errno \(code)")
            print("PASS \(operation) denied by sandbox")
        }
    }
}

func verifySandbox() {
    verifyBlock(SOCK_STREAM, "Outbound TCP") { connect($0, $1, $2) }
    verifyBlock(SOCK_DGRAM, "Outbound UDP") { connect($0, $1, $2) }
    verifyBlock(SOCK_STREAM, "TCP listener") { descriptor, _, _ in listen(descriptor, 1) }
}
