import Foundation

/// Parses real HLS master playlists to enumerate genuine stream resolutions
/// and computes adaptive bitrate targets prioritizing smooth, low-buffer playback.
public final class VideoQualityEngine: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        self.session = URLSession(configuration: config)
    }

    /// Inspects an HLS `#EXT-X-STREAM-INF` manifest to extract only genuinely available variants.
    /// Never invents or upscales resolutions not advertised by the source.
    public func discoverGenuineVariants(for masterURL: URL) async -> [VideoStreamVariant] {
        guard masterURL.pathExtension.lowercased().contains("m3u8") || masterURL.absoluteString.contains(".m3u8") else {
            return []
        }
        do {
            let (data, response) = try await session.data(from: masterURL)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let text = String(data: data, encoding: .utf8) else {
                return []
            }
            return Self.parseHLSMasterManifest(text, baseURL: masterURL)
        } catch {
            return []
        }
    }

    /// Pure parser for HLS master manifests (`#EXT-X-STREAM-INF`). Testable offline.
    public static func parseHLSMasterManifest(_ manifest: String, baseURL: URL) -> [VideoStreamVariant] {
        let lines = manifest.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        var variantsByResolution: [VideoResolution: VideoStreamVariant] = [:]

        var index = 0
        while index < lines.count {
            let line = lines[index]
            if line.hasPrefix("#EXT-X-STREAM-INF:") {
                let attrs = line.replacingOccurrences(of: "#EXT-X-STREAM-INF:", with: "")
                let bandwidth = extractBandwidth(from: attrs) ?? 1_000_000
                let height = extractResolutionHeight(from: attrs)
                let codecs = extractCodecs(from: attrs)

                var nextIndex = index + 1
                while nextIndex < lines.count && (lines[nextIndex].isEmpty || lines[nextIndex].hasPrefix("#")) {
                    nextIndex += 1
                }

                if nextIndex < lines.count,
                   let height,
                   let resolution = VideoResolution.closestMatch(forHeight: height),
                   let resolvedURL = URL(string: lines[nextIndex], relativeTo: baseURL)?.absoluteURL {
                    let candidate = VideoStreamVariant(
                        id: "\(resolution.rawValue)_\(Int(bandwidth))",
                        resolution: resolution,
                        bitrateBps: bandwidth,
                        streamURL: resolvedURL,
                        codecs: codecs
                    )
                    // Keep the cleanest variant per resolution bucket without fabricating higher tiers
                    if let existing = variantsByResolution[resolution] {
                        if candidate.bitrateBps > existing.bitrateBps {
                            variantsByResolution[resolution] = candidate
                        }
                    } else {
                        variantsByResolution[resolution] = candidate
                    }
                }
                index = nextIndex
            }
            index += 1
        }

        return variantsByResolution.values.sorted { $0.resolution < $1.resolution }
    }

    /// Selects the highest suitable resolution given genuine available variants,
    /// user preference, measured network bandwidth, recent stall count, and cellular policy.
    public static func selectOptimalVariant(
        preference: VideoQualityPreference,
        availableVariants: [VideoStreamVariant],
        networkTier: NetworkTier,
        observedBitrateBps: Double?,
        recentStallCount: Int,
        allowCellularHighQuality: Bool
    ) -> VideoStreamVariant? {
        guard !availableVariants.isEmpty else { return nil }
        let sorted = availableVariants.sorted { $0.resolution < $1.resolution }

        switch preference {
        case .manual(let requested):
            if let exact = sorted.first(where: { $0.resolution == requested }) {
                return exact
            }
            // Fall back to highest genuinely available variant not exceeding requested
            return sorted.last(where: { $0.resolution <= requested }) ?? sorted.first

        case .autoHighestSuitable:
            let effectiveBandwidth = estimateSustainedBandwidth(
                networkTier: networkTier,
                observedBitrateBps: observedBitrateBps,
                recentStallCount: recentStallCount
            )

            // Cap cellular bitrate unless user explicitly allowed high quality on cellular
            let cappedBandwidth: Double
            if networkTier == .cellular && !allowCellularHighQuality {
                cappedBandwidth = min(effectiveBandwidth, 4_500_000) // ~720p/1080p safe ceiling on cellular
            } else {
                cappedBandwidth = effectiveBandwidth
            }

            // Require a 20% headroom margin to prioritize stable, stall-free playback over forcing 4K/8K
            let safeBudget = cappedBandwidth * 0.80
            let sustainable = sorted.filter { variant in
                let required = max(variant.bitrateBps, variant.resolution.recommendedMinimumBitrateBps * 0.65)
                return required <= safeBudget
            }
            return sustainable.last ?? sorted.first
        }
    }

    /// Computes AVPlayerItem `preferredPeakBitRate` (0 means unconstrained ABR).
    public static func preferredPeakBitRate(
        preference: VideoQualityPreference,
        selectedVariant: VideoStreamVariant?,
        networkTier: NetworkTier,
        observedBitrateBps: Double?,
        recentStallCount: Int,
        allowCellularHighQuality: Bool
    ) -> Double {
        switch preference {
        case .manual(let resolution):
            if let variant = selectedVariant {
                return variant.bitrateBps * 1.15
            }
            return resolution.recommendedMinimumBitrateBps * 1.25
        case .autoHighestSuitable:
            let sustained = estimateSustainedBandwidth(
                networkTier: networkTier,
                observedBitrateBps: observedBitrateBps,
                recentStallCount: recentStallCount
            )
            if networkTier == .cellular && !allowCellularHighQuality {
                return min(sustained, 4_500_000)
            }
            return sustained * 0.85
        }
    }

    public static func estimateSustainedBandwidth(
        networkTier: NetworkTier,
        observedBitrateBps: Double?,
        recentStallCount: Int
    ) -> Double {
        let base: Double
        if let observed = observedBitrateBps, observed > 100_000 {
            base = min(observed, networkTier.baselineBitrateBps * 2.5)
        } else {
            base = networkTier.baselineBitrateBps
        }
        // Exponential backoff on recent stalls to prevent rebuffer thrashing
        let penaltyFactor = pow(0.65, Double(min(recentStallCount, 4)))
        return max(300_000, base * penaltyFactor)
    }

    private static func extractBandwidth(from attrs: String) -> Double? {
        for key in ["AVERAGE-BANDWIDTH=", "BANDWIDTH="] {
            if let range = attrs.range(of: key) {
                let tail = attrs[range.upperBound...]
                let digits = tail.prefix { $0.isNumber }
                if let value = Double(digits), value > 0 {
                    return value
                }
            }
        }
        return nil
    }

    private static func extractResolutionHeight(from attrs: String) -> Int? {
        guard let range = attrs.range(of: "RESOLUTION=") else { return nil }
        let tail = attrs[range.upperBound...]
        let token = tail.prefix { $0.isNumber || $0 == "x" || $0 == "X" }
        let parts = token.lowercased().split(separator: "x")
        guard parts.count == 2, let height = Int(parts[1]) else { return nil }
        return height
    }

    private static func extractCodecs(from attrs: String) -> String? {
        guard let range = attrs.range(of: "CODECS=\"") else { return nil }
        let tail = attrs[range.upperBound...]
        guard let end = tail.firstIndex(of: "\"") else { return nil }
        return String(tail[..<end])
    }
}
