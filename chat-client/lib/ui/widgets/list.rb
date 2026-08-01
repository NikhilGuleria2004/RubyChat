# frozen_string_literal: true

module UI
  module Widgets
    # A vertically scrolling, keyboard-navigable list. Renders `items`
    # (any objects) via a caller-supplied `label` block, highlighting the
    # currently selected row.
    class List
      attr_reader :selected_index

      def initialize(items: [], &label)
        @items = items
        @label = label || ->(item) { item.to_s }
        @selected_index = 0
        @scroll_offset = 0
      end

      def items=(new_items)
        @items = new_items
        @selected_index = @selected_index.clamp(0, [@items.size - 1, 0].max)
      end

      def selected
        @items[@selected_index]
      end

      def move_up
        return if @items.empty?

        @selected_index = (@selected_index - 1) % @items.size
      end

      def move_down
        return if @items.empty?

        @selected_index = (@selected_index + 1) % @items.size
      end

      # Resets to the first item. Called when a fresh result set is about
      # to replace the current one (e.g. a new search query), so a
      # subsequent Enter reliably targets the top result rather than a
      # selection index left over from the previous query.
      def reset_selection
        @selected_index = 0
        @scroll_offset = 0
      end

      # Draws the list starting at (y, x) within `window`, `height` rows tall.
      def draw(window, y:, x:, width:, height:)
        adjust_scroll(height)
        visible = @items[@scroll_offset, height] || []

        if visible.empty?
          window.setpos(y, x)
          window.addstr('(empty)')
          return
        end

        visible.each_with_index do |item, row|
          idx = @scroll_offset + row
          text = @label.call(item).to_s
          text = text[0, width - 2] if text.length > width - 2
          window.setpos(y + row, x)
          if idx == @selected_index
            window.attron(Curses::A_REVERSE) { window.addstr("> #{text}") }
          else
            window.addstr("  #{text}")
          end
        end
      end

      private

      def adjust_scroll(height)
        return if @items.empty?

        @scroll_offset = @selected_index if @selected_index < @scroll_offset
        @scroll_offset = @selected_index - height + 1 if @selected_index >= @scroll_offset + height
        @scroll_offset = @scroll_offset.clamp(0, [@items.size - height, 0].max)
      end
    end
  end
end
