# frozen_string_literal: true

require_relative 'screen'
require_relative 'widgets/menu'
require_relative 'widgets/status_bar'

module UI
  # Main menu shown after authentication.
  class HomeScreen < Screen
    OPTIONS = ['Chat with Contacts', 'Search Users', 'Chat with Stranger', 'Settings', 'Logout'].freeze

    def on_enter(**)
      @menu = Widgets::Menu.new(title: 'Ruby Chat', options: OPTIONS)
      @status = Widgets::StatusBar.new("↑↓ Navigate  Enter Select  q Quit  — logged in as #{app.session.username}")
      app.client.connect_socket! unless app.client.socket
    end

    def render(window)
      height, width = window.maxy, window.maxx
      box_width = 34
      @menu.draw(window, y: (height / 2) - 5, x: (width - box_width) / 2, width: box_width)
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
      when 'Chat with Contacts' then router.navigate_to(ContactsScreen)
      when 'Search Users' then router.navigate_to(SearchScreen)
      when 'Chat with Stranger' then router.navigate_to(StrangerScreen)
      when 'Settings' then nil # placeholder for future settings screen
      when 'Logout' then logout
      end
    end

    def logout
      Services::AuthService.new(app.client, app.session).logout
      app.client.disconnect_socket!
      router.replace_with(WelcomeScreen)
    end
  end
end
