# frozen_string_literal: true

# Owns the screen stack and mediates all navigation. Screens never
# instantiate one another directly -- they call `router.navigate_to`,
# `router.back`, or `router.quit`, keeping the UI layer decoupled.
class Router
  attr_reader :app, :current_screen

  def initialize(app)
    @app = app
    @stack = []
  end

  # Push a new screen onto the stack and make it active.
  def navigate_to(screen_class, **opts)
    @current_screen&.on_exit
    screen = screen_class.new(self)
    @stack.push(screen)
    @current_screen = screen
    screen.on_enter(**opts)
    screen
  end

  # Replace the current screen without growing the stack (e.g. after login,
  # so pressing Esc on Home doesn't go back to the login form).
  def replace_with(screen_class, **opts)
    @current_screen&.on_exit
    @stack.pop
    screen = screen_class.new(self)
    @stack.push(screen)
    @current_screen = screen
    screen.on_enter(**opts)
    screen
  end

  # Pop back to the previous screen, if any. Returns false at the root.
  def back
    return false if @stack.size <= 1

    @current_screen&.on_exit
    @stack.pop
    @current_screen = @stack.last
    @current_screen.on_enter
    true
  end

  def quit
    @app.stop!
  end

  def root?
    @stack.size <= 1
  end
end
