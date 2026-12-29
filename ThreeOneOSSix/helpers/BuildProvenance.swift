import Foundation

/// Build provenance marker for release verification.
///
/// CI reads the literal below from this file and checks that the packaged
/// binary contains it (see .github/workflows/build-unsigned-ipa.yml). The
/// token is compiled into every configuration and written to the launch log,
/// so it is always present in a binary built from this source tree.
enum BuildProvenance {
    static let token = "compass-provenance-1.1.2-b43-9f3a6c1e"
}
