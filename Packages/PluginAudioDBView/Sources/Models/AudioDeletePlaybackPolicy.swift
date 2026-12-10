import Foundation
import LumiUI

enum AudioDeletePlaybackPolicy {
    static func deletedIdentities(_ urls: [URL]) -> Set<String> {
        Set(urls.map { AudioListFileIdentity.canonicalIdentity(for: $0) })
    }

    static func deletedURLsContainCurrentAudio(currentURL: URL?, deletedIdentities: Set<String>) -> Bool {
        guard let currentURL else { return false }
        return deletedIdentities.contains(AudioListFileIdentity.canonicalIdentity(for: currentURL))
    }

    static func deletedURLsContainCurrentAudio(currentURL: URL?, deletedURLs: [URL]) -> Bool {
        deletedURLsContainCurrentAudio(
            currentURL: currentURL,
            deletedIdentities: deletedIdentities(deletedURLs)
        )
    }

    static func shouldResetDirectlyAfterDelete(
        currentURL: URL?,
        deletedURLs: [URL],
        isPlaybackControllerHandlingDeletion: Bool
    ) -> Bool {
        !isPlaybackControllerHandlingDeletion && deletedURLsContainCurrentAudio(
            currentURL: currentURL,
            deletedURLs: deletedURLs
        )
    }

}
