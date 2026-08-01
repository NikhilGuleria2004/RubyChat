# frozen_string_literal: true

require 'digest/sha1'
require 'base64'

require_relative 'realtime/raw_connection'

# The single Rack entry point. Matches the client's config/default.json:
#   api_base_url => http://host:4000/api/v1  (handled by Api, a Sinatra app)
#   ws_url       => ws://host:4000/cable      (handled here directly)
#
# The websocket upgrade is implemented with a plain Rack full-hijack (see
# https://github.com/rack/rack/blob/main/SPEC.rdoc) plus a hand-rolled
# RFC 6455 handshake/frame codec (Realtime::WSFrame / RawConnection).
# This avoids any reactor-based gem (Async, Falcon) so the server runs
# unmodified on any Rack server that supports hijacking, including Puma
# on Windows.
class ServerApp
  WS_GUID = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11'

  def call(env)
    if env['PATH_INFO'] == '/cable' && websocket_upgrade?(env)
      handle_websocket(env)
    else
      Api.call(env)
    end
  end

  private

  def websocket_upgrade?(env)
    env['HTTP_UPGRADE'].to_s.downcase == 'websocket' &&
      env['HTTP_CONNECTION'].to_s.downcase.include?('upgrade') &&
      env['HTTP_SEC_WEBSOCKET_KEY']
  end

  def handle_websocket(env)
    unless env['rack.hijack?']
      return [400, { 'content-type' => 'text/plain' }, ['WebSocket upgrade required']]
    end

    socket = hijack_socket(env)
    write_handshake_response(socket, env['HTTP_SEC_WEBSOCKET_KEY'])

    connection = Realtime::RawConnection.new(socket)
    Realtime::WebSocketHandler.new(connection, env).run

    # A response of [-1, {}, []] tells Rack the connection has already
    # been fully handed over and no further response should be written.
    [-1, {}, []]
  rescue StandardError => e
    warn "[websocket] #{e.class}: #{e.message}"
    [-1, {}, []]
  end

  def hijack_socket(env)
    io = env['rack.hijack'].call
    io || env['rack.hijack_io']
  end

  def write_handshake_response(socket, key)
    accept = Base64.strict_encode64(Digest::SHA1.digest(key + WS_GUID))
    response = +"HTTP/1.1 101 Switching Protocols\r\n"
    response << "Upgrade: websocket\r\n"
    response << "Connection: Upgrade\r\n"
    response << "Sec-WebSocket-Accept: #{accept}\r\n"
    response << "\r\n"
    socket.write(response)
    socket.flush if socket.respond_to?(:flush)
  end
end
