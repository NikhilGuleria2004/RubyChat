# frozen_string_literal: true
# Console-mode inspector. Reveals the REAL console input-mode flags and
# whether each Win32 call actually succeeds, so we stop guessing why
# arrows/Esc produce zero bytes.
#
#   ruby test_console_modes.rb
#
# Prints modes before/after raw!, then tries the winpty-standard flag set
# (VT_INPUT|WINDOW_INPUT|EXTENDED_FLAGS = 0x288), then reads via BOTH
# getbyte and sysread while you press arrows. q (or Ctrl+C) advances.

$LOAD_PATH.unshift File.expand_path('lib', __dir__)
require 'termkit/curses_compat'
require 'io/console'
require 'fiddle'

$stdout.sync = true

def mode_names(m)
  {
    0x0001 => 'PROCESSED_INPUT', 0x0002 => 'LINE_INPUT',
    0x0004 => 'ECHO_INPUT', 0x0008 => 'WINDOW_INPUT',
    0x0010 => 'MOUSE_INPUT', 0x0020 => 'INSERT_MODE',
    0x0040 => 'QUICK_EDIT_MODE', 0x0080 => 'EXTENDED_FLAGS',
    0x0100 => 'AUTO_POSITION', 0x0200 => 'VT_INPUT',
    0x0400 => 'VT_PROCESSING'
  }.select { |b, _n| (m & b).positive? }.values.join(' | ')
end

k = Fiddle.dlopen('kernel32')
get_std  = Fiddle::Function.new(k['GetStdHandle'], [Fiddle::TYPE_INT], Fiddle::TYPE_VOIDP)
get_mode = Fiddle::Function.new(k['GetConsoleMode'], [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP], Fiddle::TYPE_INT)
set_mode = Fiddle::Function.new(k['SetConsoleMode'], [Fiddle::TYPE_VOIDP, Fiddle::TYPE_LONG], Fiddle::TYPE_INT)

h = get_std.call(-10)
puts "GetStdHandle(STD_INPUT_HANDLE) => #{h.inspect} null?=#{h.null?}"

def show_mode(label, get_mode, h)
  p = Fiddle::Pointer.malloc(8)
  r = get_mode.call(h, p)
  mode = r.zero? ? nil : p[0, 4].unpack1('L')
  puts format('%-46s ret=%d mode=0x%X [%s]', label, r, mode || 0, mode ? mode_names(mode) : '<FAILED>')
  mode
end

show_mode('GetConsoleMode BEFORE raw!', get_mode, h)

begin
  $stdin.raw!
  puts 'raw! returned without error'
rescue StandardError => e
  puts "raw! RAISED #{e.class}: #{e.message}"
end
show_mode('GetConsoleMode AFTER $stdin.raw!', get_mode, h)

Curses.send(:enter_raw_mode)
show_mode('AFTER app enter_raw_mode', get_mode, h)

# winpty-standard combo: VT_INPUT|WINDOW_INPUT|EXTENDED_FLAGS
ret = set_mode.call(h, 0x288)
puts format('SetConsoleMode(0x288) ret=%d', ret)
show_mode('GetConsoleMode AFTER explicit 0x288', get_mode, h)

q = Queue.new
stop = false

reader = Thread.new do
  puts "\n== READER via $stdin.getbyte -- press Up, Down, Esc, then q =="
  loop do
    b = begin
      $stdin.getbyte
    rescue StandardError => e
      puts "getbyte ERROR #{e.class}: #{e.message}"
      nil
    end
    break if b.nil? || stop

    puts "GETBYTE 0x#{b.to_s(16).upcase} (#{b.chr.inspect})"
    break if b == 3 || b == 113
  end
end
reader.report_on_exception = false

loop do
  v = begin
    q.pop(timeout: 0.05)
  rescue ThreadError
    nil
  end
  break if v
end
reader.join(1)

reader2 = Thread.new do
  puts "\n== READER via $stdin.sysread(1) -- press Up, Down, Esc, then q =="
  loop do
    s = begin
      $stdin.sysread(1)
    rescue StandardError => e
      puts "sysread ERROR #{e.class}: #{e.message}"
      nil
    end
    break if s.nil? || stop

    puts "SYSREAD 0x#{s.ord.to_s(16).upcase} (#{s.inspect})"
    break if s.ord == 3 || s.ord == 113
  end
end
reader2.report_on_exception = false

loop do
  v = begin
    q.pop(timeout: 0.05)
  rescue ThreadError
    nil
  end
  break if v
end

stop = true
begin
  $stdin.cooked! if $stdin.tty?
  $stdin.echo! if $stdin.tty?
rescue StandardError
  nil
end
puts "\n== done =="
