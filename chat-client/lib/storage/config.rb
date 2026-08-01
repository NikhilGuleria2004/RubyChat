# frozen_string_literal: true

require 'json'
require 'fileutils'

module Storage
  # Loads application configuration, merging bundled defaults with the
  # user's local overrides stored at ~/.ruby-chat/config.json.
  class Config
    DIR = File.join(Dir.home, '.ruby-chat')
    PATH = File.join(DIR, 'config.json')
    DEFAULTS_PATH = File.expand_path('../../config/default.json', __dir__)

    def self.load
      new.load
    end

    def load
      FileUtils.mkdir_p(DIR)
      defaults = read_json(DEFAULTS_PATH)
      overrides = File.exist?(PATH) ? read_json(PATH) : {}
      @data = defaults.merge(overrides)
      self
    end

    def [](key)
      @data[key.to_s]
    end

    def api_base_url = self['api_base_url']
    def ws_url = self['ws_url']
    def request_timeout = self['request_timeout']
    def reconnect_interval = self['reconnect_interval']

    def save(overrides)
      FileUtils.mkdir_p(DIR)
      current = File.exist?(PATH) ? read_json(PATH) : {}
      merged = current.merge(overrides.transform_keys(&:to_s))
      File.write(PATH, JSON.pretty_generate(merged))
      @data = @data.merge(merged)
      self
    end

    private

    def read_json(path)
      JSON.parse(File.read(path))
    rescue JSON::ParserError, Errno::ENOENT
      {}
    end
  end
end
