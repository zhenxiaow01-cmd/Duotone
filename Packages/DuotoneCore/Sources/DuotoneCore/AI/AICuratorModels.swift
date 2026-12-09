import Foundation

/// Preconfigured OpenAI-compatible & Gemini AI provider presets.
public enum AIProviderPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case gemini = "Gemini"
    case deepseek = "DeepSeek"
    case openai = "OpenAI"
    case openrouter = "OpenRouter"
    case custom = "自定义兼容接口"

    public var id: String { rawValue }

    public var defaultBaseURL: String {
        switch self {
        case .gemini:
            return "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"
        case .deepseek:
            return "https://api.deepseek.com/v1/chat/completions"
        case .openai:
            return "https://api.openai.com/v1/chat/completions"
        case .openrouter:
            return "https://openrouter.ai/api/v1/chat/completions"
        case .custom:
            return "https://api.openai.com/v1/chat/completions"
        }
    }

    public var defaultModel: String {
        switch self {
        case .gemini: return "gemini-2.5-flash"
        case .deepseek: return "deepseek-chat"
        case .openai: return "gpt-4.1-mini"
        case .openrouter: return "google/gemini-2.5-flash"
        case .custom: return "gpt-4o-mini"
        }
    }

    public var hintText: String {
        switch self {
        case .gemini: return "Google AI Studio Key（推荐，速度快且懂华语/欧美乐库）"
        case .deepseek: return "DeepSeek API Key（中文乐评与情绪把控细腻）"
        case .openai: return "OpenAI API Key（稳定结构化输出）"
        case .openrouter: return "OpenRouter 聚合 Key（可任选 Claude / Gemini / GPT）"
        case .custom: return "任何支持 /v1/chat/completions 格式的服务"
        }
    }
}

/// Persisted AI configuration (API key itself lives in KeychainStore).
public struct AIConfiguration: Codable, Equatable, Sendable {
    public var preset: AIProviderPreset
    public var baseURL: String
    public var model: String
    public var temperature: Double

    public static let `default` = AIConfiguration(
        preset: .gemini,
        baseURL: AIProviderPreset.gemini.defaultBaseURL,
        model: AIProviderPreset.gemini.defaultModel,
        temperature: 0.4
    )

    public init(preset: AIProviderPreset, baseURL: String, model: String, temperature: Double = 0.4) {
        self.preset = preset
        self.baseURL = baseURL
        self.model = model
        self.temperature = temperature
    }
}

/// Curated musical sequencing styles for AI playlist arrangement.
public enum CurationStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case goldenArc = "黄金情绪弧线"
    case lateNight = "深夜微醺氛围"
    case energyRamp = "运动阶梯燃脂"
    case seamlessFlow = "丝滑无违和流"
    case morningDrive = "通勤渐醒漫游"
    case custom = "自定义导演指令"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .goldenArc: return "温暖开场 → 情绪升温 → 高潮峰值 → 温柔余韵"
        case .lateNight: return "低能量沉浸、柔和过渡，适合独处与深夜耳机"
        case .energyRamp: return "节拍由稳渐强，推进至高能峰值后舒缓收尾"
        case .seamlessFlow: return "严控相邻流派/语种/节奏跳变，打散同歌手连播"
        case .morningDrive: return "明快开篇、律动连贯，唤醒好心情"
        case .custom: return "用自然语言描述你想要的起承转合与氛围"
        }
    }

    public var iconName: String {
        switch self {
        case .goldenArc: return "waveform.path.ecg"
        case .lateNight: return "moon.stars.fill"
        case .energyRamp: return "flame.fill"
        case .seamlessFlow: return "infinity"
        case .morningDrive: return "sun.horizon.fill"
        case .custom: return "sparkles"
        }
    }

    public var promptGuideline: String {
        switch self {
        case .goldenArc:
            return "Build a classic editorial album arc: start with an inviting mid-low energy opener (35-50), climb smoothly to an emotional/rhythmic peak around 65%-75% of the playlist (80-95), then glide down into a warm, memorable closer (25-45)."
        case .lateNight:
            return "Create an intimate late-night listening session: prioritize mellow, atmospheric, nocturnal tracks, keeping transitions silky with minimal sudden spikes in tempo or brightness. Place the softest acoustic/ambient pieces near the end."
        case .energyRamp:
            return "Sequence for momentum and workout flow: warm-up tracks (45-60) -> progressive tempo build -> sustained high-energy peak block (80-98) -> brief cool-down ending (40-55)."
        case .seamlessFlow:
            return "Maximize sonic continuity between every consecutive pair of songs (matching mood, era, genre, and language bridges smoothly) while avoiding placing the same artist back-to-back whenever possible."
        case .morningDrive:
            return "Sequence an uplifting commute & road-trip flow: crisp, breezy openers that gently elevate energy into feel-good grooves without harsh heaviness."
        case .custom:
            return "Follow the user's custom creative direction faithfully while preserving smooth musical transitions and avoiding monotonous artist clustering."
        }
    }
}

/// Per-track sequencing metadata returned by the AI music director.
public struct CuratedTrackEntry: Codable, Equatable, Sendable {
    public let id: String
    public let energy: Int             // 0...100
    public let mood: String            // Short 2-4 char tag e.g. "微醺", "燃动"
    public let transitionNote: String  // Brief explanation of why it sits here

    public init(id: String, energy: Int, mood: String, transitionNote: String) {
        self.id = id
        self.energy = min(100, max(0, energy))
        self.mood = mood
        self.transitionNote = transitionNote
    }
}

/// Validated, guaranteed-complete AI playlist sequencing plan.
public struct CurationPlan: Equatable, Sendable {
    public let titleSuggestion: String
    public let editorialNote: String
    public let entries: [CuratedTrackEntry]
    public let orderedTracks: [UnifiedTrack]
    public let originalEnergyBaseline: [Int]

    public var curatedEnergyCurve: [Int] {
        entries.map(\.energy)
    }

    public init(
        titleSuggestion: String,
        editorialNote: String,
        entries: [CuratedTrackEntry],
        orderedTracks: [UnifiedTrack],
        originalEnergyBaseline: [Int]
    ) {
        self.titleSuggestion = titleSuggestion
        self.editorialNote = editorialNote
        self.entries = entries
        self.orderedTracks = orderedTracks
        self.originalEnergyBaseline = originalEnergyBaseline
    }
}

/// Companion track recommendation generated by AI to enrich an existing playlist.
public struct AICompanionRecommendation: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let artist: String
    public let mood: String
    public let reason: String

    public init(title: String, artist: String, mood: String, reason: String) {
        self.id = "\(title.lowercased())|\(artist.lowercased())"
        self.title = title
        self.artist = artist
        self.mood = mood
        self.reason = reason
    }
}
