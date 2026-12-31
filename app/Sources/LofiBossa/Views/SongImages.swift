import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// A song's own picture, on its sleeve instead of the style's record art. Chosen by tapping the
// sleeve (a pencil in its corner says it can be changed) or from the iPhone's More menu: from
// Photos on iPhone and iPad, from a file on the Mac. Not versioned, like the mix.

/// What the sleeve's menu asks for.
enum SongImageAction: Equatable {
    case choose, remove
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

/// A photo behind a band (the Radio's wide art), darkened toward the text so the title stays
/// readable, running up under the toolbar like the band's colour does. Draw the band's content
/// in the dark appearance on it (`songCoverAppearance`).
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

    /// A small pencil in the sleeve's bottom corner: the picture can be changed. Left off
    /// sleeves too small to carry it.
    @ViewBuilder func editablePictureBadge(sleeveSize: CGFloat) -> some View {
        if sleeveSize >= 64 {
            overlay(alignment: .bottomTrailing) {
                Image(systemName: "pencil")
                    .font(.system(size: sleeveSize >= 120 ? 13 : 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: sleeveSize >= 120 ? 28 : 24, height: sleeveSize >= 120 ? 28 : 24)
                    .background(.black.opacity(0.55), in: Circle())
                    .overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1) }
                    .padding(SaudadeSpace.s4)
                    .accessibilityHidden(true)
            }
        } else {
            self
        }
    }
}

/// The items of the sleeve's menu: choose or remove the song's picture.
struct SongImageMenuItems: View {
    let hasPicture: Bool
    let perform: (SongImageAction) -> Void

    var body: some View {
        Button(hasPicture ? "Change Picture…" : "Choose Picture…", systemImage: "photo") { perform(.choose) }
        if hasPicture {
            Button("Remove Picture", systemImage: "minus.circle") { perform(.remove) }
        }
    }
}

extension ProjectStore {
    /// The song's cover: its own picture, else the picture of the mood it was started from
    /// (`Project.mood`); nil = neither.
    @MainActor func cover(of project: Project) -> CGImage? {
        image(project.pictureFile, of: project.id) ?? project.mood.flatMap { CoverArt.mood($0) }
    }
}

extension ProjectViewModel {
    /// Whether the song has a picture of its own, which can be removed; a mood's doesn't count.
    var hasPicture: Bool { project.pictureFile != nil }
}

/// Presents the picture picker while `isChoosing` and saves the pick as the song's picture.
/// The pick is saved whatever the presentation binding does on the way out (it is cleared
/// before the picker hands over the file, which used to drop the pick).
private struct SongImagePicker: ViewModifier {
    let model: ProjectViewModel
    @Binding var isChoosing: Bool
    @State private var item: PhotosPickerItem?
    @State private var error: String?

    func body(content: Content) -> some View {
        content
            #if os(macOS)
            .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.image]) { result in
                do {
                    let url = try result.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    try model.setPicture(try Data(contentsOf: url))
                } catch let error as CocoaError where error.code == .userCancelled {
                    return
                } catch {
                    self.error = error.localizedDescription
                }
            }
            #else
            .photosPicker(isPresented: $isChoosing, selection: $item, matching: .images, preferredItemEncoding: .compatible)
            .onChange(of: item) { _, picked in
                guard let picked else { return }
                item = nil
                Task {
                    do {
                        guard let data = try await picked.loadTransferable(type: Data.self) else { throw ProjectStore.ImageError() }
                        try model.setPicture(data)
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
}

extension View {
    /// Shows the picture picker while `isChoosing` and saves the pick as `model`'s picture.
    func songImagePicker(model: ProjectViewModel, isChoosing: Binding<Bool>) -> some View {
        modifier(SongImagePicker(model: model, isChoosing: isChoosing))
    }
}

extension ProjectViewModel {
    /// Runs a sleeve-menu action: removing at once, choosing through the picker.
    func perform(_ action: SongImageAction, choosing: Binding<Bool>) {
        switch action {
        case .choose: choosing.wrappedValue = true
        case .remove: removePicture()
        }
    }
}
