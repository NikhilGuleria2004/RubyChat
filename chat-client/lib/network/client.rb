# frozen_string_literal: true

require_relative 'api'
require_relative 'websocket'

module Network
  # Facade combining the REST API client and the WebSocket connection.
  # Services depend on this single object rather than reaching into
  # Net::HTTP or the socket-level WebSocket client themselves.
  class Client
    attr_reader :api, :socket

    def initialize(config, session)
      @config = config
      @session = session
      @api = Api.new(config, session: session)
      @socket = nil
    end

    def connect_socket!
      @socket = WebSocket.new(
        @config.ws_url,
        token: @session.token,
        reconnect_interval: @config.reconnect_interval
      )
      @socket.connect
      @socket
    end

    def disconnect_socket!
      @socket&.disconnect
      @socket = nil
    end
  end
end
