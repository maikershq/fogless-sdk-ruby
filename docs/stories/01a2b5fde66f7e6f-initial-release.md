---
date: 2026-12-27
type: success
status: validated
related_specs:
  - ../specs/01a2b5fde66f7e6f-ruby-sdk.md
evidence_links:
  - ../../test/test_fogless.rb
---

# Initial Release of `fogless-sdk` Ruby Gem (`v0.1.0`)

## Context

Ruby developers needed a zero-dependency Fogless gem compatible with Ruby 3.2+ and OpenSSL 3 Ed25519.

## What Worked

- Stdlib `OpenSSL::PKey.read(public_key_pem).verify(nil, sig, canonical)` verified the exact cross-language Fogless receipt test vector cleanly with zero external gems.
