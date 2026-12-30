# Source and dependency information

LocalISO Boot project code is licensed GPL-3.0-or-later. Third-party components retain their respective licenses and copyright notices.

## Upstream references

| Component | Version | Source |
| --- | --- | --- |
| Ventoy | 1.1.19 | https://github.com/ventoy/Ventoy/tree/v1.1.19 |
| GRUB2 File Manager | 7.4.0 | https://github.com/a1ive/grub2-filemanager/tree/v7.4.0 |

Pinned revisions and hashes are recorded under `vendor/`. Original notices are provided in `licenses/upstream/`. Original project modifications and build tools are in `src/boot/` and `tools/`. Payload inventories, source references and script diffs are under `vendor/audit/`.

## Local builds

The project source archive includes LocalISO Boot code, build scripts, documentation and notices, not upstream binary dependencies. Obtain the pinned dependencies independently and follow [Building from source](BUILD.md). The combined executable incorporates upstream components, including components subject to their own terms (such as Microsoft Boot Manager in the Ventoy carrier). Distribution must follow the applicable licenses, including corresponding-source obligations where applicable. See [Third-party notices](../THIRD_PARTY_NOTICES.md).
