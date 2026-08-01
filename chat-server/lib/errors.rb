# frozen_string_literal: true

module Errors
  # Base class for any error that should be turned into a JSON error
  # response instead of crashing the request. Mirrors the client's
  # Network::ApiError so status codes and messages line up on both ends.
  class ApiError < StandardError
    attr_reader :status

    def initialize(message, status: 422)
      super(message)
      @status = status
    end
  end

  class Unauthorized < ApiError
    def initialize(message = 'Invalid credentials.')
      super(message, status: 401)
    end
  end

  class Conflict < ApiError
    def initialize(message = 'Username already taken.')
      super(message, status: 409)
    end
  end

  class BadRequest < ApiError
    def initialize(message)
      super(message, status: 422)
    end
  end

  class NotFound < ApiError
    def initialize(message = 'Not found.')
      super(message, status: 404)
    end
  end
end
