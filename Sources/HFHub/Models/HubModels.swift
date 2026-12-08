import Foundation

// MARK: - 通用 JSON 值(用于 jobs / repos list 等不做硬编码的结构)

enum JSONValue: Decodable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null; return }
        if let bool = try? container.decode(Bool.self) { self = .bool(bool); return }
        if let number = try? container.decode(Double.self) { self = .number(number); return }
        if let string = try? container.decode(String.self) { self = .string(string); return }
        if let array = try? container.decode([JSONValue].self) { self = .array(array); return }
        if let object = try? container.decode([String: JSONValue].self) { self = .object(object); return }
        self = .null
    }

    var displayText: String {
        switch self {
        case .string(let string): return string
        case .number(let number):
            if number == number.rounded() && Swift.abs(number) < 1e15 {
                return String(Int64(number))
            }
            return String(number)
        case .bool(let bool): return bool ? "true" : "false"
        case .null: return "—"
        case .array(let array): return array.map(\.displayText).joined(separator: ", ")
        case .object: return "{…}"
        }
    }

    var arrayValue: [JSONValue] {
        if case .array(let array) = self { return array }
        return []
    }

    var objectValue: [String: JSONValue] {
        if case .object(let object) = self { return object }
        return [:]
    }

    func value(atPath path: [String]) -> JSONValue? {
        var current = self
        for key in path {
            guard case .object(let object) = current, let next = object[key] else { return nil }
            current = next
        }
        return current
    }

    func toAny() -> Any {
        switch self {
        case .string(let string): return string
        case .number(let number): return number
        case .bool(let bool): return bool
        case .null: return NSNull()
        case .array(let array): return array.map { $0.toAny() }
        case .object(let object): return object.mapValues { $0.toAny() }
        }
    }

    var prettyJSON: String {
        let any = toAny()
        guard JSONSerialization.isValidJSONObject(any) else { return displayText }
        guard let data = try? JSONSerialization.data(
            withJSONObject: any,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        ) else { return displayText }
        return String(data: data, encoding: .utf8) ?? displayText
    }
}

// MARK: - 动态 CodingKey

struct AnyJSONKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }

    init(_ key: String) { self.stringValue = key }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

// MARK: - 仓库信息(模型 / 数据集 / 空间的列表与详情共用)

struct HubRepo: Identifiable, Decodable, Sendable {
    let id: String
    var author: String?
    var downloads: Int?
    var likes: Int?
    var createdAt: String?
    var lastModified: String?
    var pipelineTag: String?
    var libraryName: String?
    var isPrivate: Bool?
    var trendingScore: Int?
    var tags: [String]?
    var sdk: String?
    var sdkVersion: String?
    var description: String?
    var gatedText: String?
    var disabled: Bool?
    var sha: String?
    var host: String?
    var region: String?
    var siblings: [RepoFile]?
    var safetensorsTotal: Int64?
    var runtime: SpaceRuntime?
    var spaces: [String]?
    var models: [String]?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: AnyJSONKey.self)

        func string(_ key: String) throws -> String? {
            try container.decodeIfPresent(String.self, forKey: AnyJSONKey(key))
        }
        // HF 接口里 downloads/likes/trending_score 偶尔返回浮点(如 698.6),
        // 直接按 Int 解会抛错,这里容错降级。
        func integer(_ key: String) throws -> Int? {
            let k = AnyJSONKey(key)
            guard container.contains(k) else { return nil }
            if let i = try? container.decode(Int.self, forKey: k) { return i }
            if let d = try? container.decode(Double.self, forKey: k) { return Int(d) }
            if let str = try? container.decode(String.self, forKey: k) {
                return Int(str) ?? Int(Double(str) ?? 0)
            }
            return nil
        }
        func flag(_ key: String) throws -> Bool? {
            try container.decodeIfPresent(Bool.self, forKey: AnyJSONKey(key))
        }

        id = try string("id") ?? ""
        author = try string("author")
        downloads = try integer("downloads")
        likes = try integer("likes")
        createdAt = try string("created_at")
        lastModified = try string("last_modified")
        pipelineTag = try string("pipeline_tag")
        libraryName = try string("library_name")
        isPrivate = try flag("private")
        trendingScore = try integer("trending_score")
        tags = try container.decodeIfPresent([String].self, forKey: AnyJSONKey("tags"))
        sdk = try string("sdk")
        sdkVersion = try string("sdk_version")
        description = try string("description")
        // gated 可能是布尔,也可能是字符串("auto" / "manual")
        if container.contains(AnyJSONKey("gated")) {
            if let gatedBool = try? container.decodeIfPresent(Bool.self, forKey: AnyJSONKey("gated")) ?? nil {
                gatedText = gatedBool ? "true" : "false"
            } else {
                gatedText = try container.decodeIfPresent(String.self, forKey: AnyJSONKey("gated"))
            }
        }
        disabled = try flag("disabled")
        sha = try string("sha")
        host = try string("host")
        region = try string("region")
        siblings = try container.decodeIfPresent([RepoFile].self, forKey: AnyJSONKey("siblings"))
        if let safetensors = try container.decodeIfPresent(SafetensorsInfo.self, forKey: AnyJSONKey("safetensors")) {
            safetensorsTotal = safetensors.total
        }
        runtime = try container.decodeIfPresent(SpaceRuntime.self, forKey: AnyJSONKey("runtime"))
        spaces = try container.decodeIfPresent([String].self, forKey: AnyJSONKey("spaces"))
        models = try container.decodeIfPresent([String].self, forKey: AnyJSONKey("models"))
    }

    var isGated: Bool {
        guard let gatedText else { return false }
        return gatedText != "false"
    }
}

struct RepoFile: Decodable, Sendable, Identifiable, Hashable {
    let rfilename: String
    var size: Int64?
    var blobId: String?

    var id: String { rfilename }

    enum CodingKeys: String, CodingKey {
        case rfilename
        case size
        case blobId = "blob_id"
    }
}

struct SafetensorsInfo: Decodable, Sendable {
    var total: Int64?
    var parameters: [String: Int64]?
}

struct SpaceRuntime: Decodable, Sendable {
    var stage: String?
    var hardware: String?
    var requestedHardware: String?
    var sleepTime: Int?
    var devMode: Bool?

    enum CodingKeys: String, CodingKey {
        case stage
        case hardware
        case requestedHardware = "requested_hardware"
        case sleepTime = "sleep_time"
        case devMode = "dev_mode"
    }
}

// MARK: - 缓存条目

struct CacheEntry: Identifiable, Decodable, Sendable {
    let id: String
    var repoId: String?
    var repoType: String?
    var sizeText: String?
    var lastAccessed: String?
    var lastModified: String?
    var refs: [String]?

    enum CodingKeys: String, CodingKey {
        case id
        case repoId = "repo_id"
        case repoType = "repo_type"
        case sizeText = "size"
        case lastAccessed = "last_accessed"
        case lastModified = "last_modified"
        case refs
    }

    var sizeBytes: Int64? { Fmt.parseSize(sizeText) }
}

// MARK: - 账户信息

struct WhoAmI: Decodable, Sendable {
    var user: String?
    var email: String?
    var fullname: String?
    var name: String?
    var username: String?
    var plan: String?
    var orgs: [String]?

    var displayLine: String {
        if let user, !user.isEmpty { return user }
        if let fullname, !fullname.isEmpty { return fullname }
        if let name, !name.isEmpty { return name }
        if let username, !username.isEmpty { return username }
        if let email, !email.isEmpty { return email }
        return L("已登录")
    }
}
