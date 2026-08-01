# frozen_string_literal: true

require_relative '../models/contact'
require_relative '../models/message'

module Services
  # Fetches contacts and conversation history over REST, and sends
  # outgoing chat messages over the live websocket connection.
  class MessageService
    def initialize(client, session)
      @client = client
      @session = session
    end

    def contacts
      response = @client.api.get('contacts')
      (response['contacts'] || []).map { |c| Models::Contact.from_json(c) }
    end

    def history(contact_id)
      response = @client.api.get("contacts/#{contact_id}/messages")
      (response['messages'] || []).map { |m| Models::Message.from_json(m) }
    end

    def send_message(contact_id, body)
      @client.socket&.send_json(
        type: 'message', to: contact_id, body: body
      )
      Models::Message.new(sender: @session.username, body: body, pending: true)
    end
  end
end
