# frozen_string_literal: true

module Realtime
  # Minimal RFC 6455 frame codec shared by the server's WebSocket
  # connection. Supports single (unfragmented) text/close/ping/pong
  # frames, which is all this app's protocol ever sends -- no external
  # gem required, just stdlib String/Array#pack.
  module WSFrame
    OPCODE_CONTINUATION = 0x0
    OPCODE_TEXT         = 0x1
    OPCODE_BINARY       = 0x2
    OPCODE_CLOSE        = 0x8
    OPCODE_PING         = 0x9
    OPCODE_PONG         = 0xA

    module_function

    # Builds one complete (FIN=1) frame. `mask: true` is required for
    # every client -> server frame per the spec; servers must NOT mask
    # their frames.
    def encode(payload, opcode: OPCODE_TEXT, mask: false)
      payload = payload.to_s.b
      length = payload.bytesize
      mask_bit = mask ? 0x80 : 0x00

      header = +''.b
      header << (0x80 | opcode) # FIN=1, no extensions/fragmentation

      if length <= 125
        header << (mask_bit | length)
      elsif length <= 0xFFFF
        header << (mask_bit | 126)
        header << [length].pack('n')
      else
        header << (mask_bit | 127)
        header << [length].pack('Q>')
      end

      return header + payload unless mask

      mask_key = Random.bytes(4)
      header << mask_key
      header + apply_mask(payload, mask_key)
    end

    def apply_mask(data, mask_key)
      out = data.b.dup
      len = out.bytesize
      i = 0
      while i < len
        out.setbyte(i, out.getbyte(i) ^ mask_key.getbyte(i % 4))
        i += 1
      end
      out
    end

    # Reads exactly one frame from `io`. Returns [opcode, payload_string]
    # or nil once the connection is closed / EOF is reached.
    def read(io)
      byte1 = read_byte(io)
      return nil unless byte1

      byte2 = read_byte(io)
      return nil unless byte2

      opcode = byte1 & 0x0F
      masked = byte2 & 0x80 != 0
      length = byte2 & 0x7F

      length = read_extended_length(io, length)
      return nil if length.nil?

      mask_key = masked ? read_exact(io, 4) : nil
      return nil if masked && mask_key.nil?

      payload = length.positive? ? read_exact(io, length) : ''.b
      return nil if payload.nil?

      payload = apply_mask(payload, mask_key) if masked
      [opcode, payload]
    end

    def read_extended_length(io, length)
      case length
      when 126
        buf = read_exact(io, 2)
        buf && buf.unpack1('n')
      when 127
        buf = read_exact(io, 8)
        buf && buf.unpack1('Q>')
      else
        length
      end
    end

    def read_byte(io)
      buf = read_exact(io, 1)
      buf&.getbyte(0)
    end

    def read_exact(io, n)
      return ''.b if n.zero?

      buf = io.read(n)
      return nil if buf.nil? || buf.bytesize != n

      buf
    end
  end
end
