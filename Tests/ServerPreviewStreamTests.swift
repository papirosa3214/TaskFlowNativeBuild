import AVFoundation
import XCTest
@testable import TaskFlow

/// Мост серверного превью (GigaAM-v4 по WebSocket): адрес потока и
/// приведение звука микрофона к тому, что ждёт сервер — 16 кГц, моно, s16le.
///
/// Главная ловушка — длительность. `AVAudioConverter` за один вызов забирает
/// не больше своего внутреннего буфера (4096 кадров), и без нарезки из куска
/// в 100 мс до сервера доходило ~1365 кадров из 1600: речь звучала на 15 %
/// быстрее и распознавалась хуже. Проверяется суммой по кускам, а не
/// отдельным вызовом.
final class ServerPreviewStreamTests: XCTestCase {
    private func buffer(
        sampleRate: Double,
        channels: AVAudioChannelCount = 1,
        frames: AVAudioFrameCount,
        amplitude: Float = 0.4
    ) throws -> AVAudioPCMBuffer {
        let format = try XCTUnwrap(
            AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels)
        )
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        pcm.frameLength = frames
        let data = try XCTUnwrap(pcm.floatChannelData)
        for channel in 0..<Int(channels) {
            for index in 0..<Int(frames) {
                data[channel][index] = amplitude * sin(Float(index) * 0.05)
            }
        }
        return pcm
    }

    /// Сколько кадров 16 кГц вышло из `count` кусков по `frames` кадров.
    private func outputFrames(
        sampleRate: Double,
        frames: AVAudioFrameCount,
        count: Int,
        channels: AVAudioChannelCount = 1,
        amplitude: Float = 0.4
    ) throws -> [Int] {
        let input = try buffer(
            sampleRate: sampleRate,
            channels: channels,
            frames: frames,
            amplitude: amplitude
        )
        let converter = try XCTUnwrap(AVAudioConverter(from: input.format, to: ServerPreviewStream.pcmFormat))
        return try (0..<count).map { _ in
            let data = try XCTUnwrap(
                ServerPreviewStream.pcmData(
                    from: input,
                    converter: converter,
                    output: ServerPreviewStream.pcmFormat
                )
            )
            return data.count / MemoryLayout<Int16>.size
        }
    }

    func testEndpointUsesAPIHostAndPort() throws {
        let url = try XCTUnwrap(ServerPreviewStream.endpoint)

        XCTAssertEqual(url.scheme, APIClient.baseURL.scheme == "https" ? "wss" : "ws")
        XCTAssertEqual(url.host, APIClient.baseURL.host)
        XCTAssertEqual(url.port, APIClient.baseURL.port)
        XCTAssertTrue(url.path.hasSuffix("/api/audio/transcribe/stream"))
    }

    /// Один кусок микрофона (100 мс при 48 кГц) остаётся 100 мс звука.
    func testHundredMillisecondsStayHundredMilliseconds() throws {
        let sizes = try outputFrames(sampleRate: 48_000, frames: 4_800, count: 1)

        XCTAssertEqual(Double(sizes[0]), 1_600, accuracy: 12, "100 мс при 16 кГц — это 1600 кадров")
    }

    /// Десять секунд... точнее, десять кусков подряд: суммарная длительность
    /// не плывёт — иначе речь постепенно ускоряется и разваливается.
    func testTenChunksKeepTotalDuration() throws {
        let sizes = try outputFrames(sampleRate: 48_000, frames: 4_800, count: 10)
        let total = sizes.reduce(0, +)

        XCTAssertEqual(Double(total), 16_000, accuracy: 160, "1 секунда звука = 16000 кадров 16 кГц")
        XCTAssertTrue(sizes.allSatisfy { $0 > 1_500 }, "ни один кусок не теряет звук: \(sizes)")
    }

    /// Микрофон Mac и старые маршруты дают 44,1 кГц — частота приводится.
    func testFortyFourOneKilohertzBecomesSixteen() throws {
        let sizes = try outputFrames(sampleRate: 44_100, frames: 4_410, count: 10)

        XCTAssertEqual(Double(sizes.reduce(0, +)), 16_000, accuracy: 160)
    }

    /// Стерео с микрофона сводится в моно, а не теряет канал целиком.
    func testStereoIsDownmixedToMono() throws {
        let stereo = try outputFrames(sampleRate: 48_000, frames: 4_800, count: 1, channels: 2)
        let mono = try outputFrames(sampleRate: 48_000, frames: 4_800, count: 1)

        XCTAssertEqual(Double(stereo[0]), Double(mono[0]), accuracy: 4)
    }

    /// Тишина остаётся тишиной: в PCM не должно появляться мусора.
    func testSilenceStaysSilent() throws {
        let input = try buffer(sampleRate: 48_000, frames: 4_800, amplitude: 0)
        let converter = try XCTUnwrap(AVAudioConverter(from: input.format, to: ServerPreviewStream.pcmFormat))
        let data = try XCTUnwrap(
            ServerPreviewStream.pcmData(
                from: input,
                converter: converter,
                output: ServerPreviewStream.pcmFormat
            )
        )

        XCTAssertTrue(data.allSatisfy { $0 == 0 })
    }
}
