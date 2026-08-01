# frozen_string_literal: true

require 'json'
require 'set'
require 'thread'

module Realtime
  # Tracks which users currently have an open websocket connection (a user
  # may have more than one, e.g. multiple terminals) and delivers JSON
  # payloads to them. This is the only place that knows about live
  # sockets; services and the API never touch a connection directly.
  class ConnectionRegistry
    def initialize
      @mutex = Mutex.new
      @connections = Hash.new { |h, k| h[k] = Set.new }
    end

    def add(user_id, connection)
      @mutex.synchronize { @connections[user_id] << connection }
    end

    def remove(user_id, connection)
      @mutex.synchronize do
        @connections[user_id]&.delete(connection)
        @connections.delete(user_id) if @connections[user_id]&.empty?
      end
    end

    def online?(user_id)
      @mutex.synchronize { @connections.key?(user_id) && !@connections[user_id].empty? }
    end

    # Sends payload to every live connection for user_id. Silently a
    # no-op if the user isn't currently connected (they'll just fetch the
    # message via REST history the next time they open the conversation).
    def send_to(user_id, payload)
      return unless user_id

      conns = @mutex.synchronize { @connections[user_id].dup }
      conns.each { |connection| safe_write(connection, payload) }
    end

    private

    def safe_write(connection, payload)
      connection.write(JSON.generate(payload))
      connection.flush
    rescue StandardError
      nil
    end
  end
end
