# frozen_string_literal: true

require_relative 'ws_frame'

module Realtime
  # Wraps a Rack-hijacked raw socket as a minimal WebSocket connection.
  # The HTTP Upgrade handshake itself happens in ServerApp before this
  # object is created; from here on it's just RFC 6455 framing over a
  # plain TCP socket -- no reactor, no native extension, so it behaves
  # identically whether the process is running on Linux or Windows.
  #
  # Exposes exactly the interface WebSocketHandler and ConnectionRegistry
  # already call: #read (blocking, returns the next text-frame payload
  # or nil when the peer disconnects), #write, #flush, #close.
  class RawConnection
    def initialize(socket)
      @socket = socket
      @closed = false
    end

    # Blocks until the next text frame arrives. Transparently answers
    # pings with pongs and keeps waiting. Returns nil once the socket
    # closes (or a close frame is received), matching the `while (raw =
    # connection.read)` loop in WebSocketHandler#listen.
    def read
      loop do
        frame = WSFrame.read(@socket)
        return nil unless frame

        opcode, payload = frame
        case opcode
        when WSFrame::OPCODE_TEXT
          return payload
        when WSFrame::OPCODE_CLOSE
          return nil
        when WSFrame::OPCODE_PING
          write_frame(WSFrame.encode(payload, opcode: WSFrame::OPCODE_PONG, mask: false))
        end
      end
    rescue StandardError
      nil
    end

    # Servers must never mask frames sent to the client (RFC 6455 §5.1).
    def write(str)
      write_frame(WSFrame.encode(str, opcode: WSFrame::OPCODE_TEXT, mask: false))
    end

    def flush
      @socket.flush if @socket.respond_to?(:flush)
    rescue StandardError
      nil
    end

    def close
      return if @closed

      @closed = true
      write_frame(WSFrame.encode('', opcode: WSFrame::OPCODE_CLOSE, mask: false))
      @socket.close
    rescue StandardError
      nil
    end

    private

    def write_frame(bytes)
      @socket.write(bytes)
    rescue StandardError
      nil
    end
  end
end
