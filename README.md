# Fogless Ruby SDK (`fogless-sdk`)

[![CI](https://github.com/maikershq/fogless-sdk-ruby/actions/workflows/ci.yml/badge.svg)](https://github.com/maikershq/fogless-sdk-ruby/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-E8B84A.svg?style=flat-square)](./LICENSE)
[![Ruby 3.2+](https://img.shields.io/badge/Ruby-3.2%2B-CC342D.svg?style=flat-square)](https://www.ruby-lang.org/)
[![Zero Dependencies](https://img.shields.io/badge/Runtime%20Deps-0-48B06E.svg?style=flat-square)](./fogless-sdk.gemspec)

Official zero-dependency Ruby SDK for [Fogless](https://fogless.xyz) by Maikers.
Built purely on Ruby stdlib (`Net::HTTP`, `JSON`, `OpenSSL::PKey` Ed25519) — covering `/api/rpc`, batching, Streamable HTTP MCP `2026-07-28`, `/api/encoded/sql`, public REST endpoints, and cryptographic Ed25519 receipt verification.

> **Scope note:** Fogless `/api/rpc` is a read-only Solana History, Effects & DAS API, not a validator RPC. Methods such as `sendTransaction` and `getAccountInfo` raise `Fogless::MethodNotSupportedError` (`-32601`) with server replacement hints.

## Install

In your `Gemfile`:

```ruby
gem "fogless-sdk", git: "https://github.com/maikershq/fogless-sdk-ruby.git", tag: "v0.1.0"
```

## Quickstart

```ruby
require "fogless"

client = Fogless::Client.new # reads FOGLESS_API_KEY automatically

# Public endpoint (no key required)
puts client.health

# History & DAS JSON-RPC (/api/rpc)
fresh = client.get_freshness
puts "#{fresh.result} credits=#{fresh.credits}"

# Streamable HTTP MCP 2026-07-28 with OpenSSL Ed25519 receipt verification
price = client.mcp_call_tool(
  "price_check",
  { mint: "So11111111111111111111111111111111111111112" },
  verify: true
)
puts "verified=#{price.receipt_verified} sync=#{price.sync&.state}"
```

## Official Fogless SDKs

| Language | Repository |
| --- | --- |
| TypeScript / JS | [maikershq/fogless-sdk-ts](https://github.com/maikershq/fogless-sdk-ts) |
| Python | [maikershq/fogless-sdk-python](https://github.com/maikershq/fogless-sdk-python) |
| Go | [maikershq/fogless-sdk-go](https://github.com/maikershq/fogless-sdk-go) |
| Rust | [maikershq/fogless-sdk-rust](https://github.com/maikershq/fogless-sdk-rust) |
| Java / JVM | [maikershq/fogless-sdk-java](https://github.com/maikershq/fogless-sdk-java) |
| Swift | [maikershq/fogless-sdk-swift](https://github.com/maikershq/fogless-sdk-swift) |
| Ruby | [maikershq/fogless-sdk-ruby](https://github.com/maikershq/fogless-sdk-ruby) |

## Verification

```bash
ruby -Ilib test/test_fogless.rb
```

See [docs/index.md](./docs/index.md) and [docs.maikers.com/sdk/fogless](https://docs.maikers.com/sdk/fogless).

## License

MIT. See [LICENSE](./LICENSE).
