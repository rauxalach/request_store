module RequestStore
  module RedisStore
    class << self
      # Generate Redis key with namespace prefix
      def redis_key(key)
        "#{RequestStore.configuration.redis_prefix}:#{key}"
      end

      # Read from Redis cache
      def read(key)
        return nil unless RequestStore.configuration.redis_enabled?

        begin
          value = RequestStore.configuration.redis_client.get(redis_key(key))
          deserialize(value)
        rescue => e
          handle_error(e, "reading from Redis")
          nil
        end
      end

      # Write to Redis cache
      def write(key, value)
        return value unless RequestStore.configuration.redis_enabled?

        begin
          serialized = serialize(value)
          r_key = redis_key(key)

          RequestStore.configuration.redis_client.set(r_key, serialized)

          # Set TTL if configured
          if RequestStore.configuration.redis_ttl
            RequestStore.configuration.redis_client.expire(r_key, RequestStore.configuration.redis_ttl)
          end

          value
        rescue => e
          handle_error(e, "writing to Redis")
          value
        end
      end

      # Check if key exists in Redis
      def exist?(key)
        return false unless RequestStore.configuration.redis_enabled?

        begin
          RequestStore.configuration.redis_client.exists(redis_key(key)) > 0
        rescue => e
          handle_error(e, "checking existence in Redis")
          false
        end
      end

      # Delete from Redis cache
      def delete(key)
        return nil unless RequestStore.configuration.redis_enabled?

        begin
          value = read(key)
          RequestStore.configuration.redis_client.del(redis_key(key))
          value
        rescue => e
          handle_error(e, "deleting from Redis")
          nil
        end
      end

      # Clear all Redis data - this clears ALL keys with the prefix
      # Use with caution in production!
      def clear!
        return unless RequestStore.configuration.redis_enabled?

        begin
          # Get all keys with our prefix and delete them
          pattern = "#{RequestStore.configuration.redis_prefix}:*"
          keys = RequestStore.configuration.redis_client.keys(pattern)
          RequestStore.configuration.redis_client.del(*keys) if keys.any?
        rescue => e
          handle_error(e, "clearing Redis cache")
        end
      end

      # Get all keys with the configured prefix
      def keys
        return [] unless RequestStore.configuration.redis_enabled?

        begin
          pattern = "#{RequestStore.configuration.redis_prefix}:*"
          RequestStore.configuration.redis_client.keys(pattern).map do |k|
            k.sub("#{RequestStore.configuration.redis_prefix}:", '')
          end
        rescue => e
          handle_error(e, "getting keys from Redis")
          []
        end
      end

      # Get all data as a hash (can be expensive!)
      def all
        return {} unless RequestStore.configuration.redis_enabled?

        begin
          result = {}
          keys.each do |key|
            result[key] = read(key)
          end
          result
        rescue => e
          handle_error(e, "getting all data from Redis")
          {}
        end
      end

      private

      def serialize(value)
        Marshal.dump(value)
      rescue => _e
        # Fall back to string representation if Marshal fails
        value.to_s
      end

      def deserialize(value)
        return nil if value.nil?
        Marshal.load(value)
      rescue => _e
        # If unmarshal fails, return the raw value
        value
      end

      def handle_error(error, operation)
        if RequestStore.configuration.skip_redis_on_error
          warn "RequestStore Redis error while #{operation}: #{error.message}"
        else
          raise error
        end
      end
    end
  end
end
