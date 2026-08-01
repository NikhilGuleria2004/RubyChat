# frozen_string_literal: true

require 'bcrypt'
require 'securerandom'

module Services
  # Registration, login, logout and token verification. This is the only
  # place password hashes and session tokens are handled.
  module AuthService
    module_function

    def register(username:, password:)
      username = username.to_s.strip
      validate_registration!(username, password)
      raise Errors::Conflict if UserRecord.find_by_username(username)

      user = create_user(username, password)
      issue_session(user)
    end

    def login(username:, password:)
      user = UserRecord.find_by_username(username)
      invalid = Errors::Unauthorized.new
      raise invalid unless user
      raise invalid unless BCrypt::Password.new(user.password_digest) == password.to_s

      issue_session(user)
    end

    def logout(token)
      SessionRecord.where(token: token).delete if token
    end

    # Returns the UserRecord for a bearer token, or nil if missing/invalid.
    def authenticate(token)
      return nil if token.nil? || token.empty?

      SessionRecord[token]&.user
    end

    def validate_registration!(username, password)
      raise Errors::BadRequest, 'Username must be at least 3 characters.' if username.length < 3
      raise Errors::BadRequest, 'Password must be at least 8 characters.' if password.to_s.length < 8
    end

    def create_user(username, password)
      digest = BCrypt::Password.create(password)
      UserRecord.create(username: username, password_digest: digest, created_at: Time.now)
    rescue Sequel::UniqueConstraintViolation
      raise Errors::Conflict
    end

    def issue_session(user)
      token = SecureRandom.hex(32)
      SessionRecord.create(token: token, user_id: user.id, created_at: Time.now)
      { 'token' => token, 'user' => user.as_json }
    end
  end
end
