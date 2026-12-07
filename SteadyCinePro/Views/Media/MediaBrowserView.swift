import SwiftUI
import AVKit

struct MediaBrowserView: View {
    @ObservedObject var camera: CameraEngine
    @Environment(\.dismiss) private var dismiss
    @State private var selectedClip: RecordedClipItem?

    var body: some View {
        NavigationStack {
            Group {
                if camera.recordedClips.isEmpty {
                    ContentUnavailableView(
                        "No Clips Recorded Yet",
                        systemImage: "film",
                        description: Text("Clips recorded in SteadyCine Pro appear here and in Apple Photos.")
                    )
                } else {
                    List(camera.recordedClips) { clip in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(clip.url.lastPathComponent)
                                    .font(.headline.monospaced())
                                Text("\(clip.formattedDuration) • \(clip.formattedSize) • \(clip.codecLabel)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            ShareLink(item: clip.url) {
                                Image(systemName: "square.and.arrow.up")
                            }
                            .buttonStyle(.borderless)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedClip = clip
                        }
                    }
                }
            }
            .navigationTitle("Recorded Clips")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $selectedClip) { clip in
                VideoPlayer(player: AVPlayer(url: clip.url))
                    .ignoresSafeArea()
            }
        }
    }
}
