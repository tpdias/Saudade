import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// A song's own pictures: a sleeve picture (instead of the style's record art) and a cover photo
// behind the band. Chosen from the sleeve's menu (and the iPhone's More menu): from Photos on
// iPhone and iPad, from a file on the Mac. Not versioned, like the mix.

/// What the sleeve's menu asks for.
enum SongImageAction: Equatable {
    case choose(ProjectImageRole)
    case remove(ProjectImageRole)
}

/// The sleeve: the song's picture, or the style's record art.
struct SongSleeve: View {
    let style: SaudadeStyle
    var image: CGImage?

    var body: some View {
        if let image {
            Color.clear
                .overlay { Image(decorative: image, scale: 1).resizable().scaledToFill() }
                .clipped()
        } else {
            SleeveArt(style: style)
        }
    }
}

/// The cover photo behind a band, darkened toward the text so the title stays readable, running
/// up under the toolbar like the band's colour does. Draw the band's content in the dark
/// appearance on it (`songCoverAppearance`).
struct SongCover: View {
    let image: CGImage

    var body: some View {
        Color.clear
            .overlay { Image(decorative: image, scale: 1).resizable().scaledToFill() }
            .overlay {
                LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.62)], startPoint: .top, endPoint: .bottom)
            }
            .clipped()
            .ignoresSafeArea(edges: .top)
            .accessibilityHidden(true)
    }
}

extension View {
    /// On a cover photo the band's ink and buttons take their dark-appearance colours (light ink),
    /// which read on the darkened photo for either style.
    @ViewBuilder func songCoverAppearance(_ hasCover: Bool) -> some View {
        if hasCover { environment(\.colorScheme, .dark) } else { self }
    }
}

/// The items of the sleeve's menu: choose or remove the picture and the cover.
struct SongImageMenuItems: View {
    let hasSleeve: Bool
    let hasCover: Bool
    let perform: (SongImageAction) -> Void

    var body: some View {
        Button(hasSleeve ? "Change Song Picture…" : "Choose Song Picture…", systemImage: "photo") {
            perform(.choose(.sleeve))
        }
        Button(hasCover ? "Change Cover…" : "Choose Cover…", systemImage: "photo.artframe") {
            perform(.choose(.cover))
        }
        if hasSleeve || hasCover { Divider() }
        if hasSleeve {
            Button("Remove Song Picture", systemImage: "minus.circle") { perform(.remove(.sleeve)) }
        }
        if hasCover {
            Button("Remove Cover", systemImage: "minus.circle") { perform(.remove(.cover)) }
        }
    }
}

extension ProjectViewModel {
    var hasImage: (sleeve: Bool, cover: Bool) { (project.sleeveImage != nil, project.coverImage != nil) }
}

/// Presents the picker for `choosing` and saves what is picked into the song.
private struct SongImagePicker: ViewModifier {
    let model: ProjectViewModel
    @Binding var choosing: ProjectImageRole?
    @State private var item: PhotosPickerItem?
    @State private var error: String?

    func body(content: Content) -> some View {
        content
            #if os(macOS)
            .fileImporter(isPresented: isPresented, allowedContentTypes: [.image]) { result in
                guard let role = choosing else { return }
                choosing = nil
                do {
                    let url = try result.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    try model.setImage(try Data(contentsOf: url), for: role)
                } catch {
                    self.error = error.localizedDescription
                }
            }
            #else
            .photosPicker(isPresented: isPresented, selection: $item, matching: .images, preferredItemEncoding: .compatible)
            .onChange(of: item) { _, picked in
                guard let picked, let role = choosing else { return }
                item = nil
                choosing = nil
                Task {
                    do {
                        guard let data = try await picked.loadTransferable(type: Data.self) else { throw ProjectStore.ImageError() }
                        try model.setImage(data, for: role)
                    } catch {
                        self.error = error.localizedDescription
                    }
                }
            }
            #endif
            .alert("Couldn't use that picture", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
    }

    /// Open while a role is being chosen. On iOS the role stays set until the picked item
    /// arrives (dismissing without a pick clears it next time).
    private var isPresented: Binding<Bool> {
        Binding(get: { choosing != nil && item == nil },
                set: { shown in
                    #if os(macOS)
                    if !shown { choosing = nil }
                    #else
                    if !shown, item == nil {
                        // Cancelled, or a pick is on its way: let `onChange(of: item)` run first.
                        Task { @MainActor in if item == nil { choosing = nil } }
                    }
                    #endif
                })
    }
}

extension View {
    /// Shows the picture picker while `choosing` is set and saves the pick into `model`'s song.
    func songImagePicker(model: ProjectViewModel, choosing: Binding<ProjectImageRole?>) -> some View {
        modifier(SongImagePicker(model: model, choosing: choosing))
    }
}

extension ProjectViewModel {
    /// Runs a sleeve-menu action: removing at once, choosing through `choosing` (the picker).
    func perform(_ action: SongImageAction, choosing: Binding<ProjectImageRole?>) {
        switch action {
        case .choose(let role): choosing.wrappedValue = role
        case .remove(let role): removeImage(role)
        }
    }
}
