# frozen_string_literal: true

require 'json'
require 'fileutils'

module Storage
  # Persists the authenticated session (token + user info) to disk so the
  # user does not have to log in every time they launch the app.
  class Session
    DIR = File.join(Dir.home, '.ruby-chat')
    PATH = File.join(DIR, 'session.json')

    attr_reader :token, :user_id, :username

    def self.load
      new.load
    end

    def load
      return self unless File.exist?(PATH)

      data = JSON.parse(File.read(PATH))
      @token = data['token']
      @user_id = data['user_id']
      @username = data['username']
      self
    rescue JSON::ParserError
      self
    end

    def authenticated?
      !@token.nil? && !@token.empty?
    end

    def store(token:, user_id:, username:)
      @token = token
      @user_id = user_id
      @username = username
      FileUtils.mkdir_p(DIR)
      File.write(PATH, JSON.pretty_generate(
                          'token' => token, 'user_id' => user_id, 'username' => username
                        ))
      File.chmod(0o600, PATH)
      self
    end

    def clear
      @token = @user_id = @username = nil
      File.delete(PATH) if File.exist?(PATH)
      self
    end
  end
end
