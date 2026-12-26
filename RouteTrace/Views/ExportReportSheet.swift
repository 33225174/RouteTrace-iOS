import SwiftUI
import UIKit

struct ExportReportSheet: View {
    let record: TraceRecord
    @Environment(\.dismiss) private var dismiss

    @State private var selectedFormat: ReportExportFormat = .plainText
    @State private var copiedToast = false
    @State private var renderedImage: UIImage?
    @State private var exportedImageURL: URL?

    private var textPayload: String {
        switch selectedFormat {
        case .plainText:
            return ReportExporter.formatPlainText(record)
        case .markdown:
            return ReportExporter.formatMarkdown(record)
        case .json:
            return ReportExporter.formatJSON(record)
        case .image:
            return ReportExporter.formatPlainText(record)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("导出格式", selection: $selectedFormat) {
                    ForEach(ReportExportFormat.allCases) { format in
                        Text(format.rawValue).tag(format)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if selectedFormat == .image {
                    ScrollView {
                        if let renderedImage {
                            Image(uiImage: renderedImage)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                .shadow(color: .black.opacity(0.08), radius: 8, y: 4)
                                .padding()
                        } else {
                            ProgressView("正在生成路由长图…")
                                .padding(40)
                        }
                    }
                } else {
                    ScrollView {
                        Text(textPayload)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                    }
                    .background(Color(uiColor: .secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)
                }

                // Action buttons
                HStack(spacing: 12) {
                    if selectedFormat == .image {
                        if let exportedImageURL {
                            ShareLink(item: exportedImageURL) {
                                Label("分享 / 保存长图", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    } else {
                        Button {
                            UIPasteboard.general.string = textPayload
                            withAnimation { copiedToast = true }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                                withAnimation { copiedToast = false }
                            }
                        } label: {
                            Label(copiedToast ? "已复制" : "复制内容", systemImage: copiedToast ? "checkmark" : "doc.on.doc")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        ShareLink(item: textPayload) {
                            Label("系统分享", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 12)
            }
            .padding(.top, 8)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("导出路由报告")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onChange(of: selectedFormat) { newFormat in
                if newFormat == .image && renderedImage == nil {
                    generateCardImage()
                }
            }
        }
    }

    private func generateCardImage() {
        renderedImage = ReportExporter.renderCardImage(for: record)
        exportedImageURL = ReportExporter.exportImageFileURL(for: record)
    }
}
