# frozen_string_literal: true

module Models
  # A contact/friend entry shown in the contacts list.
  class Contact
    attr_reader :id, :username, :online, :unread_count

    def initialize(id:, username:, online: false, unread_count: 0)
      @id = id
      @username = username
      @online = online
      @unread_count = unread_count
    end

    def online? = @online
    def unread? = @unread_count.positive?

    def self.from_json(hash)
      new(
        id: hash['id'],
        username: hash['username'],
        online: hash['online'] || false,
        unread_count: hash['unread_count'] || 0
      )
    end
  end
end
