# frozen_string_literal: true

require 'sequel'

class UserRecord < Sequel::Model(:users)
  one_to_many :sessions, class: 'SessionRecord', key: :user_id

  def self.find_by_username(username)
    where(Sequel.function(:lower, :username) => username.to_s.downcase).first
  end

  def as_json
    { 'id' => id, 'username' => username }
  end
end
