# frozen_string_literal: true

module Services
  # Conversation history (REST) and live delivery (websocket) for 1:1
  # contact chats. Every payload is shaped so the client's
  # Models::Message.from_json / ChatScreen matching (by conversation_id)
  # works without any client-side changes:
  #   { id, sender, sender_id, conversation_id, body, sent_at }
  # `conversation_id` is always "the other participant, from the
  # recipient's point of view" -- i.e. the id the client already knows
  # as `contact.id`.
  class MessagingService
    def initialize(registry)
      @registry = registry
    end

    def history(user, peer_id)
      raise Errors::NotFound, 'User not found.' unless UserRecord[peer_id]

      rows_between(user.id, peer_id).order(:created_at).map do |message|
        peer = message.sender_id == user.id ? message.recipient_id : message.sender_id
        payload(message, conversation_id: peer)
      end
    end

    def deliver(sender, recipient_id, body)
      body = body.to_s.strip
      return nil if body.empty?

      recipient = UserRecord[recipient_id]
      raise Errors::BadRequest, 'Recipient not found.' unless recipient

      message = MessageRecord.create(
        sender_id: sender.id, recipient_id: recipient.id, body: body, created_at: Time.now
      )

      @registry.send_to(sender.id, payload(message, conversation_id: recipient.id))
      @registry.send_to(recipient.id, payload(message, conversation_id: sender.id))
      message
    end

    private

    def rows_between(user_id, peer_id)
      MessageRecord.where(
        Sequel.|({ sender_id: user_id, recipient_id: peer_id },
                 { sender_id: peer_id, recipient_id: user_id })
      )
    end

    def payload(message, conversation_id:)
      sender = UserRecord[message.sender_id]
      {
        'id' => message.id,
        'sender' => sender&.username,
        'sender_id' => message.sender_id,
        'conversation_id' => conversation_id,
        'body' => message.body,
        'sent_at' => message.created_at.iso8601
      }
    end
  end
end
