# Licensing and distribution scope

## What this source package contains

Only original build scripts, adapter code, tests and documentation. These
files use the included MIT licence. No upstream emulator source or compiled
core is bundled. Dependencies are fetched by the user from pinned public
sources and remain outside the public source archive.

The MIT licence does not relicense downloaded code or the generated core.

## Upstream terms

The pinned Snes9x 2005 copyright file contains Snes9x non-commercial terms,
MIT-style Libretro notices and GPL notices for inherited code:

https://github.com/libretro/snes9x2005/blob/a79dfe9047e7fec58808aefe48ad2bf499c7af11/copyright

The builder preserves that file with its local output. The downloaded
source retains its original per-file notices. Debian's target library
package retains its own copyright information under the extracted sysroot.
The glibc package and source are available from Debian's archive:

https://archive.debian.org/debian/pool/main/c/cross-toolchain-base/

## What remains unresolved

This source preview does not establish whether all inherited licence notices
correspond to code entering this particular binary, whether applicable
exceptions exist, or whether loading that binary into Capcom's proprietary
frontend is permitted under every applicable licence.

The upstream mixture of GPL notices and non-commercial conditions also
requires review; publishing source alone does not resolve an incompatible
combination. An upstream repository being public is not proof that every
possible downstream distribution is compliant.

A separate .so, a separate repository, a disclaimer, or asking users to
compile does not automatically resolve these questions. This project makes
no claim that all potential legal conflicts have been eliminated.

## Community release policy

- Publish this allowlisted source package only.
- Keep build/, dist/, generated shared libraries and downloaded dependencies
  out of releases and Git commits.
- Keep ROMs, firmware dumps, game artwork/music, Capcom executables and CHA
  disk images out of the repository.
- Do not describe a generated core as wholly MIT-licensed or wholly GPL.
- Do not claim that upstream authors, Choko or Capcom endorse it.
- Before distributing a compiled core, audit the actual compiled sources
  and resolve relevant permissions/compatibility with appropriate rights
  holders or qualified legal advice. Publishing corresponding source may
  be necessary but does not cure a licence incompatibility by itself.

If proprietary-process linking cannot be cleared, a separate compatible
frontend process is an alternative architecture to investigate. That is not
implemented here and does not remove the emulator's own licence obligations.

For background on private modification, distribution and plug-ins:

https://www.gnu.org/licenses/gpl-faq.html

These notes describe the project's packaging policy and known questions;
they are not a legal clearance or a transfer of liability to users.
