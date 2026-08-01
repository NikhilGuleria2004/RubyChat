# frozen_string_literal: true

require 'sequel'

class SessionRecord < Sequel::Model(:sessions)
  unrestrict_primary_key

  many_to_one :user, class: 'UserRecord', key: :user_id
end
