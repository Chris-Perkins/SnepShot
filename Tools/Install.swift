import Foundation

let source = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let destination = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let manager = FileManager.default
try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
let staging = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true)
defer { try? manager.removeItem(at: staging) }
let staged = staging.appendingPathComponent(destination.lastPathComponent, isDirectory: true)
try manager.copyItem(at: source, to: staged)
try manager.setAttributes([.modificationDate: Date()], ofItemAtPath: staged.path)
if manager.fileExists(atPath: destination.path) {
    _ = try manager.replaceItemAt(destination, withItemAt: staged, options: .usingNewMetadataOnly)
} else {
    try manager.moveItem(at: staged, to: destination)
}
