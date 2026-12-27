# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

module Fogless
  DEFAULT_BASE_URL = "https://fogless.xyz"
  DEFAULT_TIMEOUT = 30
  DEFAULT_MAX_RETRIES = 2
  RPC_MAX_BATCH = 10
  MCP_PROTOCOL_VERSION = "2026-07-28"
  VERSION_META = "io.modelcontextprotocol/protocolVersion"
  CLIENT_CAPS_META = "io.modelcontextprotocol/clientCapabilities"

  RawResponse = Struct.new(:status, :headers, :body, keyword_init: true)
  RpcCredits = Struct.new(:cost, :remaining, :limit, :reset_at, keyword_init: true)
  RpcResponse = Struct.new(:result, :credits, keyword_init: true)
  RpcBatchResponse = Struct.new(:results, :credits, keyword_init: true)
  McpSyncMeta = Struct.new(:state, :updated_at, :tip_slot, :indexed_slot, :lag_slots, :slots_to_sync, :estimated, keyword_init: true)
  McpRateLimit = Struct.new(:limit, :remaining, :reset_sec, :hour_limit, :hour_remaining, :tier, :multiplier, :retry_after_sec, :retry_after_jitter_sec, keyword_init: true)
  McpToolResult = Struct.new(:content, :structured_content, :receipt, :receipt_verified, :is_error, :sync, :rate_limit, :raw, keyword_init: true)

  class Client
    def initialize(
      api_key: nil,
      base_url: DEFAULT_BASE_URL,
      timeout: DEFAULT_TIMEOUT,
      max_retries: DEFAULT_MAX_RETRIES,
      toolset: "all",
      transport: nil,
      sleep_fn: method(:sleep)
    )
      raw_key = api_key.nil? ? ENV["FOGLESS_API_KEY"] : api_key
      @api_key = raw_key && !raw_key.strip.empty? ? raw_key.strip : nil
      @base_url = base_url.chomp("/")
      @timeout = timeout
      @max_retries = [0, max_retries.to_i].max
      @default_toolset = toolset
      @transport = transport
      @sleep_fn = sleep_fn
      @seq = 0
      @cached_key = nil
    end

    # Public REST endpoints (no API key required)
    def health = get_json("/api/health")
    def network = get_json("/api/network")
    def long_tail = get_json("/api/long-tail")
    def rpc_catalogue = get_json("/api/rpc")
    def receipt_key = get_json("/.well-known/fogless-receipt-key.json")

    def price_sources(mint = nil)
      path = mint && !mint.empty? ? "/api/price-sources?mint=#{URI.encode_www_form_component(mint)}" : "/api/price-sources"
      get_json(path)
    end

    def llms_txt
      resp = send_request("GET", "/llms.txt", accept: "text/plain")
      raise Error.new("Fogless HTTP #{resp.status}", status: resp.status) if resp.status >= 400

      resp.body
    end

    # Encoded Archive SQL (/api/encoded/sql)
    def sql_schema = get_json("/api/encoded/sql", auth: true)

    def sql_query(sql, from: nil, to: nil)
      payload = { sql: sql }
      payload[:from] = from unless from.nil?
      payload[:to] = to unless to.nil?
      resp = send_request("POST", "/api/encoded/sql", auth: true, body: JSON.generate(payload))
      parsed = parse_json(resp.body)
      raise_http_error(resp, parsed) if resp.status >= 400
      parsed
    end

    # History, Effects & DAS JSON-RPC 2.0 (/api/rpc)
    def rpc_call(method_name, params = nil)
      @seq += 1
      payload = { jsonrpc: "2.0", id: @seq, method: method_name }
      payload[:params] = params if params && !params.empty?
      resp = send_request("POST", "/api/rpc", auth: true, body: JSON.generate(payload))
      parsed = parse_json(resp.body)
      credits = parse_credits(resp.headers)
      if parsed.is_a?(Hash) && parsed["error"]
        err = parsed["error"]
        raise Fogless.map_rpc_error(
          err["code"].to_i,
          err["message"].to_s,
          status: resp.status,
          data: err["data"],
          retry_after_sec: int_header(resp.headers, "Retry-After"),
          retry_after_jitter_sec: int_header(resp.headers, "X-Fogless-Retry-After-Jitter")
        )
      end
      raise_http_error(resp, parsed) if resp.status >= 400
      RpcResponse.new(result: parsed.is_a?(Hash) ? parsed["result"] : nil, credits: credits)
    end

    def rpc_batch(items)
      if !items.is_a?(Array) || items.empty? || items.length > RPC_MAX_BATCH
        raise RpcError.new("JSON-RPC batch must contain between 1 and #{RPC_MAX_BATCH} requests.", code: -32600)
      end

      payload = items.map do |it|
        @seq += 1
        entry = { jsonrpc: "2.0", id: @seq, method: it[:method] || it["method"] }
        p = it[:params] || it["params"]
        entry[:params] = p if p && !p.empty?
        entry
      end
      resp = send_request("POST", "/api/rpc", auth: true, body: JSON.generate(payload))
      parsed = parse_json(resp.body)
      RpcBatchResponse.new(results: parsed.is_a?(Array) ? parsed : [], credits: parse_credits(resp.headers))
    end

    def get_freshness = rpc_call("fogless_getFreshness")
    def get_overview = rpc_call("fogless_getOverview")
    def get_signature_effects(sig) = rpc_call("fogless_getSignatureEffects", { signature: sig })
    def get_wallet_summary(addr) = rpc_call("fogless_getWalletSummary", { address: addr })
    def get_first_funder(addr) = rpc_call("fogless_getFirstFunder", { address: addr })
    def get_mint_launch(mint) = rpc_call("fogless_getMintLaunch", { mint: mint })
    def get_asset(id) = rpc_call("getAsset", { id: id })

    # Streamable HTTP MCP 2026-07-28 (/mcp)
    def mcp_call_tool(name, arguments = {}, verify: false, toolset: nil)
      @seq += 1
      ts = toolset || @default_toolset
      path = ts && !ts.empty? && ts != "all" ? "/mcp?toolset=#{URI.encode_www_form_component(ts)}" : "/mcp"
      payload = {
        jsonrpc: "2.0",
        id: @seq,
        method: "tools/call",
        params: {
          name: name,
          arguments: arguments || {},
          _meta: { VERSION_META => MCP_PROTOCOL_VERSION, CLIENT_CAPS_META => {} }
        }
      }
      extra = {
        "MCP-Protocol-Version" => MCP_PROTOCOL_VERSION,
        "Mcp-Method" => "tools/call",
        "Mcp-Name" => name
      }
      resp = send_request("POST", path, auth: true, extra_headers: extra, body: JSON.generate(payload), accept: "application/json, text/event-stream")
      parsed = parse_json(resp.body)
      sync = parse_sync(resp.headers)
      rate = parse_rate_limit(resp.headers)
      if parsed.is_a?(Hash) && parsed["error"]
        err = parsed["error"]
        raise Fogless.map_rpc_error(
          err["code"].to_i,
          err["message"].to_s,
          status: resp.status,
          data: err["data"],
          retry_after_sec: rate&.retry_after_sec,
          retry_after_jitter_sec: rate&.retry_after_jitter_sec
        )
      end
      res = parsed.is_a?(Hash) ? (parsed["result"] || {}) : {}
      sc = res["structuredContent"]
      receipt = sc.is_a?(Hash) ? sc["receipt"] : nil
      verified = nil
      if verify && res["isError"] != true && receipt.is_a?(Hash)
        if @cached_key.nil? || @cached_key["keyId"] != receipt["keyId"]
          @cached_key = receipt_key
        end
        verified = Canonical.verify_tool_result_receipt(res, @cached_key["publicKeyPem"])
      end
      McpToolResult.new(
        content: res["content"] || [],
        structured_content: sc,
        receipt: receipt,
        receipt_verified: verified,
        is_error: res["isError"] == true,
        sync: sync,
        rate_limit: rate,
        raw: res
      )
    end

    private

    def get_json(path, auth: false)
      resp = send_request("GET", path, auth: auth)
      parsed = parse_json(resp.body)
      raise_http_error(resp, parsed) if resp.status >= 400
      parsed
    end

    def send_request(method, path, auth: false, extra_headers: {}, body: nil, accept: "application/json")
      if auth && @api_key.nil?
        raise AuthError.new("Fogless API key required. Pass api_key or set FOGLESS_API_KEY (https://fogless.xyz/agents).", status: 401, code: -32001)
      end

      url = "#{@base_url}#{path.start_with?("/") ? path : "/#{path}"}"
      headers = { "Accept" => accept, "User-Agent" => "fogless-sdk-ruby/0.1.0" }.merge(extra_headers)
      headers["Content-Type"] = "application/json" unless body.nil?
      headers["Authorization"] = "Bearer #{@api_key}" if auth

      attempt = 0
      loop do
        resp = execute_http(method, url, headers, body)
        if (resp.status == 429 || resp.status == 503) && attempt < @max_retries
          wait = int_header(resp.headers, "X-Fogless-Retry-After-Jitter") || int_header(resp.headers, "Retry-After") || 1
          attempt += 1
          @sleep_fn.call([[wait, 1].max, 30].min)
          next
        end
        return resp
      end
    end

    def execute_http(method, url, headers, body)
      return @transport.call(method, url, headers, body) if @transport

      uri = URI.parse(url)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = @timeout
      http.read_timeout = @timeout
      req = method == "POST" ? Net::HTTP::Post.new(uri.request_uri) : Net::HTTP::Get.new(uri.request_uri)
      headers.each { |k, v| req[k] = v }
      req.body = body unless body.nil?
      res = http.request(req)
      hdr_map = {}
      res.each_header { |k, v| hdr_map[k] = v }
      RawResponse.new(status: res.code.to_i, headers: hdr_map, body: res.body.to_s)
    rescue Net::ReadTimeout, Net::OpenTimeout => e
      raise TimeoutError.new("Fogless request timed out: #{e.message}", status: 504, code: -32054)
    end

    def parse_json(text)
      return nil if text.nil? || text.strip.empty?

      JSON.parse(text)
    rescue JSON::ParserError
      nil
    end

    def raise_http_error(resp, parsed)
      msg = if parsed.is_a?(Hash)
              parsed["message"] || (parsed["error"].is_a?(String) ? parsed["error"] : parsed.dig("error", "message"))
            end
      raise Fogless.map_rpc_error(
        0,
        msg || "Fogless HTTP #{resp.status}",
        status: resp.status,
        retry_after_sec: int_header(resp.headers, "Retry-After"),
        retry_after_jitter_sec: int_header(resp.headers, "X-Fogless-Retry-After-Jitter")
      )
    end

    def header(hdrs, name)
      target = name.downcase
      hdrs.each { |k, v| return v if k.downcase == target }
      nil
    end

    def int_header(hdrs, name)
      raw = header(hdrs, name)
      return nil if raw.nil? || raw.strip.empty?

      Integer(raw.strip, 10)
    rescue ArgumentError
      nil
    end

    def parse_credits(hdrs)
      cost = int_header(hdrs, "X-Fogless-Credits-Cost")
      rem = int_header(hdrs, "X-Fogless-Credits-Remaining")
      lim = int_header(hdrs, "X-Fogless-Credits-Limit")
      rst = header(hdrs, "X-Fogless-Credits-Reset")
      return nil if cost.nil? && rem.nil? && lim.nil? && rst.nil?

      RpcCredits.new(cost: cost, remaining: rem, limit: lim, reset_at: rst)
    end

    def parse_sync(hdrs)
      state = header(hdrs, "X-Fogless-Sync-State")
      tip = int_header(hdrs, "X-Fogless-Tip-Slot")
      idx = int_header(hdrs, "X-Fogless-Indexed-Slot")
      return nil if state.nil? && tip.nil? && idx.nil?

      est = header(hdrs, "X-Fogless-Sync-Estimated")
      McpSyncMeta.new(
        state: state,
        updated_at: int_header(hdrs, "X-Fogless-Sync-Updated-At"),
        tip_slot: tip,
        indexed_slot: idx,
        lag_slots: int_header(hdrs, "X-Fogless-Lag-Slots"),
        slots_to_sync: int_header(hdrs, "X-Fogless-Slots-To-Sync"),
        estimated: est.nil? ? nil : est.downcase == "true"
      )
    end

    def parse_rate_limit(hdrs)
      lim = int_header(hdrs, "RateLimit-Limit")
      rem = int_header(hdrs, "RateLimit-Remaining")
      tier = header(hdrs, "X-Fogless-Tier")
      retry_s = int_header(hdrs, "Retry-After")
      return nil if lim.nil? && rem.nil? && tier.nil? && retry_s.nil?

      McpRateLimit.new(
        limit: lim,
        remaining: rem,
        reset_sec: int_header(hdrs, "RateLimit-Reset"),
        hour_limit: int_header(hdrs, "X-RateLimit-Limit-Hour"),
        hour_remaining: int_header(hdrs, "X-RateLimit-Remaining-Hour"),
        tier: tier,
        multiplier: int_header(hdrs, "X-Fogless-Multiplier"),
        retry_after_sec: retry_s,
        retry_after_jitter_sec: int_header(hdrs, "X-Fogless-Retry-After-Jitter")
      )
    end
  end
end
