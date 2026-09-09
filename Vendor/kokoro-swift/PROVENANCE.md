# Vendored: kokoro-swift

Source: https://github.com/mweinbach/kokoro-swift
Revision: 20bf04c506e913ff129d7d2229398180ba24c690
License: Apache-2.0 (see LICENSE)

## Why this is vendored rather than fetched

kokoro-swift declares its Misaki grapheme-to-phoneme engine as a local path
dependency (`Packages/Misaki`). Swift Package Manager refuses to resolve a
*remote* package that itself has a local path dependency:

    package 'kokoro-swift' is required using a revision-based requirement
    and it depends on local package 'misaki', which is not supported

A stable-version requirement fails for the same reason, because Misaki carries
no version. So the package cannot be consumed over the network at all, by
version, branch or revision. Vendoring the source is the only way to use it.

`Tests/` is not vendored, and the matching `.testTarget` is removed from
`Package.swift`. Nothing else is modified.

## Updating

    git clone --depth 1 https://github.com/mweinbach/kokoro-swift /tmp/kokoro
    rsync -a --exclude .git --exclude Tests /tmp/kokoro/ Vendor/kokoro-swift/

Then record the new revision above.
