import SwiftUI

/// SwiftUI's `@State`, used by its type. In the macOS 27 SDK the plain `@State` spelling is a macro
/// that only ships with Xcode, and this project also builds with just the Command Line Tools.
typealias ViewState = SwiftUI.State
