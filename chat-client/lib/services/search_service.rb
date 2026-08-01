# frozen_string_literal: true

require_relative '../models/user'

module Services
  # Live user search and friend-request sending.
  class SearchService
    def initialize(client)
      @client = client
    end

    def search(query)
      return [] if query.strip.empty?

      response = @client.api.get('users/search', params: { q: query })
      (response['users'] || []).map { |u| Models::User.from_json(u) }
    end

    def send_friend_request(user_id)
      @client.api.post('friend_requests', body: { user_id: user_id })
    end
  end
end
