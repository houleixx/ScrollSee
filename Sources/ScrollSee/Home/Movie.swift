import CoreTransferable
import Foundation
import UniformTypeIdentifiers

struct Movie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { file in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(file.file.pathExtension)
            try FileManager.default.copyItem(at: file.file, to: url)
            return Movie(url: url)
        }
    }
}
