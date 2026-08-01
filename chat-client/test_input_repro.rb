# frozen_string_literal: true
# Console diagnostics v2: uses the app's REAL Curses.enter_raw_mode
# (which now enables ENABLE_VIRTUAL_TERMINAL_INPUT on Windows) and then
# prints EVERY raw byte the console delivers to a background reader.
#
# RUN THIS IN THE SAME WINDOWS TERMINAL YOU USE FOR bin/chat.
#   ruby test_input_repro.rb
#
# Then press:  Up arrow, Down arrow, Home, Esc, q  -- q (or Ctrl+C) exits.
# Paste the full output back.

$LOAD_PATH.unshift File.expand_path('lib', __dir__)
require 'termkit/curses_compat'
require 'io/console'

$stdout.sync = true

puts '== entering app raw mode (enter_raw_mode incl. VT input) =='
Curses.send(:enter_raw_mode)
puts 'raw mode done'

q = Queue.new
reader = Thread.new do
  puts 'reader thread running -- press keys now'
  loop do
    b = begin
      $stdin.getbyte
    rescue StandardError => e
      puts "getbyte ERROR: #{e.class}: #{e.message}"
      nil
    end
    break if b.nil?

    puts "READ byte=0x#{b.to_s(16).upcase} (#{b.chr.inspect})"
    q << b
  end
  puts 'reader thread EXITED'
end
reader.abort_on_exception = false
reader.report_on_exception = false

puts '== press Up, Down, Home, Esc, q -- q or Ctrl+C exits =='
loop do
  v = begin
    q.pop(timeout: 0.05)
  rescue ThreadError
    nil
  end
  if v
    puts "MAIN got=#{v} (0x#{v.to_s(16).upcase})"
    break if [3, 113].include?(v) # Ctrl+C / q
  end
end

begin
  $stdin.cooked! if $stdin.tty?
  $stdin.echo! if $stdin.tty?
rescue StandardError
  nil
end
puts '== done =='
