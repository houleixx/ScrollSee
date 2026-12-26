import Foundation
import Testing

@Test func broadcastUploadDeclaration() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf: root.appendingPathComponent("Config/Broadcast-Info.plist"))
    let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
    let info = try #require(plist as? [String: Any])
    let spec = try #require(info["NSExtension"] as? [String: Any])
    #expect(spec["NSExtensionPointIdentifier"] as? String == "com.apple.broadcast-services-upload")
    // ReplayKit reads the processing mode directly from NSExtension.
    #expect(spec["RPBroadcastProcessMode"] as? String == "RPBroadcastProcessModeSampleBuffer")
    #expect(spec["NSExtensionPrincipalClass"] as? String == "$(PRODUCT_MODULE_NAME).SampleHandler")
}
