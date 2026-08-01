# frozen_string_literal: true

require_relative 'input'

module UI
  module Widgets
    # An Input that invokes an `on_change` callback with its current value
    # only when that value actually changed, used to drive live
    # server-side search. Keys that don't mutate the text (e.g. Left /
    # Right cursor movement, a Backspace at position 0) are consumed by
    # the Input but must NOT fire the callback -- otherwise navigation
    # keys trigger blocking network calls.
    class SearchBox < Input
      def initialize(placeholder: 'Search...', &on_change)
        super(placeholder: placeholder)
        @on_change = on_change || proc {}
      end

      def handle_key(key)
        before = value
        consumed = super
        @on_change.call(value) if consumed && value != before
        consumed
      end
    end
  end
end
