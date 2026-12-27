# frozen_string_literal: true

require "base64"
require "digest"
require "json"
require "openssl"

module Fogless
  module Canonical
    module_function

    def serialize(value)
      case value
      when nil then "null"
      when true then "true"
      when false then "false"
      when Numeric then value.to_s
      when String then JSON.generate(value)
      when Array
        "[#{value.map { |v| serialize(v) }.join(",")}]"
      when Hash
        keys = value.keys.map(&:to_s).sort
        pairs = keys.map do |k|
          val = value.key?(k) ? value[k] : value[k.to_sym]
          "#{JSON.generate(k)}:#{serialize(val)}"
        end
        "{#{pairs.join(",")}}"
      else
        JSON.generate(value)
      end
    end

    def sha256_hex(data)
      Digest::SHA256.hexdigest(data)
    end

    def base64url_decode(str)
      pad = "=" * ((4 - str.length % 4) % 4)
      Base64.urlsafe_decode64(str + pad)
    end

    def verify_receipt(receipt, public_key_pem)
      return false unless receipt.is_a?(Hash)

      r = receipt.transform_keys(&:to_s)
      return false unless r["v"] == 1 && r["alg"] == "Ed25519" && r["sig"].is_a?(String) && !r["sig"].empty?

      body = r.reject { |k, _| k == "sig" }
      pub = OpenSSL::PKey.read(public_key_pem)
      sig = base64url_decode(r["sig"])
      pub.verify(nil, sig, serialize(body))
    rescue StandardError
      false
    end

    def verify_tool_result_receipt(result, public_key_pem)
      return false unless result.is_a?(Hash)

      res = result.transform_keys(&:to_s)
      return false if res["isError"] == true

      sc = res["structuredContent"]
      return false unless sc.is_a?(Hash)

      sc_str = sc.transform_keys(&:to_s)
      receipt = sc_str["receipt"]
      return false unless verify_receipt(receipt, public_key_pem)

      clean_sc = sc_str.reject { |k, _| k == "receipt" }
      expected = sha256_hex(serialize({ "content" => res["content"] || [], "structuredContent" => clean_sc }))
      expected == receipt.transform_keys(&:to_s)["resultSha256"]
    end
  end
end
