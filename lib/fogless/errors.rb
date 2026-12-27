# frozen_string_literal: true

module Fogless
  class Error < StandardError
    attr_reader :status, :code, :data

    def initialize(message, status: nil, code: nil, data: nil)
      super(message)
      @status = status
      @code = code
      @data = data
    end
  end

  class AuthError < Error; end

  class TierError < Error
    def required_tier
      data.is_a?(Hash) ? data["requiredTier"] : nil
    end
  end

  class RateLimitError < Error
    attr_reader :retry_after_sec, :retry_after_jitter_sec

    def initialize(message, status: nil, code: nil, data: nil, retry_after_sec: nil, retry_after_jitter_sec: nil)
      super(message, status: status, code: code, data: data)
      @retry_after_sec = retry_after_sec
      @retry_after_jitter_sec = retry_after_jitter_sec
    end
  end

  class MethodNotSupportedError < Error
    def hint
      data.is_a?(Hash) ? data["hint"] : nil
    end

    def not_validator_rpc?
      data.is_a?(Hash) && data["notValidatorRpc"] == true
    end
  end

  class TimeoutError < Error; end
  class RpcError < Error; end

  def self.map_rpc_error(code, message, status: nil, data: nil, retry_after_sec: nil, retry_after_jitter_sec: nil)
    return AuthError.new(message, status: status || 401, code: code, data: data) if code == -32001 || status == 401
    return TierError.new(message, status: status || 403, code: code, data: data) if code == -32004 || status == 403
    if code == -32029 || status == 429
      return RateLimitError.new(
        message,
        status: status || 429,
        code: code,
        data: data,
        retry_after_sec: retry_after_sec,
        retry_after_jitter_sec: retry_after_jitter_sec
      )
    end
    return MethodNotSupportedError.new(message, status: status, code: code, data: data) if code == -32601
    return TimeoutError.new(message, status: status || 504, code: code, data: data) if code == -32054 || status == 504

    RpcError.new(message, status: status, code: code, data: data)
  end
end
