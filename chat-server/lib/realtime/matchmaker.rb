# frozen_string_literal: true

require 'thread'

module Realtime
  # Pairs users waiting for a random "stranger" chat and relays messages
  # between paired partners. All state is in-memory and scoped to the
  # life of the server process, which matches the ephemeral nature of
  # stranger chat in the client (StrangerScreen holds no history either).
  class Matchmaker
    def initialize(registry)
      @registry = registry
      @mutex = Mutex.new
      @waiting = []
      @pairs = {}
    end

    # Looks for a waiting partner; if none is found the user joins the
    # queue and waits for the next caller. Used for both the initial
    # "stranger.find" and "stranger.next" (which first leaves any
    # current pairing).
    def find(user_id)
      partner_id = pair_with_next_waiting(user_id)
      notify_matched(user_id, partner_id) if partner_id
    end

    def message(user_id, body)
      body = body.to_s.strip
      return if body.empty?

      partner_id = @mutex.synchronize { @pairs[user_id] }
      return unless partner_id

      @registry.send_to(partner_id, {
                           'type' => 'stranger.message',
                           'sender' => 'Stranger',
                           'body' => body,
                           'sent_at' => Time.now.iso8601
                         })
    end

    def leave(user_id)
      partner_id = @mutex.synchronize do
        @waiting.delete(user_id)
        unpair_locked(user_id)
      end
      @registry.send_to(partner_id, { 'type' => 'stranger.disconnected' }) if partner_id
    end

    private

    def pair_with_next_waiting(user_id)
      former_partner = nil
      partner_id = @mutex.synchronize do
        former_partner = unpair_locked(user_id)
        @waiting.delete(user_id)
        next_partner = @waiting.shift
        if next_partner
          @pairs[user_id] = next_partner
          @pairs[next_partner] = user_id
        else
          @waiting << user_id
        end
        next_partner
      end
      @registry.send_to(former_partner, { 'type' => 'stranger.disconnected' }) if former_partner
      partner_id
    end

    def unpair_locked(user_id)
      partner_id = @pairs.delete(user_id)
      @pairs.delete(partner_id) if partner_id
      partner_id
    end

    def notify_matched(user_id, partner_id)
      @registry.send_to(user_id, { 'type' => 'stranger.matched' })
      @registry.send_to(partner_id, { 'type' => 'stranger.matched' })
    end
  end
end
