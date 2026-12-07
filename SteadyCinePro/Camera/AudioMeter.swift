import Foundation
import AVFoundation

struct AudioLevelReading {
    var leftDB: Float = -60.0
    var rightDB: Float = -60.0
    var peakDB: Float = -60.0

    var normalizedLeft: Float {
        max(0, min(1, (leftDB + 60.0) / 60.0))
    }

    var normalizedRight: Float {
        max(0, min(1, (rightDB + 60.0) / 60.0))
    }
}

final class AudioMeter {
    func analyze(sampleBuffer: CMSampleBuffer) -> AudioLevelReading {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc)?.pointee else {
            return AudioLevelReading()
        }

        var blockBuffer: CMBlockBuffer?
        var audioBufferList = AudioBufferList(
            mNumberBuffers: 1,
            mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: nil)
        )

        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: &audioBufferList,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            audioBufferListOut: &blockBuffer
        )

        guard status == noErr,
              let data = audioBufferList.mBuffers.mData else {
            return AudioLevelReading()
        }

        let channels = max(1, Int(asbd.mChannelsPerFrame))
        let byteCount = Int(audioBufferList.mBuffers.mDataByteSize)

        if asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0 {
            let sampleCount = byteCount / MemoryLayout<Float>.size
            let samples = data.bindMemory(to: Float.self, capacity: sampleCount)
            return computeDB(samples: samples, count: sampleCount, channels: channels)
        } else {
            let sampleCount = byteCount / MemoryLayout<Int16>.size
            let samples = data.bindMemory(to: Int16.self, capacity: sampleCount)
            var sumL: Double = 0
            var sumR: Double = 0
            var peak: Float = 0
            let frames = sampleCount / channels

            for i in 0..<frames {
                let l = Float(samples[i * channels]) / Float(Int16.max)
                let r = channels > 1 ? Float(samples[i * channels + 1]) / Float(Int16.max) : l
                sumL += Double(l * l)
                sumR += Double(r * r)
                peak = max(peak, abs(l), abs(r))
            }

            let rmsL = frames > 0 ? sqrt(sumL / Double(frames)) : 0
            let rmsR = frames > 0 ? sqrt(sumR / Double(frames)) : 0
            return AudioLevelReading(
                leftDB: toDB(Float(rmsL)),
                rightDB: toDB(Float(rmsR)),
                peakDB: toDB(peak)
            )
        }
    }

    private func computeDB(samples: UnsafePointer<Float>, count: Int, channels: Int) -> AudioLevelReading {
        var sumL: Double = 0
        var sumR: Double = 0
        var peak: Float = 0
        let frames = count / channels

        for i in 0..<frames {
            let l = samples[i * channels]
            let r = channels > 1 ? samples[i * channels + 1] : l
            sumL += Double(l * l)
            sumR += Double(r * r)
            peak = max(peak, abs(l), abs(r))
        }

        let rmsL = frames > 0 ? sqrt(sumL / Double(frames)) : 0
        let rmsR = frames > 0 ? sqrt(sumR / Double(frames)) : 0
        return AudioLevelReading(
            leftDB: toDB(Float(rmsL)),
            rightDB: toDB(Float(rmsR)),
            peakDB: toDB(peak)
        )
    }

    private func toDB(_ linear: Float) -> Float {
        guard linear > 0.00001 else { return -60.0 }
        return max(-60.0, min(0.0, 20.0 * log10(linear)))
    }
}
