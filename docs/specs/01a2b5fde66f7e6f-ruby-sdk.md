---
id: 01a2b5fde66f7e6f
date: 2026-12-27
type: spec
status: accepted
---

# Fogless Ruby SDK (`fogless-sdk`)

## Problem and Goal

Ruby and Rails backends need a zero-dependency gem built purely on stdlib `Net::HTTP`, `JSON`, and `OpenSSL::PKey` Ed25519 covering Fogless `/api/rpc`, MCP `2026-07-28`, `/api/encoded/sql`, and public REST endpoints.

### Diagram: Fogless Ruby SDK Architecture

![Fogless Ruby SDK Architecture](./diagrams/01a2b5fde66f7e6f/architecture.svg)

This diagram shows how `Fogless::Client` routes RPC, MCP, SQL, and public requests through stdlib `Net::HTTP` and verifies Ed25519 receipts using `OpenSSL::PKey`.

- References: [client](../../lib/fogless/client.rb), [canonical](../../lib/fogless/canonical.rb), [tests](../../test/test_fogless.rb).
