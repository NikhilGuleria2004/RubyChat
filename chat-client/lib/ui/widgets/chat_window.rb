# frozen_string_literal: true

require_relative 'scroll_view'

module UI
  module Widgets
    # Renders a Models::Conversation as a scrollable, auto-scrolling
    # transcript with sender labels, timestamps and word-wrapped bodies.
    class ChatWindow
      def initialize
        @scroll = ScrollView.new
        @width = 40
      end

      def update(conversation, my_username, width)
        @width = width
        @scroll.lines = build_lines(conversation, my_username)
      end

      def scroll_up(n = 1) = @scroll.scroll_up(n)
      def scroll_down(n = 1) = @scroll.scroll_down(n)

      def draw(window, y:, x:, width:, height:)
        @scroll.visible(height).each_with_index do |line, row|
          window.setpos(y + row, x)
          window.addstr(line[0, width])
        end
      end

      private

      def build_lines(conversation, my_username)
        lines = []
        conversation.each_message do |msg|
          mine = msg.mine?(my_username)
          label = "#{mine ? 'You' : msg.sender} · #{msg.timestamp}#{msg.pending ? ' (sending...)' : ''}"
          lines << label
          lines.concat(wrap(msg.body, @width).map { |l| "  #{l}" })
          lines << ''
        end
        lines
      end

      def wrap(text, width)
        return [''] if text.nil? || text.empty?

        words = text.split
        lines = []
        current = +''
        words.each do |word|
          candidate = current.empty? ? word : "#{current} #{word}"
          if candidate.length > width
            lines << current unless current.empty?
            current = word
          else
            current = candidate
          end
        end
        lines << current unless current.empty?
        lines
      end
    end
  end
end
