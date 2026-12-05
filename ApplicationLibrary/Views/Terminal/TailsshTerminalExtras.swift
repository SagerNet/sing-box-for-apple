#if canImport(GhosttyTerminal)
    import Foundation
    import GhosttyKit
    import GhosttyTerminal
    import Perception

    @MainActor
    @Perceptible
    public final class TailsshTerminalExtras: NSObject,
        TerminalSurfaceTitleDelegate,
        TerminalSurfaceGridResizeDelegate,
        TerminalSurfaceFocusDelegate,
        TerminalSurfaceCloseDelegate,
        TerminalSurfaceBellDelegate,
        TerminalSurfaceDesktopNotificationDelegate,
        TerminalSurfacePwdDelegate,
        TerminalSurfaceCommandFinishedDelegate,
        TerminalSurfaceLifecycleDelegate,
        TerminalSurfaceColorChangeDelegate,
        TerminalSurfaceOpenURLDelegate,
        TerminalSurfaceHoverLinkDelegate,
        TerminalSurfaceProgressReportDelegate
    {
        @PerceptionIgnored public weak var state: TerminalViewState?
        #if os(iOS)
            @PerceptionIgnored var onCommandKey: ((String) -> Bool)?
            @PerceptionIgnored var alwaysShowsSymbolBar = false
        #endif

        @PerceptionIgnored public var onClose: ((Bool) -> Void)?
        @PerceptionIgnored public var onOpenURL: ((String, TerminalOpenURLKind) -> Void)?
        @PerceptionIgnored public var onDesktopNotification: ((String, String) -> Void)?

        public var title: String = ""
        public var hoveredLink: String?
        public var lastProgressState: TerminalProgressState?
        public var lastProgressPercent: Int?

        override public init() {
            super.init()
        }

        public func terminalDidChangeTitle(_ title: String) {
            state?.terminalDidChangeTitle(title)
            self.title = title
        }

        public func terminalDidResize(_ size: TerminalGridMetrics) {
            state?.terminalDidResize(size)
        }

        public func terminalDidChangeFocus(_ focused: Bool) {
            state?.terminalDidChangeFocus(focused)
        }

        public func terminalDidClose(processAlive: Bool) {
            state?.terminalDidClose(processAlive: processAlive)
            onClose?(processAlive)
        }

        public func terminalDidRingBell() {
            state?.terminalDidRingBell()
        }

        public func terminalDidRequestDesktopNotification(title: String, body: String) {
            state?.terminalDidRequestDesktopNotification(title: title, body: body)
            onDesktopNotification?(title, body)
        }

        public func terminalDidChangeWorkingDirectory(_ path: String) {
            state?.terminalDidChangeWorkingDirectory(path)
        }

        public func terminalDidFinishCommand(exitCode: Int?, durationNanos: UInt64) {
            state?.terminalDidFinishCommand(exitCode: exitCode, durationNanos: durationNanos)
        }

        public func terminalDidAttachSurface(_ surface: TerminalSurface) {
            state?.terminalDidAttachSurface(surface)
        }

        public func terminalDidDetachSurface() {
            state?.terminalDidDetachSurface()
        }

        public func terminalDidChangeColor(_ change: TerminalColorChange) {
            state?.terminalDidChangeColor(change)
        }

        public func terminalDidRequestOpenURL(_ url: String, kind: TerminalOpenURLKind) {
            onOpenURL?(url, kind)
        }

        public func terminalDidUpdateHoverLink(_ url: String?) {
            hoveredLink = url
        }

        public func terminalDidReportProgress(state: TerminalProgressState, percent: Int?) {
            lastProgressState = state
            lastProgressPercent = percent
        }
    }
#endif
