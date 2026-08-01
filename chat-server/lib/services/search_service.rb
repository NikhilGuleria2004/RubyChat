# frozen_string_literal: true

module Services
  # Backs the SearchScreen's live "type to search" box.
  class SearchService
    RESULT_LIMIT = 20

    def initialize(registry)
      @registry = registry
    end

    def search(query, excluding:)
      term = query.to_s.strip
      return [] if term.empty?

      UserRecord
        .where(Sequel.like(Sequel.function(:lower, :username), "%#{sanitize(term.downcase)}%"))
        .exclude(id: excluding)
        .order(:username)
        .limit(RESULT_LIMIT)
        .map { |u| { 'id' => u.id, 'username' => u.username, 'online' => @registry.online?(u.id) } }
    end

    private

    # Strip SQL LIKE wildcard characters from the raw query so a search
    # like "50%" or "a_b" is treated as a literal substring rather than
    # a pattern.
    def sanitize(term)
      term.delete('%_')
    end
  end
end
