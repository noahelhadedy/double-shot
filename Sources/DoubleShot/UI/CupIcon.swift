import AppKit

/// The menu bar cup from KeepingYouAwake (MIT, Marcel Dierkes): outline when off, solid when on.
/// Template image, so macOS tints it for light and dark menu bars.
enum CupIcon {
    static func image(awake: Bool) -> NSImage? {
        // Running from `swift run`, where the bundle has no resources
        let image = Bundle.main.image(forResource: awake ? "Active" : "Inactive")
            ?? NSImage(systemSymbolName: awake ? "cup.and.saucer.fill" : "cup.and.saucer", accessibilityDescription: nil)
        image?.isTemplate = true
        return image
    }
}
