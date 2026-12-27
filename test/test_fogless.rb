# frozen_string_literal: true

require "minitest/autorun"
require_relative "../lib/fogless"

class FoglessRubySdkTest < Minitest::Test
  VECTOR_PEM = <<~PEM
    -----BEGIN PUBLIC KEY-----
    MCowBQYDK2VwAyEAwOmKXueN/zmyka5RUS3Km8VFebBNQpa4G5JGYdSewI0=
    -----END PUBLIC KEY-----
  PEM

  VECTOR_RECEIPT = {
    "v" => 1,
    "alg" => "Ed25519",
    "keyId" => "fgl-ed25519-4be46d60d6d9e7f9",
    "tool" => "price_check",
    "argsHash" => "6cda80e346b6771e2530a675dc347bece2d72e5dabcb3b66dbc68024f9229c12",
    "slotWatermark" => 486_481_447,
    "coverageHash" => "ccbc6726842d83aea07933c211d212d83713fd67442f8d13bd743ad93fb89bc3",
    "resultSha256" => "c51857d29b203dc6492f711ed550a2991ef30c99c2f290c2a822823a62bbdde0",
    "issuedAt" => "2026-12-27T05:30:00.000Z",
    "sig" => "hPD0VPoPUgfRJKAegDjh192FwTqLaFfv2xnhZlA8aVC5h4jehc6yU32h5rtUONxzqNPdS_4ZfHb7DsZ_oA_GAQ"
  }.freeze

  def test_canonical_and_ed25519_vector
    assert_equal '{"a":{"c":3,"d":4},"b":2}', Fogless::Canonical.serialize({ "b" => 2, "a" => { "d" => 4, "c" => 3 } })
    assert Fogless::Canonical.verify_receipt(VECTOR_RECEIPT, VECTOR_PEM)
    refute Fogless::Canonical.verify_receipt(VECTOR_RECEIPT.merge("slotWatermark" => 1), VECTOR_PEM)
    assert Fogless::Canonical.verify_tool_result_receipt(
      {
        "isError" => false,
        "content" => [{ "type" => "text", "text" => "SOL price ok" }],
        "structuredContent" => { "ok" => true, "priceUsd" => 182.5, "coverage" => { "complete" => true }, "receipt" => VECTOR_RECEIPT }
      },
      VECTOR_PEM
    )
  end

  def test_rpc_mcp_sql_and_errors
    sql_attempts = 0
    transport = lambda do |_method, url, headers, body|
      if url.end_with?("/api/health")
        return Fogless::RawResponse.new(status: 200, headers: {}, body: '{"ok":true}')
      end
      if url.end_with?("/.well-known/fogless-receipt-key.json")
        return Fogless::RawResponse.new(status: 200, headers: {}, body: JSON.generate({ keyId: VECTOR_RECEIPT["keyId"], publicKeyPem: VECTOR_PEM }))
      end
      if url.end_with?("/api/rpc")
        return Fogless::RawResponse.new(status: 200, headers: { "X-Fogless-Credits-Cost" => "3" }, body: '[{"jsonrpc":"2.0","id":1,"result":{"ok":true}},{"jsonrpc":"2.0","id":2,"result":{"ok":true}}]') if body.start_with?("[")
        if body.include?("getTransaction")
          return Fogless::RawResponse.new(status: 200, headers: {}, body: '{"jsonrpc":"2.0","id":1,"error":{"code":-32601,"message":"not supported","data":{"notValidatorRpc":true,"hint":"Use fogless_getSignatureEffects"}}}')
        end
        return Fogless::RawResponse.new(status: 200, headers: { "X-Fogless-Credits-Cost" => "1", "X-Fogless-Credits-Remaining" => "2499" }, body: '{"jsonrpc":"2.0","id":1,"result":{"tipSlot":486481447}}')
      end
      if url.include?("/mcp")
        assert_equal "2026-07-28", headers["MCP-Protocol-Version"]
        payload = {
          jsonrpc: "2.0",
          id: 1,
          result: {
            isError: false,
            content: [{ type: "text", text: "SOL price ok" }],
            structuredContent: { ok: true, priceUsd: 182.5, coverage: { complete: true }, receipt: VECTOR_RECEIPT }
          }
        }
        return Fogless::RawResponse.new(status: 200, headers: { "X-Fogless-Sync-State" => "live", "X-Fogless-Lag-Slots" => "0", "X-Fogless-Tier" => "vip" }, body: JSON.generate(payload))
      end
      if url.end_with?("/api/encoded/sql")
        sql_attempts += 1
        return Fogless::RawResponse.new(status: 429, headers: { "Retry-After" => "1" }, body: '{"error":"limited"}') if sql_attempts == 1
        return Fogless::RawResponse.new(status: 200, headers: {}, body: '{"columns":["n"],"rows":[[1]]}')
      end
      Fogless::RawResponse.new(status: 404, headers: {}, body: '{"error":"not found"}')
    end

    client = Fogless::Client.new(
      api_key: "fgl_testkey1234567890123456789012345678901234",
      base_url: "https://fogless.example",
      max_retries: 1,
      transport: transport,
      sleep_fn: ->(_) {}
    )

    assert_equal true, client.health["ok"]
    fresh = client.get_freshness
    assert_equal 2499, fresh.credits.remaining
    assert_equal 2, client.rpc_batch([{ method: "fogless_getFreshness" }, { method: "fogless_getOverview" }]).results.length

    err = assert_raises(Fogless::MethodNotSupportedError) { client.rpc_call("getTransaction") }
    assert err.not_validator_rpc?

    tool = client.mcp_call_tool("price_check", { mint: "So11111111111111111111111111111111111111112" }, verify: true)
    assert_equal true, tool.receipt_verified
    assert_equal "live", tool.sync.state

    sql = client.sql_query("SELECT 1 AS n")
    assert_equal 2, sql_attempts
    assert_equal [[1]], sql["rows"]
  end
end
