# frozen_string_literal: true

require 'json'
require 'rack/utils'

module Realtime
  # Owns one websocket connection end-to-end: authenticates it against the
  # session token in the query string, registers it for live delivery,
  # dispatches inbound JSON frames to the right service, and cleans up
  # (including leaving any stranger pairing) when the socket closes.
  #
  # Wire protocol (client -> server), matching Network::WebSocket / the
  # *_service classes in the client:
  #   { "type" => "message", "to" => contact_id, "body" => "..." }
  #   { "type" => "stranger.find" }
  #   { "type" => "stranger.next" }
  #   { "type" => "stranger.leave" }
  #   { "type" => "stranger.message", "body" => "..." }
  class WebSocketHandler
    def initialize(connection, env)
      @connection = connection
      @env = env
      @user = nil
    end

    def run
      @user = authenticate
      return @connection.close unless @user

      AppState.registry.add(@user.id, @connection)
      listen
    rescue StandardError => e
      warn "[websocket] #{e.class}: #{e.message}"
    ensure
      cleanup
    end

    private

    def authenticate
      Services::AuthService.authenticate(token_from_query)
    end

    def token_from_query
      Rack::Utils.parse_nested_query(@env['QUERY_STRING'])['token']
    end

    def listen
      while (raw = @connection.read)
        dispatch(raw)
      end
    end

    def dispatch(raw)
      handle(JSON.parse(raw.to_str))
    rescue JSON::ParserError
      nil # ignore malformed frames rather than dropping the connection
    end

    def handle(payload)
      case payload['type']
      when 'message' then handle_message(payload)
      when 'stranger.find', 'stranger.next' then AppState.matchmaker.find(@user.id)
      when 'stranger.leave' then AppState.matchmaker.leave(@user.id)
      when 'stranger.message' then AppState.matchmaker.message(@user.id, payload['body'])
      end
    end

    def handle_message(payload)
      AppState.messaging.deliver(@user, payload['to'], payload['body'])
    rescue Errors::ApiError
      nil # bad recipient / empty body -- silently drop, client keeps typing
    end

    def cleanup
      return unless @user

      AppState.matchmaker.leave(@user.id)
      AppState.registry.remove(@user.id, @connection)
    end
  end
end
