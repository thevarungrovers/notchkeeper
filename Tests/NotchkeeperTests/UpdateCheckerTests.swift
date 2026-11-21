import Foundation
import Testing
@testable import Notchkeeper

@Suite struct UpdateCheckerTests {
    @Test(arguments: [
        ("0.10.0", "0.9.9", true),
        ("1.0.0", "0.99.99", true),
        ("0.3.1", "0.3.0", true),
        ("0.3.0", "0.3.0", false),
        ("0.2.9", "0.3.0", false),
        ("0.4.0-beta", "0.3.0", false),
        ("0.4", "0.3.0", false),
    ])
    func comparesVersions(newer: String, current: String, expected: Bool) {
        #expect(UpdateChecker.isNewer(newer, than: current) == expected)
    }

    /// Reads tags from a local repository, so no network is needed.
    @Test func findsTheHighestVersionTag() {
        let repo = TempDir()
        let git = "/usr/bin/git"
        let env = ["HOME": repo.url.path, "PATH": "/usr/bin:/bin",
                   "GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com",
                   "GIT_COMMITTER_NAME": "Test", "GIT_COMMITTER_EMAIL": "test@example.com"]
        run(git, ["init", "-q"], environment: env, in: repo.url)
        run(git, ["commit", "-q", "--allow-empty", "-m", "start"], environment: env, in: repo.url)
        for tag in ["v0.2.0", "v0.10.0", "v0.9.0", "1.5.0", "v2.0.0-beta", "release"] {
            run(git, ["tag", tag], environment: env, in: repo.url)
        }
        #expect(UpdateChecker.latestTag(at: repo.url.path) == "0.10.0")
    }

    @Test func aMissingRepositoryGivesNothing() {
        #expect(UpdateChecker.latestTag(at: TempDir().url.appendingPathComponent("nope").path) == nil)
    }

    @Test func needsARepositoryToCheck() {
        #expect(!UpdateChecker(currentVersion: "1.0.0", repository: "", remote: "").isConfigured)
        #expect(!UpdateChecker(currentVersion: "", repository: "owner/repo", remote: "").isConfigured)
        #expect(UpdateChecker(currentVersion: "1.0.0", repository: "owner/repo", remote: "").isConfigured)
    }
}
