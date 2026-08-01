# frozen_string_literal: true

module UI
  # A modal message box drawn centered over whatever screen is active.
  # Screens hold an optional `@popup` and, when present, render it last
  # and route keypresses to it first (any key dismisses it by default).
  class Popup
    KINDS = { info: Curses::A_NORMAL, error: Curses::A_BOLD, success: Curses::A_BOLD }.freeze

    attr_reader :message, :kind

    def initialize(message, kind: :info, dismissible: true)
      @message = message
      @kind = kind
      @dismissible = dismissible
    end

    def dismissible? = @dismissible

    def draw(window, screen_width:, screen_height:)
      lines = wrap(@message, 40)
      width = [lines.map(&:length).max.to_i + 4, 24].max
      height = lines.size + 4
      y = [(screen_height - height) / 2, 0].max
      x = [(screen_width - width) / 2, 0].max

      draw_box(window, y, x, width, height)
      lines.each_with_index do |line, i|
        window.setpos(y + 2 + i, x + 2)
        window.attron(KINDS[@kind] || Curses::A_NORMAL) { window.addstr(line) }
      end

      window.setpos(y + height - 2, x + 2)
      window.attron(Curses::A_DIM) { window.addstr('Press any key to dismiss') } if @dismissible
    end

    private

    def draw_box(window, y, x, width, height)
      window.setpos(y, x)
      window.addstr("┌#{'─' * (width - 2)}┐")
      (1..height - 2).each do |row|
        window.setpos(y + row, x)
        window.addstr('│')
        window.setpos(y + row, x + width - 1)
        window.addstr('│')
      end
      window.setpos(y + height - 1, x)
      window.addstr("└#{'─' * (width - 2)}┘")
    end

    def wrap(text, width)
      words = text.to_s.split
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
