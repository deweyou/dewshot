import Foundation
import FrameCore

enum SelectionOverlayCompletion {
    case capture(SelectionCapture)
    case recognizeText(SelectionCapture)
    case scrollingScreenshot(SelectionCapture)
    case fullScreen
    case singleScreen(CGRect)
    case startRecording(SelectionCapture, RecordingOptions)

    var selection: SelectionCapture? {
        switch self {
        case let .capture(selection),
             let .recognizeText(selection),
             let .scrollingScreenshot(selection),
             let .startRecording(selection, _):
            selection
        case .fullScreen, .singleScreen:
            nil
        }
    }

    var isFullScreenCapture: Bool {
        switch self {
        case .fullScreen, .singleScreen: true
        default: false
        }
    }

    var recordingOptions: RecordingOptions? {
        switch self {
        case let .startRecording(_, options):
            options
        case .capture, .recognizeText, .scrollingScreenshot, .fullScreen, .singleScreen:
            nil
        }
    }
}
