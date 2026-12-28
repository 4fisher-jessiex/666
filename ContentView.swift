import SwiftUI
import UIKit

struct ContentView: View {
    @State private var selectedLink = ""
    @State private var showImporter = true

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("自动导入 Qobuz 链接")
                    .font(.title2.bold())

                Text("打开 App 时自动读取剪贴板，提取专辑、单曲、歌单链接并去重。点任意链接的“填入”，链接会复制到剪贴板。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if !selectedLink.isEmpty {
                    Text(selectedLink)
                        .font(.footnote)
                        .textSelection(.enabled)
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                }

                Button("打开自动导入") {
                    showImporter = true
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            .navigationTitle("链接导入")
            .sheet(isPresented: $showImporter) {
                QobuzLinkImporterView { url in
                    selectedLink = url.absoluteString
                    UIPasteboard.general.string = url.absoluteString
                    showImporter = false
                }
            }
        }
    }
}
