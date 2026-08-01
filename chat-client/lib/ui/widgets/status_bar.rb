# frozen_string_literal: true

module UI
  module Widgets
    # A single-line status/hint bar, typically pinned to the bottom of
    # the terminal, e.g. "↑↓ Navigate  Enter Select  Esc Back  q Quit".
    class StatusBar
      def initialize(text = '')
        @text = text
      end

      def text=(value)
        @text = value
      end

      def draw(window, row:, width:)
        window.setpos(row, 0)
        window.attron(Curses::A_REVERSE) do
          padded = @text.ljust(width)[0, width]
          window.addstr(padded)
        end
      end
    end
  end
end
