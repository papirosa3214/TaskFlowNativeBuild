import SwiftUI

/// Файлы проекта — только просмотр (20.11.2026). Корень — папка проекта на его машине;
/// сервер отдаёт готовый список и текст, телефон ничего не разбирает.
struct ProjectFilesScreen: View {
    let projectID: String
    let path: String
    let title: String

    @State private var listing: ProjectFilesListing?
    @State private var errorMessage: String?
    @State private var isLoading = true
    private let apiClient = APIClient()

    var body: some View {
        List {
            if let listing {
                ForEach(listing.entries) { entry in
                    if entry.isDirectory {
                        NavigationLink {
                            ProjectFilesScreen(projectID: projectID, path: entry.path, title: entry.name)
                        } label: {
                            Label(entry.name, systemImage: "folder")
                                .foregroundStyle(Color.tfText)
                        }
                    } else if entry.type == "file" {
                        NavigationLink {
                            ProjectFileTextScreen(projectID: projectID, path: entry.path, title: entry.name)
                        } label: {
                            HStack {
                                Label(entry.name, systemImage: "doc.text")
                                    .foregroundStyle(Color.tfText)
                                Spacer()
                                Text(ByteCountFormatter.string(fromByteCount: Int64(entry.size), countStyle: .file))
                                    .tfText(.meta)
                                    .foregroundStyle(Color.tfDim)
                            }
                        }
                    } else {
                        Label(entry.name, systemImage: "questionmark.square")
                            .foregroundStyle(Color.tfDim)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(Color.tfStroke)
            }
        }
        .listStyle(.plain)
        .tfScreenBackground()
        .tint(Color.tfText)
        .overlay {
            if isLoading && listing == nil {
                TFLoading(.block)
            } else if let errorMessage {
                TFEmptyState(icon: "externaldrive.badge.exclamationmark", text: "Файлы недоступны", description: errorMessage)
            } else if let listing, listing.entries.isEmpty {
                TFEmptyState(icon: "folder", text: "Папка пуста")
            }
        }
        .tfNativeHeader(title, displayMode: .inline)
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        do {
            listing = try await apiClient.projectFiles(projectID: projectID, path: path)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

struct ProjectFileTextScreen: View {
    let projectID: String
    let path: String
    let title: String

    @State private var content: ProjectFileContent?
    @State private var errorMessage: String?
    private let apiClient = APIClient()

    private var isMarkdown: Bool {
        let lower = path.lowercased()
        return lower.hasSuffix(".md") || lower.hasSuffix(".markdown")
    }

    var body: some View {
        ScrollView {
            if let text = content?.text, isMarkdown {
                // Markdown-файл рисуется тем же рендером документов, что читалка базы знаний.
                MarkdownDocumentRenderer(markdown: text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            } else if let text = content?.text {
                Text(text)
                    .tfText(.caption)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
        }
        .tfScreenBackground()
        .overlay {
            if let errorMessage {
                TFEmptyState(icon: "doc.badge.ellipsis", text: "Файл недоступен", description: errorMessage)
            } else if let content, content.binary {
                TFEmptyState(icon: "doc", text: "Двоичный файл", description: "Просмотр доступен только для текста")
            } else if content == nil {
                TFLoading(.block)
            }
        }
        .tfNativeHeader(title, displayMode: .inline)
        .task {
            do { content = try await apiClient.projectFile(projectID: projectID, path: path) }
            catch { errorMessage = error.localizedDescription }
        }
    }
}
