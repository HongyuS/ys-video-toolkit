import AppKit
import SwiftUI

public struct SettingsView: View {
    @State private var cacheSize: String = "计算中…"
    @State private var cacheItemCount: String = "计算中…"
    @State private var cacheDirectoryPath: String = AppPaths.cacheDirectory.path
    @State private var isClearing = false

    public init() {}

    public var body: some View {
        Form {
            Section("缓存管理") {
                LabeledContent("封面图片缓存大小", value: cacheSize)
                LabeledContent("缓存图片数量", value: cacheItemCount)
                VStack(alignment: .leading, spacing: 6) {
                    Text("缓存目录")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(cacheDirectoryPath)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                }

                Button {
                    NSWorkspace.shared.open(AppPaths.cacheDirectory)
                } label: {
                    Label("在访达中打开缓存目录", systemImage: "folder")
                }

                Text("缓存目录内会生成可读文件名的封面图和 `manifest.json`，方便手动筛选与导出。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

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
        .frame(width: 520, height: 320)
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
        let summary = (try? await ImageCacheService.shared.cacheSummary())
        let bytes = summary?.totalBytes ?? 0
        cacheSize = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        cacheItemCount = "\(summary?.itemCount ?? 0)"
        cacheDirectoryPath = summary?.directoryURL.path ?? AppPaths.cacheDirectory.path
    }
}
