# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name = "fogless-sdk"
  spec.version = "0.1.0"
  spec.authors = ["Maikers"]
  spec.email = ["code@chainsona.dev"]
  spec.summary = "Official zero-dependency Ruby SDK for Fogless by Maikers"
  spec.description = "Solana History & DAS JSON-RPC (/api/rpc), Streamable HTTP MCP 2026-07-28 (/mcp), Encoded Archive SQL, public REST endpoints, and OpenSSL Ed25519 receipt verification."
  spec.homepage = "https://docs.maikers.com/sdk/fogless"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2.0"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/maikershq/fogless-sdk-ruby"
  spec.metadata["changelog_uri"] = "https://github.com/maikershq/fogless-sdk-ruby/blob/main/CHANGELOG.md"

  spec.files = Dir["lib/**/*.rb", "README.md", "LICENSE", "CHANGELOG.md"]
  spec.require_paths = ["lib"]
end
