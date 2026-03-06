import SwiftUI

public struct SettingsView: View {
    @State private var cacheSize: String = "计算中…"
    @State private var isClearing = false

    public init() {}

    public var body: some View {
        Form {
            Section("缓存管理") {
                LabeledContent("封面图片缓存大小", value: cacheSize)

                Button(role: .destructive) {
                    Task { await clearCache() }
                } label: {
                    if isClearing {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("清空缓存")
                    }
                }
                .disabled(isClearing)
            }

            Section("关于") {
                LabeledContent("应用名称", value: "天空岛档案")
                LabeledContent("数据来源", value: "ys.mihoyo.com")
            }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 220)
        .task {
            await updateCacheSize()
        }
    }

    private func clearCache() async {
        isClearing = true
        defer { isClearing = false }
        try? await ImageCacheService.shared.clearCache()
        await updateCacheSize()
    }

    private func updateCacheSize() async {
        let bytes = (try? await ImageCacheService.shared.cacheSize()) ?? 0
        cacheSize = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
