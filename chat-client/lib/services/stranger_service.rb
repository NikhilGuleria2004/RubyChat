# frozen_string_literal: true

module Services
  # Handles random-stranger matchmaking. Matchmaking and messaging both
  # happen over the persistent websocket connection.
  class StrangerService
    def initialize(client)
      @client = client
    end

    def find_stranger
      @client.socket&.send_json(type: 'stranger.find')
    end

    def next_stranger
      @client.socket&.send_json(type: 'stranger.next')
    end

    def leave
      @client.socket&.send_json(type: 'stranger.leave')
    end

    def send_message(body)
      @client.socket&.send_json(type: 'stranger.message', body: body)
    end
  end
end
