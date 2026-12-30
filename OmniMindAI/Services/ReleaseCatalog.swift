import Foundation

/// Public, presentation-only metadata. It cannot grant capabilities, change billing,
/// replace API endpoints or activate disabled generation methods.
struct ReleaseCatalog: Codable, Equatable {
    let revision: Int
    let labels: [String:String]
    let priceNotes: [String:String]
    let showPriceNotes: Bool
    let galleryPreviewSize: Int
    static let builtIn = ReleaseCatalog(revision:0,labels:[:],priceNotes:[:],showPriceNotes:false,galleryPreviewSize:68)

    static func decode(_ data:Data) throws -> ReleaseCatalog {
        guard data.count <= 131072 else { throw CocoaError(.fileReadTooLarge) }
        let item = try JSONDecoder().decode(Self.self,from:data)
        guard item.revision > 0, (48...96).contains(item.galleryPreviewSize),
              item.labels.count + item.priceNotes.count <= 600 else { throw CocoaError(.fileReadCorruptFile) }
        for (key,value) in Array(item.labels) + Array(item.priceNotes) {
            guard !key.isEmpty, key.count <= 180, !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                  value.count <= 96, value.rangeOfCharacter(from:.controlCharacters) == nil else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        return item
    }
    static func fromServer(_ bytes:Data) throws -> Self {
        struct Row:Decodable { let configuration: ReleaseCatalog }
        guard bytes.count <= 131072,
              let row = try JSONDecoder().decode([Row].self,from:bytes).first else { throw CocoaError(.fileReadCorruptFile) }
        return try decode(JSONEncoder().encode(row.configuration))
    }
    static func load(_ key:String, defaults:UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey:key), let catalog = try? decode(data) else { return builtIn }
        return catalog
    }
    func save(_ key:String, defaults:UserDefaults = .standard) {
        if revision == 0 { defaults.removeObject(forKey:key) }
        else if let data = try? JSONEncoder().encode(self) { defaults.set(data,forKey:key) }
    }
}
