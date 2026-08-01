# frozen_string_literal: true

module Models
  # Holds the ordered message history for a single conversation thread,
  # either with a known contact or with an ephemeral stranger.
  class Conversation
    attr_reader :peer_id, :peer_username, :messages

    def initialize(peer_id:, peer_username:)
      @peer_id = peer_id
      @peer_username = peer_username
      @messages = []
    end

    def add(message)
      @messages << message
      message
    end

    def replace_pending(id, confirmed_message)
      idx = @messages.index { |m| m.pending && m.body == confirmed_message.body }
      @messages[idx] = confirmed_message if idx
    end

    def last_from(username)
      @messages.reverse.find { |m| m.sender == username }
    end

    def each_message(&block)
      @messages.each(&block)
    end
  end
end
