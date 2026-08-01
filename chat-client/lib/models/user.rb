# frozen_string_literal: true

module Models
  # Simple value object representing a chat user.
  class User
    attr_reader :id, :username, :online

    def initialize(id:, username:, online: false)
      @id = id
      @username = username
      @online = online
    end

    def online? = @online

    def self.from_json(hash)
      new(id: hash['id'], username: hash['username'], online: hash['online'] || false)
    end
  end
end
