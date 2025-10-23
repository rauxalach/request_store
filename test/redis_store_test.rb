require 'minitest/autorun'
require 'request_store'
require 'mock_redis'

class RedisStoreTest < Minitest::Test
  def setup
    RequestStore.clear!
    @mock_redis = MockRedis.new
    RequestStore.configure do |config|
      config.redis_client = @mock_redis
      config.redis_enabled = true
      config.redis_prefix = "test_rs"
      config.redis_ttl = 604800 # 1 week
    end
  end

  def teardown
    RequestStore.reset_configuration!
    RequestStore.clear!
  end

  def test_write_stores_in_redis
    RequestStore.write(:foo, "bar")

    # Verify it's in thread-local store
    assert_equal "bar", RequestStore.store[:foo]

    # Verify it's in Redis with proper key
    redis_key = RequestStore::RedisStore.redis_key(:foo)
    assert_equal "test_rs:foo", redis_key
    assert_equal "bar", Marshal.load(@mock_redis.get(redis_key))
  end

  def test_read_from_redis_when_not_in_thread_local
    # Write directly to Redis, bypassing thread-local store
    redis_key = RequestStore::RedisStore.redis_key(:foo)
    @mock_redis.set(redis_key, Marshal.dump("bar"))

    # Clear thread-local store
    RequestStore.store.clear

    # Read should fetch from Redis and cache locally
    assert_equal "bar", RequestStore.read(:foo)
    assert_equal "bar", RequestStore.store[:foo]
  end

  def test_read_from_thread_local_first
    # Set in both thread-local and Redis with different values
    RequestStore.store[:foo] = "thread_local_value"
    redis_key = RequestStore::RedisStore.redis_key(:foo)
    @mock_redis.set(redis_key, Marshal.dump("redis_value"))

    # Should return thread-local value (faster)
    assert_equal "thread_local_value", RequestStore.read(:foo)
  end

  def test_exist_checks_redis
    RequestStore.write(:foo, "bar")
    assert RequestStore.exist?(:foo)

    # Clear thread-local but not Redis
    RequestStore.store.clear

    # Should still exist in Redis
    assert RequestStore.exist?(:foo)
  end

  def test_delete_removes_from_redis
    RequestStore.write(:foo, "bar")
    redis_key = RequestStore::RedisStore.redis_key(:foo)

    assert_equal 1, @mock_redis.exists(redis_key)

    RequestStore.delete(:foo)

    assert_equal 0, @mock_redis.exists(redis_key)
  end

  def test_clear_removes_all_from_redis
    RequestStore.write(:foo, "bar")
    RequestStore.write(:baz, "qux")

    # Verify both keys exist
    assert_equal 1, @mock_redis.exists("test_rs:foo")
    assert_equal 1, @mock_redis.exists("test_rs:baz")

    RequestStore.clear!

    # Both should be deleted
    assert_equal 0, @mock_redis.exists("test_rs:foo")
    assert_equal 0, @mock_redis.exists("test_rs:baz")
  end

  def test_fetch_with_redis
    value = RequestStore.fetch(:computed) { "expensive_result" }

    assert_equal "expensive_result", value

    # Clear thread-local
    RequestStore.store.clear

    # Should fetch from Redis without calling block
    called = false
    value = RequestStore.fetch(:computed) { called = true; "should_not_use" }

    assert_equal "expensive_result", value
    refute called
  end

  def test_bracket_accessor_uses_redis
    RequestStore[:foo] = "bar"

    # Verify in Redis
    redis_key = RequestStore::RedisStore.redis_key(:foo)
    assert_equal 1, @mock_redis.exists(redis_key)

    # Clear thread-local
    RequestStore.store.clear

    # Bracket read should fetch from Redis
    assert_equal "bar", RequestStore[:foo]
  end

  def test_redis_ttl_is_set
    RequestStore.write(:foo, "bar")

    redis_key = RequestStore::RedisStore.redis_key(:foo)
    ttl = @mock_redis.ttl(redis_key)

    assert ttl > 0
    assert ttl <= 604800 # 1 week
  end

  def test_works_without_redis
    RequestStore.configure do |config|
      config.redis_enabled = false
    end

    RequestStore.write(:foo, "bar")
    assert_equal "bar", RequestStore.read(:foo)

    # Redis should be empty
    redis_key = RequestStore::RedisStore.redis_key(:foo)
    assert_equal 0, @mock_redis.exists(redis_key)
  end

  def test_handles_complex_objects
    complex_obj = { nested: { data: [1, 2, 3] }, string: "test" }
    RequestStore.write(:complex, complex_obj)

    # Clear thread-local
    RequestStore.store.clear

    # Should deserialize correctly from Redis
    retrieved = RequestStore.read(:complex)
    assert_equal complex_obj, retrieved
  end

  def test_graceful_error_handling
    # Create a mock redis that raises error on set
    bad_redis = MockRedis.new
    def bad_redis.set(*args)
      raise Redis::BaseError.new("Connection failed")
    end

    RequestStore.configure do |config|
      config.redis_client = bad_redis
      config.redis_enabled = true
      config.skip_redis_on_error = true
    end

    # Should not raise, just warn
    assert_output(nil, /Redis error/) do
      RequestStore.write(:foo, "bar")
    end

    # Should still be in thread-local store
    assert_equal "bar", RequestStore.store[:foo]
  end

  def test_configuration
    assert_equal @mock_redis, RequestStore.configuration.redis_client
    assert RequestStore.configuration.redis_enabled?
    assert_equal "test_rs", RequestStore.configuration.redis_prefix
    assert_equal 604800, RequestStore.configuration.redis_ttl
  end

  def test_reset_configuration
    RequestStore.reset_configuration!

    refute RequestStore.configuration.redis_enabled?
    assert_nil RequestStore.configuration.redis_client
  end
end
