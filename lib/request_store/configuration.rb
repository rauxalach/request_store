module RequestStore
  class Configuration
    attr_accessor :redis_client, :redis_enabled, :redis_prefix, :redis_ttl, :skip_redis_on_error

    def initialize
      @redis_client = nil
      @redis_enabled = false
      @redis_prefix = "request_store"
      @redis_ttl = 604800 # 1 week default TTL (in seconds)
      @skip_redis_on_error = true # Fail gracefully by default
    end

    def redis_enabled?
      @redis_enabled && !@redis_client.nil?
    end
  end

  def self.configuration
    @configuration ||= Configuration.new
  end

  def self.configure
    yield(configuration)
  end

  def self.reset_configuration!
    @configuration = Configuration.new
  end
end
