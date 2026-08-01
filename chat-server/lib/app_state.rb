# frozen_string_literal: true

# Single shared instance of each stateful collaborator (connection
# registry, matchmaker, services), built once when the process boots and
# reused by every request/connection. Kept as a plain module accessor
# rather than a DI container since the object graph here is small and
# flat -- this is the composition root for the whole backend.
module AppState
  class << self
    attr_accessor :registry, :matchmaker, :messaging, :contacts, :search
  end

  self.registry = Realtime::ConnectionRegistry.new
  self.matchmaker = Realtime::Matchmaker.new(registry)
  self.messaging = Services::MessagingService.new(registry)
  self.contacts = Services::ContactsService.new(registry)
  self.search = Services::SearchService.new(registry)
end
