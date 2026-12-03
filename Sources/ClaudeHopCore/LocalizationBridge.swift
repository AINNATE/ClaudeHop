import Foundation

// L() trong Localization.swift là internal của ClaudeHopCore; app và CLI gọi chuỗi dịch qua đây.
public func localizedString(_ key: String) -> String {
    L(key)
}
