# frozen_string_literal: true

module UI
  # Base class every screen inherits from. A screen knows how to render
  # itself into a curses window and how to react to a keypress. Screens
  # never instantiate other screens directly -- navigation always goes
  # through the Router.
  class Screen
    attr_reader :router

    def initialize(router)
      @router = router
      @dirty = true # first render after entering must always happen
    end

    # Called every time the screen becomes the active screen.
    def on_enter(**) = mark_dirty

    # Called every time the screen stops being the active screen.
    def on_exit; end

    # Called on every event-loop tick regardless of whether a key was
    # pressed, so screens can poll sockets etc.
    def tick; end

    # True when the screen changed state and needs a repaint. The main
    # loop skips the expensive render pass unless a key was pressed or
    # this returns true; screens that mutate asynchronously (e.g. via
    # websocket events in #tick) call #mark_dirty to update immediately.
    def dirty? = @dirty

    # Clears the dirty flag; App calls this after each render pass so
    # steady-state frames can skip repainting entirely.
    def mark_clean
      @dirty = false
    end

    # Draw the screen into the given curses window. Must be implemented.
    def render(window)
      raise NotImplementedError, "#{self.class} must implement #render"
    end

    # Handle a single keypress. Must be implemented.
    def handle_key(key)
      raise NotImplementedError, "#{self.class} must implement #handle_key"
    end

    protected

    def app = router.app

    def mark_dirty
      @dirty = true
    end
  end
end
