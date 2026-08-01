# frozen_string_literal: true

require 'time'

module Models
  # A single chat message, either sent by the local user or received.
  class Message
    attr_reader :id, :sender, :body, :sent_at
    attr_accessor :pending

    def initialize(id: nil, sender:, body:, sent_at: Time.now, pending: false)
      @id = id
      @sender = sender
      @body = body
      @sent_at = sent_at.is_a?(String) ? Time.parse(sent_at) : sent_at
      @pending = pending
    end

    def mine?(username)
      sender == username
    end

    def timestamp
      sent_at.strftime('%H:%M')
    end

    def self.from_json(hash)
      new(
        id: hash['id'],
        sender: hash['sender'] || hash['username'],
        body: hash['body'] || hash['message'],
        sent_at: hash['sent_at'] || hash['created_at'] || Time.now
      )
    end
  end
end
