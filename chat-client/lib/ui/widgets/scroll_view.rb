# frozen_string_literal: true

module UI
  module Widgets
    # Generic scrollable region: holds a list of pre-wrapped lines and
    # knows how to page/scroll through them, auto-following the bottom
    # unless the user has scrolled up.
    class ScrollView
      def initialize
        @lines = []
        @offset = 0
        @follow = true
        @viewport_height = 1
      end

      def lines=(new_lines)
        @lines = new_lines
        @offset = max_offset if @follow
      end

      def scroll_up(amount = 1)
        @offset = (@offset - amount).clamp(0, max_offset)
        @follow = false
      end

      def scroll_down(amount = 1)
        @offset = (@offset + amount).clamp(0, max_offset)
        @follow = (@offset >= max_offset)
      end

      def visible(height)
        @viewport_height = height
        @offset = max_offset if @follow
        @lines[@offset, height] || []
      end

      private

      def max_offset
        [@lines.size - @viewport_height, 0].max
      end
    end
  end
end
