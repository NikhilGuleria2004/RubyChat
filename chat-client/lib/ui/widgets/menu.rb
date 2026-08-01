# frozen_string_literal: true

require_relative 'list'

module UI
  module Widgets
    # A titled, bordered menu box built on top of List. Used for the
    # home screen and any other simple option-picking screen.
    class Menu
      def initialize(title:, options:)
        @title = title
        @options = options
        @list = List.new(items: options) { |opt| opt }
      end

      def move_up = @list.move_up
      def move_down = @list.move_down
      def selected = @list.selected
      def selected_index = @list.selected_index

      def draw(window, y:, x:, width:)
        height = @options.size + 4
        draw_border(window, y, x, width, height)

        window.setpos(y + 1, x + 2)
        window.attron(Curses::A_BOLD) { window.addstr(@title) }

        @list.draw(window, y: y + 3, x: x + 2, width: width - 4, height: @options.size)
      end

      private

      def draw_border(window, y, x, width, height)
        window.setpos(y, x)
        window.addstr("╔#{'═' * (width - 2)}╗")
        (1..height - 2).each do |row|
          window.setpos(y + row, x)
          window.addstr('║')
          window.setpos(y + row, x + width - 1)
          window.addstr('║')
        end
        window.setpos(y + 2, x)
        window.addstr("╠#{'═' * (width - 2)}╣")
        window.setpos(y + height - 1, x)
        window.addstr("╚#{'═' * (width - 2)}╝")
      end
    end
  end
end
