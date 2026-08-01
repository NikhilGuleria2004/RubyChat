# frozen_string_literal: true

require_relative 'screen'
require_relative 'widgets/search_box'
require_relative 'widgets/list'
require_relative 'widgets/status_bar'
require_relative 'popup'

module UI
  # Live-search box for finding users by username. Search is debounced so
  # typing never blocks the UI thread; Enter first focuses the results
  # list, then a second Enter sends a friend request to the highlighted
  # result.
  class SearchScreen < Screen
    # Pause after the last keystroke before the live query goes out.
    # Turns a fast typing burst into a single HTTP round-trip instead of
    # one blocking request per key (which froze the event loop).
    SEARCH_DEBOUNCE_S = 0.25

    def on_enter(**)
      @results = []
      @list = Widgets::List.new(items: []) { |u| u.username }
      @focus = :input
      @status = Widgets::StatusBar.new('Type to search  ↓ Results  Enter Send Request  Esc Back')
      @popup = nil
      @pending_query = nil
      @pending_scheduled_at = nil
      @box = Widgets::SearchBox.new(placeholder: 'Search users...') { |query| schedule_search(query) }
    end

    def render(window)
      height, width = window.maxy, window.maxx

      window.setpos(1, 2)
      window.attron(Curses::A_BOLD) { window.addstr('Search Users') }

      window.setpos(3, 2)
      window.addstr('Search: ')
      @box.draw(window, y: 3, x: 10, width: width - 14, focused: @focus == :input)

      window.setpos(5, 2)
      window.addstr('─' * (width - 4))

      @list.draw(window, y: 6, x: 2, width: width - 4, height: height - 8)

      @status.draw(window, row: height - 1, width: width)
      @popup&.draw(window, screen_width: width, screen_height: height)
    end

    # App calls this every event-loop iteration (40ms). Fires a scheduled
    # search once the debounce pause has elapsed, without blocking input.
    def tick
      flush_pending_search_if_ready
    end

    def handle_key(key)
      if @popup
        @popup = nil
        return
      end

      case key
      when 27 then router.back
      when Curses::KEY_DOWN then focus_results_or_move(:down)
      when Curses::KEY_UP then focus_results_or_move(:up)
      when 10, 13, Curses::KEY_ENTER then enter_pressed
      else
        @box.handle_key(key) if @focus == :input
      end
    end

    private

    # Enter sends a friend request to the highlighted result. The query
    # is flushed first so the request targets the freshest results, and
    # focus is irrelevant -- the list always has a valid selection (and
    # each new query resets it to the top match).
    def enter_pressed
      flush_pending_search
      send_request
    end

    def focus_results_or_move(direction)
      flush_pending_search
      @focus = :results unless @results.empty?
      return if @focus == :input

      direction == :down ? @list.move_down : @list.move_up
    end

    # Called by SearchBox on every text mutation. Stores the query and a
    # debounce deadline; the actual HTTP request is deferred to #tick so
    # typing never stalls on the network. Blank queries clear results
    # immediately (no round-trip).
    def schedule_search(query)
      if query.strip.empty?
        @pending_query = nil
        apply_results([])
      else
        @pending_query = query
        @pending_scheduled_at = monotonic_seconds
      end
    end

    def flush_pending_search_if_ready
      return unless @pending_query && @pending_scheduled_at
      return unless monotonic_seconds - @pending_scheduled_at >= SEARCH_DEBOUNCE_S

      flush_pending_search
    end

    # Runs the pending search right now. Used by Enter/arrows so they act
    # on the freshest results instead of stale debounced state.
    def flush_pending_search
      query = @pending_query
      return unless query

      @pending_query = nil
      run_search(query)
    end

    def run_search(query)
      apply_results(search_service.search(query))
    rescue Network::ApiError, Network::ConnectionError, Network::TimeoutError
      apply_results([])
    end

    # Focus is left untouched here: a debounced search may complete while
    # the user is navigating the results list, and yanking focus back to
    # the input would break the navigation they were doing.
    #
    # A fresh (non-empty) result set resets the list selection to the top
    # match so Enter right after typing targets the current query's top
    # result instead of an index left over from a previous query.
    def apply_results(users)
      new_query_set = !@results.empty? || !users.empty?
      @results = users
      @list.items = users
      @list.reset_selection if new_query_set && !users.empty?
      mark_dirty
    end

    def send_request
      return if @results.empty?

      target = @list.selected
      return unless target

      search_service.send_friend_request(target.id)
      @popup = Popup.new('Friend request sent.', kind: :success)
    rescue Network::ApiError, Network::ConnectionError, Network::TimeoutError => e
      @popup = Popup.new(e.message, kind: :error)
    end

    def monotonic_seconds
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def search_service
      Services::SearchService.new(app.client)
    end
  end
end
