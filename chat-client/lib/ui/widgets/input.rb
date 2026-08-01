# frozen_string_literal: true

module UI
  module Widgets
    # A single-line text input field. Supports basic editing (backspace,
    # printable characters) and optional masking for password fields.
    class Input
      attr_reader :value

      def initialize(placeholder: '', masked: false, max_length: 256)
        @value = +''
        @placeholder = placeholder
        @masked = masked
        @max_length = max_length
        @cursor = 0
      end

      def clear
        @value = +''
        @cursor = 0
      end

      # Returns true if the key was consumed by the input. Accepts either
      # a normalized Integer keycode (the App normalizes all curses input
      # to Integer before dispatch) or a raw single-character String
      # (used internally, e.g. by ChatScreen#edit_last_message to replay
      # a previous message into the field character by character).
      def handle_key(key)
        case key
        when 127, 8, Curses::KEY_BACKSPACE
          backspace
        when Curses::KEY_LEFT
          @cursor = [@cursor - 1, 0].max
        when Curses::KEY_RIGHT
          @cursor = [@cursor + 1, @value.length].min
        when Integer
          return false unless key.between?(32, 126)

          insert(key.chr)
        when String
          return false unless key.length == 1 && key.match?(/[[:print:]]/)

          insert(key)
        else
          return false
        end
        true
      end

      def draw(window, y:, x:, width:, focused: true)
        window.setpos(y, x)
        if @value.empty?
          window.attron(Curses::A_DIM) { window.addstr(@placeholder[0, width].to_s) }
        else
          text = rendered_value
          text = text[0, width] if text.length > width
          window.addstr(text)
        end
        window.setpos(y, x + @cursor) if focused
      end

      private

      def rendered_value
        @masked ? '*' * @value.length : @value
      end

      def insert(char)
        return if @value.length >= @max_length

        @value = @value[0, @cursor] + char + @value[@cursor..]
        @cursor += 1
      end

      def backspace
        return if @cursor.zero?

        @value = @value[0, @cursor - 1] + @value[@cursor..]
        @cursor -= 1
      end
    end
  end
end
