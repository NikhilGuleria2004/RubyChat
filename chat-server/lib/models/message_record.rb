# frozen_string_literal: true

require 'sequel'

class MessageRecord < Sequel::Model(:messages)
end
