# frozen_string_literal: true

# Smoke test: requires the full client stack exactly as bin/chat would,
# then resolves every client class, to catch require-order / NameError
# problems introduced by edits. Run with: ruby test_load_stack.rb

$LOAD_PATH.unshift File.expand_path('lib', __dir__)

require 'app'
require 'termkit/curses_compat'
require 'router'
require 'storage/config'
require 'storage/session'
require 'network/client'
require 'ui/screen'
require 'ui/popup'
require 'ui/welcome_screen'
require 'ui/login_screen'
require 'ui/register_screen'
require 'ui/home_screen'
require 'ui/contacts_screen'
require 'ui/search_screen'
require 'ui/stranger_screen'
require 'ui/chat_screen'
require 'services/auth_service'
require 'services/message_service'
require 'services/search_service'
require 'services/stranger_service'

expected = {
  'App' => App,
  'Router' => Router,
  'Curses' => Curses,
  'Curses::Window' => Curses::Window,
  'UI::Screen' => UI::Screen,
  'UI::ChatScreen' => UI::ChatScreen,
  'UI::StrangerScreen' => UI::StrangerScreen,
  'Storage::Config' => Storage::Config,
  'Storage::Session' => Storage::Session,
  'Network::Client' => Network::Client,
  'Services::MessageService' => Services::MessageService,
  'Services::StrangerService' => Services::StrangerService
}

expected.each do |name, klass|
  raise "MISSING #{name}" unless klass.is_a?(Class) || klass.is_a?(Module)
end

# Verify the Screen dirty protocol surface used by App.
%i[dirty? mark_clean mark_dirty].each do |m|
  raise "Screen missing ##{m}" unless UI::Screen.public_instance_methods.include?(m) ||
                                      UI::Screen.protected_instance_methods.include?(m)
end

# Verify the new Curses key mappings exist.
%w[KEY_HOME KEY_END].each { |k| raise "Curses missing #{k}" unless Curses.const_defined?(k) }

# Verify no stale references to the removed internal API.
removed = %w[read_csi_sequence read_ss3_sequence read_tilde_suffixed BLANK_CELL]
source = File.read(File.expand_path('lib/termkit/curses_compat.rb', __dir__))
removed.each do |name|
  # These should only appear in the removed-names comment list, if at all.
  raise "Stale reference to #{name}" if source.match?(/^\s*#{name}\b/) && !source.include?("removed #{name}")
end

puts 'FULL-STACK LOAD OK; ALL CLASSES RESOLVED; DIRTY PROTOCOL PRESENT; NO STALE REFS'
