// Records macOS system audio (everything the Mac plays, headphones or speakers) to a WAV file
// through ScreenCaptureKit. Usage: systap <out.wav>. Stops cleanly on SIGINT/SIGTERM.
// Needs Screen Recording permission for the terminal app that runs it.
import AVFoundation
import Foundation
import ScreenCaptureKit

final class Recorder: NSObject, SCStreamOutput, SCStreamDelegate {
  private let url: URL
  private var file: AVAudioFile?
  private var stream: SCStream?
  private let queue = DispatchQueue(label: "systap.audio")

  init(url: URL) { self.url = url }

  func start() async throws {
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
    guard let display = content.displays.first else { throw fail("no display found") }
    let config = SCStreamConfiguration()
    config.capturesAudio = true
    config.excludesCurrentProcessAudio = true
    config.sampleRate = 48000
    config.channelCount = 2
    // Video can't be turned off, so keep it as small and slow as possible.
    config.width = 2
    config.height = 2
    config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
    let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: config, delegate: self)
    try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
    try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
    try await stream.startCapture()
    self.stream = stream
  }

  func stop() async {
    try? await stream?.stopCapture()
    queue.sync { file = nil }  // releasing the AVAudioFile finalizes the WAV header
  }

  func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
    guard type == .audio, buffer.isValid,
          let description = buffer.formatDescription?.audioStreamBasicDescription else { return }
    var asbd = description
    guard let format = AVAudioFormat(streamDescription: &asbd) else { return }
    try? buffer.withAudioBufferList { list, _ in
      guard let pcm = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: list.unsafePointer) else { return }
      if file == nil {
        file = try AVAudioFile(forWriting: url, settings: format.settings,
                               commonFormat: format.commonFormat, interleaved: format.isInterleaved)
      }
      try file?.write(from: pcm)
    }
  }

  func stream(_ stream: SCStream, didStopWithError error: Error) {
    FileHandle.standardError.write("systap: stream stopped: \(error.localizedDescription)\n".data(using: .utf8)!)
    exit(1)
  }

  private func fail(_ message: String) -> NSError {
    NSError(domain: "systap", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
  }
}

guard CommandLine.arguments.count == 2 else {
  FileHandle.standardError.write("usage: systap <out.wav>\n".data(using: .utf8)!)
  exit(2)
}

let recorder = Recorder(url: URL(fileURLWithPath: CommandLine.arguments[1]))
var signalSources: [DispatchSourceSignal] = []
for sig in [SIGINT, SIGTERM] {
  signal(sig, SIG_IGN)
  let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
  source.setEventHandler {
    Task {
      await recorder.stop()
      exit(0)
    }
  }
  source.resume()
  signalSources.append(source)
}

Task {
  do {
    try await recorder.start()
    print("systap: recording")
  } catch {
    FileHandle.standardError.write("systap: \(error.localizedDescription)\n".data(using: .utf8)!)
    exit(1)
  }
}
dispatchMain()
