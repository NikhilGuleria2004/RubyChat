# frozen_string_literal: true

require 'io/console'
require 'io/wait'
require 'fiddle'

# A drop-in replacement for the parts of the `curses` gem this app uses,
# implemented entirely in portable Ruby (stdlib io/console + io/wait plus
# hand-written ANSI escape sequences) so the client runs unmodified on
# Windows, Linux, and macOS with no native ncurses dependency.
#
# It intentionally mimics the tiny slice of the real Curses API the rest
# of the codebase calls: Curses.init_screen/close_screen/clear/refresh/
# getch/curs_set/noecho/raw/start_color/has_colors?/timeout=/stdscr, plus
# a Window with #setpos/#addstr/#attron/#attroff/#maxx/#maxy/#keypad/
# #nodelay=. Screens and widgets elsewhere in the app are completely
# unaware this isn't the real gem.
#
# Notable fixes in this rewrite:
#   - Windows console arrow keys (0xE0 / 0x00 extended-key prefix) are
#     recognized and mapped to KEY_UP/KEY_DOWN/KEY_LEFT/KEY_RIGHT/etc.,
#     so list/menu navigation works on Windows.
#   - Escape sequences are parsed by draining consecutive bytes with a
#     single short timeout for the byte after ESC, eliminating the
#     per-byte wait raciness that dropped or leaked arrow keys.
#   - The renderer stores cells as Integer codepoints + Integer attribute
#     masks in shared rows, removing the GC stall from allocating
#     ~10k Array objects per frame.
#   - Multi-byte UTF-8 input is forwarded as a complete character String
#     instead of just its first byte.
#   - NO background reader thread: getch reads directly from $stdin
#     using IO#wait_readable for timeout, which works on Windows via
#     WaitForSingleObject (unlike select() which is socket-only there).
#     This eliminates all thread-safety and shutdown-ordering bugs.
#   - On Windows, ENABLE_VIRTUAL_TERMINAL_INPUT is enabled via the
#     Console API (Fiddle) after raw! -- without it the console swallows
#     arrow/function keys entirely (text like 'q' still works), which is
#     why navigation appeared dead.
module Curses
  # -- Attribute bitmask (subset of what the app actually uses) --------
  A_NORMAL    = 0
  A_BOLD      = 1 << 0
  A_UNDERLINE = 1 << 1
  A_DIM       = 1 << 2
  A_REVERSE   = 1 << 3

  # -- Special key codes (arbitrary but unique sentinel integers,
  # chosen well above the printable ASCII / control-character range so
  # they can never collide with a real character code) -----------------
  KEY_UP        = 1_000
  KEY_DOWN      = 1_001
  KEY_LEFT      = 1_002
  KEY_RIGHT     = 1_003
  KEY_ENTER     = 1_004
  KEY_BACKSPACE = 1_005
  KEY_BTAB      = 1_006
  KEY_PPAGE     = 1_007
  KEY_NPAGE     = 1_008
  KEY_HOME      = 1_009
  KEY_END       = 1_010

  ESC = 27

  # How long `getch` waits for the byte that follows a lone ESC before
  # concluding the ESC is a standalone "Escape" keypress. The first
  # following byte of a real ANSI/VT sequence arrives within microseconds,
  # so 20ms is generous.
  ESC_LEAD_TIMEOUT = 0.02

  # Codepoint used to clear a cell.
  SPACE_CP = 32

  # Windows consoles deliver arrow/function keys differently from Unix
  # ttys: instead of an ANSI escape sequence, io/console's raw mode
  # returns a prefix byte (0xE0, or 0x00 for some keys) followed by a
  # virtual-key scan code. Map the ones this app uses.
  WINDOWS_EXTENDED_KEYS = {
    0x48 => KEY_UP,      # Up arrow
    0x50 => KEY_DOWN,    # Down arrow
    0x4B => KEY_LEFT,    # Left arrow
    0x4D => KEY_RIGHT,   # Right arrow
    0x49 => KEY_PPAGE,   # Page Up
    0x51 => KEY_NPAGE,   # Page Down
    0x47 => KEY_HOME,    # Home
    0x4F => KEY_END      # End
  }.freeze

  class << self
    def init_screen
      @rows = 24
      @cols = 80
      @timeout_ms = 100
      @started = true
      @escape_buf = [] # buffer for multi-byte escape sequence accumulator
      sync_size!
      enter_raw_mode
      enter_alt_screen
      stdscr.reset_buffers!
      self
    end

    def close_screen
      return unless @started

      exit_alt_screen
      restore_terminal_mode
      @started = false
    rescue StandardError
      nil
    end

    def start_color = true
    def has_colors? = false # rubocop:disable Naming/PredicateMethod
    def curs_set(visible)
      write(visible.to_i.positive? ? "\e[?25h" : "\e[?25l")
    end

    # NOTE: on Windows, IO#noecho! / IO#raw! / IO#cooked! each OVERWRITE
    # the entire console-mode DWORD, wiping any flags set beforehand.
    # App#setup_curses calls init_screen -> noecho -> raw in sequence, so
    # the VT-input mode applied inside init_screen/enter_raw_mode would
    # be clobbered by the subsequent noecho!/raw! calls. Every public
    # method that touches the terminal mode must therefore re-assert the
    # Windows VT-input flags afterwards.
    def noecho
      $stdin.noecho! if $stdin.tty?
      set_windows_vt_input_mode
      true
    rescue StandardError
      true
    end

    def raw
      $stdin.raw! if $stdin.tty?
      set_windows_vt_input_mode
      true
    rescue StandardError
      true
    end

    def timeout=(ms)
      @timeout_ms = ms
    end

    def stdscr = @stdscr ||= Window.new
    def rows = @rows ||= 24
    def cols = @cols ||= 80

    def clear
      sync_size!
      stdscr.clear_back_buffer
    end

    def refresh = stdscr.flush!

    # Blocking-with-timeout single key read. Returns an Integer keycode
    # (printable ASCII chars are their byte value, exactly like the real
    # curses gem after App#normalize_key), one of the KEY_* constants
    # above, a multi-byte character String for non-ASCII input, or nil
    # if no input arrived within `timeout=`.
    #
    # Reads directly from $stdin using IO#wait_readable for timeout.
    # On Windows, wait_readable uses WaitForSingleObject on the console
    # handle, which works correctly (unlike select() which is a
    # socket-only API there). This avoids the complexity and
    # thread-safety bugs of a background reader thread.
    #
    # A lone ESC byte is ambiguous: it can be a real "Escape" keypress
    # or the lead byte of an ANSI/VT escape sequence. We resolve it by
    # giving the *first* following byte a short timeout and then draining
    # the rest of the sequence non-blocking, eliminating the per-byte
    # timeout raciness that used to drop or leak arrow keys.
    def getch
      return nil unless @started

      byte = read_byte_with_timeout(@timeout_ms / 1000.0)
      return nil if byte.nil?

      case byte
      when ESC then read_escape_sequence
      when 0xE0, 0x00 then read_windows_extended_key
      else
        if utf8_lead?(byte)
          read_utf8_char(byte)
        else
          byte
        end
      end
    rescue StandardError
      nil
    end

    # -- internal ---------------------------------------------------

    def write(str)
      $stdout.write(str)
      $stdout.flush
    end

    private

    # Reads a single byte from $stdin, waiting up to `timeout` seconds.
    # Returns nil if the timeout elapses before any byte arrives.
    # Uses IO#wait_readable which on Windows uses WaitForSingleObject
    # (correct for console handles) rather than select() (socket-only).
    def read_byte_with_timeout(timeout)
      return nil unless $stdin.wait_readable(timeout)

      $stdin.getbyte
    end

    def sync_size!
      rows, cols = $stdout.winsize
      @rows, @cols = [rows.to_i, 1].max, [cols.to_i, 1].max
    rescue StandardError
      @rows ||= 24
      @cols ||= 80
    end

    def enter_alt_screen = write("\e[?1049h\e[2J\e[H")
    def exit_alt_screen = write("\e[?25h\e[?1049l")

    # Puts stdin in raw mode so each keypress is a byte immediately, and
    # on Windows re-applies the VT-input console modes that raw! wipes
    # out. Without ENABLE_VIRTUAL_TERMINAL_INPUT (0x200) the Windows
    # console swallows arrow/function keys entirely (plain text like 'q'
    # still works), which is what made navigation appear dead.
    def enter_raw_mode
      $stdin.noecho! if $stdin.tty?
      $stdin.raw! if $stdin.tty?
      set_windows_vt_input_mode
    rescue StandardError
      nil
    end

    # Lazily loads just the two Win32 Console API calls we need. Returns
    # nil on non-Windows / error so the client still works on Unix or in
    # a legacy console (where the 0xE0/0x00 prefix fallback applies).
    def windows_console_api
      return @windows_console_api if defined?(@windows_console_api)

      @windows_console_api = begin
        unless Gem.win_platform?
          nil
        else
          kernel32 = Fiddle.dlopen('kernel32')
          [
            Fiddle::Function.new(kernel32['GetStdHandle'], [Fiddle::TYPE_INT], Fiddle::TYPE_VOIDP),
            Fiddle::Function.new(kernel32['SetConsoleMode'], [Fiddle::TYPE_VOIDP, Fiddle::TYPE_LONG], Fiddle::TYPE_INT)
          ]
        end
      rescue StandardError
        nil
      end
    end

    # Enables the winpty/ConPTY standard console input modes on the
    # stdin handle. raw! zeroes the mode; this re-applies:
    #   0x200 ENABLE_VIRTUAL_TERMINAL_INPUT -- arrows/Esc arrive as
    #          ANSI/VT sequences (e.g. "\e[A" for Up), parsed below
    #   0x008 ENABLE_WINDOW_INPUT           -- resize notifications
    #   0x080 ENABLE_EXTENDED_FLAGS         -- required by ConPTY
    # This exact combo (0x288) was verified on the user's Windows
    # Terminal: Up/Down/Esc then deliver 1B 5B 41 / 1B 5B 42 / 1B.
    def set_windows_vt_input_mode
      api = windows_console_api
      return unless api

      get_handle, set_mode = api
      handle = get_handle.call(-10) # STD_INPUT_HANDLE
      return if handle.nil? || handle.null?

      ok = set_mode.call(handle, 0x288)
      unless ok.to_i == 1
        warn "[curses_compat] SetConsoleMode(0x288) -> #{ok.inspect} (arrows may not work)"
      end
    rescue StandardError => e
      warn "[curses_compat] set_windows_vt_input_mode: #{e.class}: #{e.message}"
    end

    def restore_terminal_mode
      $stdin.cooked! if $stdin.tty?
      $stdin.echo! if $stdin.tty?
    rescue StandardError
      nil
    end

    # Non-blocking read of a single byte from $stdin (returns nil if
    # none available immediately). Used to drain the tail of an escape
    # sequence whose first byte has already been read.
    def read_byte_nonblock
      $stdin.getbyte if $stdin.wait_readable(0)
    rescue StandardError
      nil
    end

    def utf8_lead?(byte)
      byte.between?(0xC2, 0xF7)
    end

    # Reads the continuation bytes of a UTF-8 character whose first byte
    # is `lead` and returns the complete character as a String.
    def read_utf8_char(lead)
      total = if lead.between?(0xC2, 0xDF) then 2
              elsif lead.between?(0xE0, 0xEF) then 3
              else 4
              end
      bytes = [lead]
      (total - 1).times do
        # Continuation bytes arrive back-to-back with the lead byte (the
        # terminal buffers the whole character), but give each one a
        # short blocking window rather than a non-blocking peek -- a
        # non-blocking read can race the bytes' arrival and truncate the
        # character.
        continuation = read_byte_with_timeout(0.05)
        break if continuation.nil?

        bytes << continuation
      end
      bytes.pack('C*').force_encoding(Encoding::UTF_8)
    end

    # Windows sends extended keys as a prefix byte (0xE0 / 0x00) followed
    # by a virtual-key scan code. The pair arrives back-to-back; a short
    # blocking read is safe here.
    def read_windows_extended_key
      scan = read_byte_with_timeout(0.1)
      return ESC if scan.nil?

      WINDOWS_EXTENDED_KEYS.fetch(scan, ESC)
    end

    # Reads the remainder of an ANSI/VT escape sequence following a lone
    # ESC byte. If nothing arrives within the short lead window, the ESC
    # was a standalone keypress. A genuine escape sequence arrives within
    # microseconds, and all remaining bytes are drained non-blocking.
    def read_escape_sequence
      first = read_byte_with_timeout(ESC_LEAD_TIMEOUT)
      return ESC if first.nil?

      rest = [first]
      while (b = read_byte_nonblock).is_a?(Integer)
        rest << b
      end
      parse_escape_sequence(rest)
    end

    def parse_escape_sequence(bytes)
      case bytes[0]
      when 91 then parse_csi(bytes)   # '[' -- CSI
      when 79 then parse_ss3(bytes)   # 'O' -- SS3 (some terminals' app-mode arrows)
      else ESC
      end
    end

    # Parses CSI sequences: \e[A..D arrows, \e[Z back-tab, and
    # \e[3~/5~/6~ delete/page-up/page-down. Modifiers are tolerated and
    # ignored (e.g. \e[1;5A Ctrl+Up maps to plain Up).
    def parse_csi(bytes)
      final = nil
      trailer = nil
      bytes[1..].each do |b|
        if b.between?(48, 57) || b == 59
          trailer = b
        else
          final = b
          break
        end
      end
      case final
      when 65 then KEY_UP
      when 66 then KEY_DOWN
      when 67 then KEY_RIGHT
      when 68 then KEY_LEFT
      when 70 then KEY_END      # VT: End = \e[F
      when 72 then KEY_HOME     # VT: Home = \e[H
      when 90 then KEY_BTAB
      when 126 then parse_tilde(trailer)
      else ESC
      end
    end

    def parse_ss3(bytes)
      case bytes[1]
      when 65 then KEY_UP
      when 66 then KEY_DOWN
      when 67 then KEY_RIGHT
      when 68 then KEY_LEFT
      else ESC
      end
    end

    def parse_tilde(trailer)
      case trailer
      when 51 then ESC
      when 53 then KEY_PPAGE
      when 54 then KEY_NPAGE
      else ESC
      end
    end
  end

  # Mimics the slice of Curses::Window used by the app: absolute cursor
  # positioning, writing text with the current attribute, and toggling
  # attributes (block form auto-reverts, matching real curses' idiom).
  # Internally maintains a back buffer (mutated by render) and a front
  # buffer (what's actually on screen), diffing the two on #flush! so
  # only changed cells are repainted -- avoiding full-screen flicker
  # even though the app redraws unconditionally several times/second.
  class Window
    def initialize
      @attr = Curses::A_NORMAL
      @y = 0
      @x = 0
      reset_buffers!
    end

    def reset_buffers!
      @rows = Curses.rows
      @cols = Curses.cols
      @back_cps = blank_grid
      @back_attrs = blank_attr_grid
      @front_cps = nil # force a full repaint on the very first flush
      @front_attrs = nil
    end

    def clear_back_buffer
      if @rows != Curses.rows || @cols != Curses.cols
        reset_buffers!
      else
        @back_cps = blank_grid
        @back_attrs = blank_attr_grid
      end
      @y = 0
      @x = 0
    end

    def setpos(y, x)
      @y = y
      @x = x
      self
    end

    def addstr(str)
      str.to_s.each_codepoint do |cp|
        if @y >= 0 && @y < @rows && @x >= 0 && @x < @cols
          @back_cps[@y][@x] = cp
          @back_attrs[@y][@x] = @attr
        end
        @x += 1
      end
      self
    end

    def attron(attr)
      previous = @attr
      @attr |= attr
      if block_given?
        yield
        @attr = previous
      end
      self
    end

    def attroff(attr)
      @attr &= ~attr
      self
    end

    def keypad(_bool) = true

    def nodelay=(_bool)
      true
    end

    def maxx = @cols
    def maxy = @rows

    # Diffs @back against @front and writes only the changed runs to the
    # real terminal, then parks the hardware cursor at the last position
    # set by the screen (matching how ncurses leaves the cursor after
    # refresh, e.g. inside a focused text input).
    def flush!
      out = +''
      full_repaint = @front_cps.nil?
      if full_repaint
        @front_cps = blank_grid
        @front_attrs = blank_attr_grid
      end

      @rows.times do |row|
        emit_row_diff(out, row, full_repaint)
      end

      out << "\e[#{@y + 1};#{@x + 1}H"
      Curses.write(out) unless out.empty?
    end

    private

    # Rows use Array.new(cols, immediate) so every element references the
    # same Fixnum -- O(rows) allocations instead of O(rows * cols).
    def blank_grid
      Array.new(@rows) { Array.new(@cols, Curses::SPACE_CP) }
    end

    def blank_attr_grid
      Array.new(@rows) { Array.new(@cols, Curses::A_NORMAL) }
    end

    def emit_row_diff(out, row, full_repaint)
      back_cps = @back_cps[row]
      front_cps = @front_cps[row]
      back_attrs = @back_attrs[row]
      front_attrs = @front_attrs[row]
      col = 0
      while col < @cols
        if full_repaint || back_cps[col] != front_cps[col] || back_attrs[col] != front_attrs[col]
          col = emit_run(out, row, col, back_cps, front_cps, back_attrs, front_attrs, full_repaint)
        else
          col += 1
        end
      end
    end

    # Emits one contiguous run of changed cells starting at `col`,
    # returns the column just past the run. Only cells that actually
    # changed are re-encoded, so steady-state frames emit almost nothing.
    def emit_run(out, row, col, back_cps, front_cps, back_attrs, front_attrs, full_repaint)
      start_col = col
      current_attr = nil
      out << "\e[#{row + 1};#{start_col + 1}H"

      while col < @cols && (full_repaint || back_cps[col] != front_cps[col] || back_attrs[col] != front_attrs[col])
        cp = back_cps[col]
        attr = back_attrs[col]
        if attr != current_attr
          out << sgr_for(attr)
          current_attr = attr
        end
        out << cp.chr(Encoding::UTF_8)
        front_cps[col] = cp
        front_attrs[col] = attr
        col += 1
      end
      out << "\e[0m" if current_attr && current_attr != Curses::A_NORMAL
      col
    end

    # Memoized: at most 16 distinct attribute combinations are ever used,
    # so the first occurrence builds the string and later frames reuse it.
    SGR_CACHE = {}

    def sgr_for(attr)
      SGR_CACHE[attr] ||= begin
        codes = ['0']
        codes << '1' if attr & Curses::A_BOLD != 0
        codes << '4' if attr & Curses::A_UNDERLINE != 0
        codes << '2' if attr & Curses::A_DIM != 0
        codes << '7' if attr & Curses::A_REVERSE != 0
        "\e[#{codes.join(';')}m"
      end
    end
  end
end
