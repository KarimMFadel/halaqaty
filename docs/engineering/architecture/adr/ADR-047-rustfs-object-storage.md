# ADR-047: RustFS Replaces MinIO as the Object Store

**Status:** Accepted (Karim, 2026-12-31)
**Date:** 2026-12-31
**Amends:** the file-storage line of the [constitution](../../../../.specify/memory/constitution.md) (1.6.0), the store named in [ADR-021](ADR-021-chat-persistence-media-and-delivery.md), and the current-provider choice in [ADR-023](ADR-023-provider-adapter-boundaries.md)

## Context

The MinIO repository was archived in April 2026 and is no longer maintained. The release we pin, `RELEASE.2025-10-15T17-29-55Z`, is in the affected range of four High advisories (CVE-2026-41145, CVE-2026-40344, CVE-2026-39414, CVE-2026-34204) that are fixed only in the commercial product. Whether each one can be exploited in our setup was not checked. The app is not released, so there are no user files to move.

## Decision

1. Use RustFS 1.1.0 (Apache 2.0, self-hosted), pinned by digest: `rustfs/rustfs:1.1.0@sha256:2b7ab5b97481d4670de29826b09999ec809ad94e1825cec39642023477742620`.
2. Keep `chat.ObjectStore`, the adapter, the `CHAT_MEDIA_*` settings, the object keys and the versioned private bucket as they are.
3. Turn the RustFS console off. RustFS answers its admin API on the same port as files, so nginx passes only the path of the chat bucket on `files.halaqaty.app` and answers 404 to the rest. Admin work is done on the server.
4. Set up the bucket with `rc`, the client inside the same pinned image. `minio/mc:latest` and our own MinIO build are removed.
5. Name the web app's address in `RUSTFS_CORS_ALLOWED_ORIGINS`. MinIO let any site read a signed link from a script; RustFS lets none until told.
6. Leave the RustFS log directory empty, so its logs go to Docker like every other service.

## Evidence

Two trials on a development computer, 2026-12-30 and 2026-12-31, with the code of `origin/main` at `06a412b0`. Each store ran in a temporary container with its own data. The first compared RustFS with our MinIO image, the second RustFS with SeaweedFS 4.59.

| Check | RustFS 1.1.0 | MinIO | SeaweedFS 4.59 |
|---|---|---|---|
| Chat media and chat observability integration tests, subtests included | 27 of 27 | 27 of 27 | 27 of 27 |
| Hide twice then restore, 50 rounds, through the real adapter | Pass | Pass | Pass |
| Purge of five versions and their markers | Nothing left | Nothing left | Nothing left |
| Purged content found in the raw data folder | 0 of 110 files | 0 of 110 files | **110 of 110 files**, until a cleanup (vacuum) ran |
| State of 300 files after the store process was killed and restarted | All correct | All correct | All correct |
| Unsigned, altered, reused and expired links | Denied | Denied | Denied |
| 30 MB file, range request, link signed for a public host name | Pass | Pass | Pass |
| 1,200 files written and hidden, half of them purged, 20 at a time | 5.3 s and 10.9 s | 1.5 s | 1.1 s |
| Highest memory seen in samples | 203 MiB | 423 MiB | 530 MiB |
| Two markers after two hide requests at the same moment | 200 of 200 | Not tried | 194 of 200 |
| Copy of the data folder taken while the store was busy, opened by a new RustFS | 300 files written before the copy: all correct | Not tried | Not tried |

SeaweedFS cleans a volume by itself only once enough of it is deleted (30% by default), so on default settings purged content can stay on disk with no fixed limit. The copy and restore was tried on 2026-12-31 with the final Compose service. RustFS logged no signed link or signature during these runs.

The nginx rule was tried on 2026-12-31 with the configuration in DEPLOYMENT.md and a test certificate. With the root key, an admin command worked through the public name before the rule and got 404 after it, as did 15 other paths, including ones written to hide the admin path. The API adapter ran its startup check, a 20 MB upload, link, seek, hide, restore and purge through the same address.

The timings and memory come from single runs and only show the order of size.

## Consequences

- Deleting a hidden object again adds a second delete marker in RustFS; MinIO keeps one. The adapter checks first, so repeated calls are safe. Two calls at the same moment leave two markers, and one restore removes one. The file then stays hidden until a later check removes the other; it is never exposed. For a message sent or deleted in the last hour that is within about a minute. For an older one each daily pass, or start of the API, removes one, so it can take up to two days (ADR-021, amended 2026-12-31).
- Local files kept in the old MinIO volume are not moved. The volume stays until someone deletes it.
- RustFS is young: its first stable release line is a few months old. Its advisories must be followed, and the pin updated.
- RustFS issue 10820 reports a failed upload over an object whose metadata is damaged. Chat keys are `chat/<upload id>`, new for every upload, so chat does not write over old files.
- Moving to another S3-compatible store stays possible behind the same adapter. SeaweedFS is the fallback.

## Not covered by the trial

- The production server with its real certificate, a power cut or a damaged disk, and long running time.
- A backup and restore on the real server. The nightly copy in DEPLOYMENT.md section 8 was rehearsed on a development computer on 2026-12-31 and must be restored once on the server before release.
- RustFS on more than one server. The later phases in DEPLOYMENT.md must check it first.
- The erased-list export, which writes to a separate off-server bucket.
- Whether `minio-go`, the client library we keep, is still maintained.

## Alternatives considered

| Option | Not chosen because |
|---|---|
| Stay on MinIO | No more fixes in the free version |
| SeaweedFS 4.59 | Passed the same tests and was faster, but purged content stays on disk until a cleanup runs, which weakens final deletion of messages and accounts. It also used more memory, has more parts to secure, and the advisories read list no fixed version |
| Garage | Its documentation says it has no object versioning, which hiding and restoring need |
| Commercial MinIO (AIStor) | A commercial product; the project avoids subscriptions |
