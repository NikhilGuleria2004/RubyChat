# frozen_string_literal: true

require 'net/http'
require 'json'
require 'uri'

module Network
  # Thin wrapper around Net::HTTP for talking to the REST API.
  # This is the ONLY class permitted to perform raw HTTP requests;
  # everything else (UI, services) must go through it.
  class ApiError < StandardError
    attr_reader :status

    def initialize(message, status: nil)
      super(message)
      @status = status
    end
  end

  class TimeoutError < ApiError; end
  class ConnectionError < ApiError; end

  class Api
    def initialize(config, session: nil)
      @base_url = config.api_base_url
      @timeout = config.request_timeout || 10
      @session = session
    end

    def get(path, params: {})
      uri = build_uri(path, params)
      request(Net::HTTP::Get.new(uri))
    end

    def post(path, body: {})
      uri = build_uri(path)
      req = Net::HTTP::Post.new(uri)
      req.body = body.to_json
      req['Content-Type'] = 'application/json'
      request(req)
    end

    private

    def build_uri(path, params = {})
      uri = URI.join(@base_url.end_with?('/') ? @base_url : "#{@base_url}/", path.sub(%r{^/}, ''))
      uri.query = URI.encode_www_form(params) unless params.empty?
      uri
    end

    def request(req)
      req['Authorization'] = "Bearer #{@session.token}" if @session&.authenticated?

      uri = req.uri
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                                                       open_timeout: @timeout, read_timeout: @timeout) do |http|
        http.request(req)
      end

      handle_response(response)
    rescue Net::OpenTimeout, Net::ReadTimeout
      raise TimeoutError, 'The server took too long to respond.'
    rescue Errno::ECONNREFUSED, SocketError, Errno::EHOSTUNREACH
      raise ConnectionError, 'Could not reach the server. Check your connection.'
    end

    def handle_response(response)
      body = response.body.to_s.empty? ? {} : JSON.parse(response.body)

      case response
      when Net::HTTPSuccess
        body
      when Net::HTTPUnauthorized
        raise ApiError.new(body['error'] || 'Invalid credentials.', status: 401)
      when Net::HTTPConflict
        raise ApiError.new(body['error'] || 'Username already taken.', status: 409)
      else
        raise ApiError.new(body['error'] || "Server error (#{response.code}).", status: response.code.to_i)
      end
    rescue JSON::ParserError
      raise ApiError, 'Received an invalid response from the server.'
    end
  end
end
