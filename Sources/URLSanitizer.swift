import Foundation

struct URLCleanResult: Equatable {
    let originalURL: String
    let cleanedURL: String
    let removedParameters: [String]

    var removedCount: Int { removedParameters.count }
}

/// Deterministic, strictly local URL tracking-parameter sanitizer.
/// Zero network requests, zero URL shorteners. Preserves functional query parameters and #fragment.
enum URLSanitizer {
    private static let maxURLLength = 8_192

    private static let globalTrackingParams: Set<String> = [
        "fbclid",
        "gclid",
        "gbraid",
        "wbraid",
        "dclid",
        "msclkid",
        "ttclid",
        "yclid",
        "igshid",
        "mc_cid",
        "mc_eid",
        "_hsenc",
        "_hsmi",
        "mkt_tok",
        "vero_id",
        "oly_enc_id",
        "oly_anon_id",
        "ref_src",
        "ref_url",
        "spm",
        "s_cid",
        "wickedid"
    ]

    /// Cleans tracking parameters from a single http(s) URL.
    /// Returns nil if the input is not a single http(s) URL or contains no removable tracking parameters.
    static func clean(_ raw: String) -> URLCleanResult? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.count <= maxURLLength,
              !trimmed.contains(where: { $0.isWhitespace || $0.isNewline }) else {
            return nil
        }

        guard var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let rawHost = components.host?.lowercased(),
              !rawHost.isEmpty else {
            return nil
        }

        guard let encodedItems = components.percentEncodedQueryItems, !encodedItems.isEmpty else {
            return nil
        }

        var keptItems: [URLQueryItem] = []
        var removedNames: [String] = []
        keptItems.reserveCapacity(encodedItems.count)

        for item in encodedItems {
            let decodedName = (item.name.removingPercentEncoding ?? item.name).lowercased()
            if isTrackingParameter(decodedName, host: rawHost) {
                removedNames.append(item.name.removingPercentEncoding ?? item.name)
            } else {
                keptItems.append(item)
            }
        }

        guard !removedNames.isEmpty else {
            return nil
        }

        components.percentEncodedQueryItems = keptItems.isEmpty ? nil : keptItems
        guard let cleaned = components.string, !cleaned.isEmpty, cleaned != trimmed else {
            return nil
        }

        return URLCleanResult(
            originalURL: trimmed,
            cleanedURL: cleaned,
            removedParameters: removedNames
        )
    }

    static func hasTrackingParameters(_ raw: String) -> Bool {
        clean(raw) != nil
    }

    private static func isTrackingParameter(_ lowerName: String, host: String) -> Bool {
        if lowerName.hasPrefix("utm_") {
            return true
        }
        if globalTrackingParams.contains(lowerName) {
            return true
        }
        if lowerName == "si" {
            return isYouTubeHost(host) || isSpotifyHost(host)
        }
        if lowerName == "feature" {
            return isYouTubeHost(host)
        }
        return false
    }

    private static func isYouTubeHost(_ host: String) -> Bool {
        host == "youtu.be" || host == "youtube.com" || host.hasSuffix(".youtube.com")
    }

    private static func isSpotifyHost(_ host: String) -> Bool {
        host == "open.spotify.com" || host == "spotify.com" || host.hasSuffix(".spotify.com")
    }
}
