# CloudKit schema

`everlight-candidate.ckdb` is the **candidate** schema (SYNC_SPEC §2). In Phase 0
it holds only CloudKit's default `Users` type. Phase 1 adds `Playthrough`,
`Event`, `EntryRevision` and `AccountEvent`.

The `cloudkit-schema` workflow imports this file into a container's
**development** environment with `xcrun cktool`. No workflow deploys to a
production environment. That is done by hand in the CloudKit Console, at the
stages listed in SYNC_SPEC §2 (RG-17).
