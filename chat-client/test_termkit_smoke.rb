# frozen_string_literal: true

# Smoke test for the Curses input parser. Drives the REAL Curses.getch
# end-to-end by replacing $stdin with a pipe (IO#wait_readable works on
# pipes, so no TTY is needed). This exercises the exact code path the app
# uses: read_byte_with_timeout -> getbyte -> escape/Windows/UTF-8
# decoding. Run with: ruby test_termkit_smoke.rb

$LOAD_PATH.unshift File.expand_path('lib', __dir__)
require 'termkit/curses_compat'

C = Curses
C.instance_variable_set(:@started, true)
C.instance_variable_set(:@timeout_ms, 40)

orig_stdin = $stdin
reader, writer = IO.pipe
$stdin = reader

# Writes exact raw bytes to the pipe (pack('C*'), NOT '%c' which would
# UTF-8-encode 0xE0 into "\xC3\xA0" = "à"). The Windows console delivers
# the literal byte 0xE0 for the extended-key prefix, so the test input
# must contain the literal byte.
def feed(writer, *bytes)
  writer.write(bytes.flatten.pack('C*'))
  writer.flush
end

def expect(label, actual, expected)
  ok = actual == expected
  puts "#{ok ? 'PASS' : 'FAIL'} #{label}: got #{actual.inspect}, expected #{expected.inspect}"
  exit 1 unless ok
end

begin
  read_byte_timeout = C.send(:instance_variable_get, :@timeout_ms) / 1000.0

  # --- No input -> nil after timeout -------------------------------
  start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  expect('timeout -> nil', C.getch, nil)
  elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
  puts "  (timeout elapsed #{format('%.3f', elapsed)}s, expected ~#{format('%.3f', read_byte_timeout)}s)"

  # --- Plain byte passthrough ---------------------------------------
  feed(writer, 78); expect('Plain N', C.getch, 78)

  # --- Lone ESC -> ESC ----------------------------------------------
  feed(writer, 27); expect('Lone ESC', C.getch, C::ESC)

  # --- ANSI CSI arrows ----------------------------------------------
  feed(writer, 27, 91, 65); expect('CSI Up',    C.getch, C::KEY_UP)
  feed(writer, 27, 91, 66); expect('CSI Down',  C.getch, C::KEY_DOWN)
  feed(writer, 27, 91, 67); expect('CSI Right', C.getch, C::KEY_RIGHT)
  feed(writer, 27, 91, 68); expect('CSI Left',  C.getch, C::KEY_LEFT)

  # --- CSI with modifier parameters (e.g. Ctrl+Up = \e[1;5A) --------
  feed(writer, 27, 91, 49, 59, 53, 65); expect('CSI Up w/ mod',   C.getch, C::KEY_UP)
  feed(writer, 27, 91, 49, 59, 53, 66); expect('CSI Down w/ mod', C.getch, C::KEY_DOWN)
  feed(writer, 27, 91, 49, 59, 53, 68); expect('CSI Left w/ mod', C.getch, C::KEY_LEFT)

  # --- CSI tilde sequences ------------------------------------------
  feed(writer, 27, 91, 53, 126); expect('CSI PgUp', C.getch, C::KEY_PPAGE)
  feed(writer, 27, 91, 54, 126); expect('CSI PgDn', C.getch, C::KEY_NPAGE)
  feed(writer, 27, 91, 90);      expect('CSI BTab', C.getch, C::KEY_BTAB)
  feed(writer, 27, 91, 51, 126); expect('CSI Delete (unused -> ESC)', C.getch, C::ESC)

  # --- SS3 arrows ----------------------------------------------------
  feed(writer, 27, 79, 65); expect('SS3 Up',   C.getch, C::KEY_UP)
  feed(writer, 27, 79, 66); expect('SS3 Down', C.getch, C::KEY_DOWN)

  # --- Windows console extended-key prefix (0xE0) -------------------
  feed(writer, 0xE0, 0x48); expect('Win Up',    C.getch, C::KEY_UP)
  feed(writer, 0xE0, 0x50); expect('Win Down',  C.getch, C::KEY_DOWN)
  feed(writer, 0xE0, 0x4B); expect('Win Left',  C.getch, C::KEY_LEFT)
  feed(writer, 0xE0, 0x4D); expect('Win Right', C.getch, C::KEY_RIGHT)
  feed(writer, 0xE0, 0x49); expect('Win PgUp',  C.getch, C::KEY_PPAGE)
  feed(writer, 0xE0, 0x51); expect('Win PgDn',  C.getch, C::KEY_NPAGE)
  feed(writer, 0xE0, 0x47); expect('Win Home',  C.getch, C::KEY_HOME)
  feed(writer, 0xE0, 0x4F); expect('Win End',   C.getch, C::KEY_END)

  # --- Windows prefix byte with no scan code (fallback) -------------
  feed(writer, 0xE0); expect('Win prefix alone', C.getch, C::ESC)

  # --- Multi-byte UTF-8 character -----------------------------------
  feed(writer, 0xC3, 0xA9); expect('UTF-8 é', C.getch, 'é')

  puts "\nALL PASS"
ensure
  $stdin = orig_stdin
  writer.close
  reader.close
end
