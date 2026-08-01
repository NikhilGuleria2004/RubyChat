# frozen_string_literal: true

require_relative '../models/user'

module Services
  # Handles registration, login and logout. Screens call this service;
  # they never talk to Network::Api directly.
  class AuthService
    class ValidationError < StandardError; end

    def initialize(client, session)
      @client = client
      @session = session
    end

    def register(username:, password:, password_confirmation:)
      validate_registration!(username, password, password_confirmation)

      response = @client.api.post('auth/register', body: {
                                     username: username, password: password
                                   })
      persist_session(response)
    end

    def login(username:, password:)
      raise ValidationError, 'Username and password are required.' if username.strip.empty? || password.empty?

      response = @client.api.post('auth/login', body: { username: username, password: password })
      persist_session(response)
    end

    def logout
      @client.api.post('auth/logout') if @session.authenticated?
    rescue Network::ApiError
      # Best-effort: clear local session regardless of server response.
    ensure
      @session.clear
    end

    private

    def validate_registration!(username, password, confirmation)
      raise ValidationError, 'Username must be at least 3 characters.' if username.strip.length < 3
      raise ValidationError, 'Password must be at least 8 characters.' if password.length < 8
      raise ValidationError, 'Passwords do not match.' if password != confirmation
    end

    def persist_session(response)
      @session.store(
        token: response['token'],
        user_id: response.dig('user', 'id'),
        username: response.dig('user', 'username')
      )
      Models::User.from_json(response['user'])
    end
  end
end
