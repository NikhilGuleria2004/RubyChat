# frozen_string_literal: true

require 'socket'
require 'openssl'
require 'securerandom'
require 'digest/sha1'
require 'base64'
require 'uri'
require 'json'
require 'thread'

require_relative 'ws_frame'

module Network
  # Manages a single websocket connection on a dedicated background
  # thread using plain blocking sockets (TCPSocket / OpenSSL::SSL::SSLSocket)
  # -- no reactor gem, no native extensions, so this runs identically on
  # Windows and Unix. All inbound events are pushed onto a thread-safe
  # Queue so the (blocking) terminal UI thread can poll it without ever
  # blocking on network IO.
  class WebSocket
    STATES = %i[disconnected connecting connected error].freeze
    WS_GUID = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11'
    CLOSE_SIGNAL = { __control__: :close }.freeze

    attr_reader :state

    def initialize(url, token: nil, reconnect_interval: 3)
      @url = url
      @token = token
      @reconnect_interval = reconnect_interval
      @inbox = Queue.new
      @outbox = Queue.new
      @state = :disconnected
      @thread = nil
      @socket = nil
    end

    # Non-blocking: call from the UI loop each tick to drain new events.
    # Returns an array of event hashes, e.g. { type: :message, payload: {...} }
    def poll
      events = []
      events << @inbox.pop until @inbox.empty?
      events
    end

    def send_json(hash)
      @outbox << hash
    end

    def connect
      return if @thread&.alive?

      @state = :connecting
      @thread = Thread.new { run }
    end

    def disconnect
      @outbox << CLOSE_SIGNAL
      @thread&.join(2)
      @state = :disconnected
    end

    private

    def run
      socket = open_socket
      @socket = socket
      perform_handshake(socket)

      @state = :connected
      @inbox << { type: :connected }

      writer = Thread.new { pump_outbox(socket) }
      pump_inbox(socket)
      writer.join(1)
    rescue StandardError => e
      @state = :error
      @inbox << { type: :error, message: e.message }
    ensure
      close_socket(socket)
      @state = :disconnected
      @inbox << { type: :disconnected }
    end

    def open_socket
      uri = URI.parse(auth_url)
      default_port = uri.scheme == 'wss' ? 443 : 80
      tcp = TCPSocket.new(uri.host, uri.port || default_port)

      return tcp unless uri.scheme == 'wss'

      context = OpenSSL::SSL::SSLContext.new
      ssl = OpenSSL::SSL::SSLSocket.new(tcp, context)
      ssl.hostname = uri.host if ssl.respond_to?(:hostname=)
      ssl.sync_close = true
      ssl.connect
      ssl
    end

    def perform_handshake(socket)
      uri = URI.parse(auth_url)
      key = SecureRandom.base64(16)

      socket.write(handshake_request(uri, key))
      socket.flush if socket.respond_to?(:flush)

      status_line = socket.gets("\r\n")
      raise 'No response from server.' unless status_line
      raise "WebSocket handshake failed: #{status_line.strip}" unless status_line.include?(' 101')

      headers = read_headers(socket)
      expected_accept = Base64.strict_encode64(Digest::SHA1.digest(key + WS_GUID))
      return if headers['sec-websocket-accept'] == expected_accept

      raise 'WebSocket handshake failed (Sec-WebSocket-Accept mismatch).'
    end

    def handshake_request(uri, key)
      path = uri.path.to_s.empty? ? '/' : uri.path
      path = "#{path}?#{uri.query}" if uri.query

      request = +"GET #{path} HTTP/1.1\r\n"
      request << "Host: #{host_header(uri)}\r\n"
      request << "Upgrade: websocket\r\n"
      request << "Connection: Upgrade\r\n"
      request << "Sec-WebSocket-Key: #{key}\r\n"
      request << "Sec-WebSocket-Version: 13\r\n"
      request << "\r\n"
      request
    end

    def host_header(uri)
      uri.port ? "#{uri.host}:#{uri.port}" : uri.host
    end

    def read_headers(socket)
      headers = {}
      loop do
        line = socket.gets("\r\n")
        break if line.nil? || line == "\r\n"

        name, value = line.split(':', 2)
        headers[name.strip.downcase] = value.strip if name && value
      end
      headers
    end

    def pump_outbox(socket)
      loop do
        msg = @outbox.pop
        break if msg == CLOSE_SIGNAL

        socket.write(WSFrame.encode(JSON.generate(msg), mask: true))
      end
      socket.write(WSFrame.encode('', opcode: WSFrame::OPCODE_CLOSE, mask: true))
    rescue StandardError
      nil
    ensure
      close_socket(socket)
    end

    def pump_inbox(socket)
      loop do
        frame = WSFrame.read(socket)
        break unless frame

        opcode, payload = frame
        case opcode
        when WSFrame::OPCODE_TEXT
          handle_text_frame(payload)
        when WSFrame::OPCODE_CLOSE
          break
        when WSFrame::OPCODE_PING
          safe_write(socket, WSFrame.encode(payload, opcode: WSFrame::OPCODE_PONG, mask: true))
        end
      end
    rescue StandardError
      nil
    end

    def handle_text_frame(payload)
      @inbox << { type: :message, payload: JSON.parse(payload) }
    rescue JSON::ParserError
      # Ignore malformed frames rather than crashing the connection.
    end

    def safe_write(socket, bytes)
      socket.write(bytes)
    rescue StandardError
      nil
    end

    def close_socket(socket)
      socket&.close
    rescue StandardError
      nil
    end

    def auth_url
      return @url if @token.nil?

      separator = @url.include?('?') ? '&' : '?'
      "#{@url}#{separator}token=#{@token}"
    end
  end
end
