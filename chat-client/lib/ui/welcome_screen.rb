# frozen_string_literal: true

require_relative 'screen'
require_relative 'widgets/menu'
require_relative 'widgets/status_bar'

module UI
  # Shown on launch when no local session exists.
  class WelcomeScreen < Screen
    OPTIONS = ['Register', 'Login', 'Exit'].freeze

    def on_enter(**)
      @menu = Widgets::Menu.new(title: 'Welcome to Ruby Chat', options: OPTIONS)
      @status = Widgets::StatusBar.new('↑↓ Navigate  Enter Select  q Quit')
    end

    def render(window)
      height, width = window.maxy, window.maxx
      box_width = 34
      @menu.draw(window, y: (height / 2) - 4, x: (width - box_width) / 2, width: box_width)
      @status.draw(window, row: height - 1, width: width)
    end

    def handle_key(key)
      case key
      when Curses::KEY_UP then @menu.move_up
      when Curses::KEY_DOWN then @menu.move_down
      when 10, 13, Curses::KEY_ENTER then select_option
      when 'q'.ord then router.quit
      end
    end

    private

    def select_option
      case @menu.selected
      when 'Register' then router.navigate_to(RegisterScreen)
      when 'Login' then router.navigate_to(LoginScreen)
      when 'Exit' then router.quit
      end
    end
  end
end
