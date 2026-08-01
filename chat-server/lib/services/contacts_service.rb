# frozen_string_literal: true

module Services
  # Contact list, online presence and unread counts. Friend requests are
  # auto-accepted (see #add_mutual) since the client has no separate
  # "incoming requests" screen -- sending a request immediately makes
  # both users mutual contacts, which keeps the demo backend usable
  # end-to-end without extra UI.
  class ContactsService
    def initialize(registry)
      @registry = registry
    end

    def list(user)
      ContactRecord.where(user_id: user.id).order(:id).map { |row| serialize(user.id, row) }
    end

    def add_mutual(user_a_id, user_b_id)
      return if user_a_id == user_b_id

      link(user_a_id, user_b_id)
      link(user_b_id, user_a_id)
    end

    def contact?(user_id, peer_id)
      !ContactRecord.where(user_id: user_id, contact_id: peer_id).first.nil?
    end

    def mark_read(user_id, peer_id)
      ContactRecord.where(user_id: user_id, contact_id: peer_id).update(last_read_at: Time.now)
    end

    private

    def link(from_id, to_id)
      return if ContactRecord.where(user_id: from_id, contact_id: to_id).first

      ContactRecord.create(user_id: from_id, contact_id: to_id, created_at: Time.now)
    rescue Sequel::UniqueConstraintViolation
      nil
    end

    def serialize(viewer_id, row)
      peer = row.contact
      {
        'id' => peer.id,
        'username' => peer.username,
        'online' => @registry.online?(peer.id),
        'unread_count' => unread_count(viewer_id, peer.id, row.last_read_at)
      }
    end

    def unread_count(viewer_id, peer_id, since)
      scope = MessageRecord.where(sender_id: peer_id, recipient_id: viewer_id)
      scope = scope.where { created_at > since } if since
      scope.count
    end
  end
end
