# frozen_string_literal: true

require 'sequel'
require 'fileutils'

# Boots a single SQLite-backed Sequel connection for the whole process and
# ensures the schema exists. Kept intentionally simple (no migration
# framework) since this is a small self-contained backend.
module ServerData
  DIR = File.expand_path('../data', __dir__)
  PATH = ENV['CHAT_DB_PATH'] || File.join(DIR, 'chat.sqlite3')

  def self.connect
    FileUtils.mkdir_p(DIR)
    db = Sequel.sqlite(PATH)
    db.run('PRAGMA foreign_keys = ON')
    migrate(db)
    db
  end

  def self.migrate(db)
    db.create_table?(:users) do
      primary_key :id
      String :username, null: false, unique: true
      String :password_digest, null: false
      DateTime :created_at, null: false
    end

    db.create_table?(:sessions) do
      String :token, primary_key: true
      foreign_key :user_id, :users, null: false
      DateTime :created_at, null: false
      index :user_id
    end

    db.create_table?(:contacts) do
      primary_key :id
      foreign_key :user_id, :users, null: false
      foreign_key :contact_id, :users, null: false
      DateTime :last_read_at
      DateTime :created_at, null: false
      unique %i[user_id contact_id]
    end

    db.create_table?(:messages) do
      primary_key :id
      foreign_key :sender_id, :users, null: false
      foreign_key :recipient_id, :users, null: false
      String :body, text: true, null: false
      DateTime :created_at, null: false
      index %i[sender_id recipient_id]
      index %i[recipient_id sender_id]
    end
  end
end

DB = ServerData.connect
Sequel::Model.db = DB
