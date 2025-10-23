require "request_store/version"
require "request_store/configuration"
require "request_store/redis_store"
require "request_store/middleware"
require "request_store/railtie" if defined?(Rails::Railtie)

module RequestStore
  def self.store
    Thread.current[:request_store] ||= {}
  end

  def self.store=(store)
    Thread.current[:request_store] = store
  end

  def self.clear!
    RedisStore.clear! if configuration.redis_enabled?
    Thread.current[:request_store] = {}
  end

  def self.begin!
    Thread.current[:request_store_active] = true
  end

  def self.end!
    Thread.current[:request_store_active] = false
  end

  def self.active?
    Thread.current[:request_store_active] || false
  end

  def self.read(key)
    # Check thread-local store first
    return store[key] if store.key?(key)

    # Fall back to Redis if enabled
    if configuration.redis_enabled?
      value = RedisStore.read(key)
      store[key] = value if value # Cache in thread-local store
      return value
    end

    store[key]
  end

  def self.[](key)
    read(key)
  end

  def self.write(key, value)
    store[key] = value
    RedisStore.write(key, value) if configuration.redis_enabled?
    value
  end

  def self.[]=(key, value)
    write(key, value)
  end

  def self.exist?(key)
    return true if store.key?(key)
    configuration.redis_enabled? && RedisStore.exist?(key)
  end

  def self.fetch(key)
    if exist?(key)
      read(key)
    else
      value = yield
      write(key, value)
      value
    end
  end

  def self.delete(key, &block)
    RedisStore.delete(key) if configuration.redis_enabled?
    store.delete(key, &block)
  end
end
