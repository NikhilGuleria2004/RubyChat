# frozen_string_literal: true

require_relative 'screen'
require_relative 'widgets/input'
require_relative 'widgets/status_bar'
require_relative 'popup'

module UI
  # Username + password login form.
  class LoginScreen < Screen
    FIELDS = %i[username password].freeze

    def on_enter(**)
      @inputs = {
        username: Widgets::Input.new(placeholder: 'Username'),
        password: Widgets::Input.new(placeholder: 'Password', masked: true)
      }
      @focus = 0
      @status = Widgets::StatusBar.new('Tab Switch Field  Enter Submit  Esc Back')
      @popup = nil
      @submitting = false
    end

    def render(window)
      height, width = window.maxy, window.maxx
      box_x = (width - 40) / 2
      box_y = (height / 2) - 5

      window.setpos(box_y, box_x)
      window.attron(Curses::A_BOLD) { window.addstr('Log In') }

      draw_field(window, box_y + 2, box_x, 'Username:', :username)
      draw_field(window, box_y + 5, box_x, 'Password:', :password)

      window.setpos(box_y + 8, box_x)
      window.addstr(@submitting ? 'Logging in...' : '')

      @status.draw(window, row: height - 1, width: width)
      @popup&.draw(window, screen_width: width, screen_height: height)
    end

    def handle_key(key)
      if @popup
        @popup = nil
        return
      end

      case key
      when 9, Curses::KEY_BTAB then @focus = (@focus + 1) % FIELDS.size
      when Curses::KEY_UP then @focus = (@focus - 1) % FIELDS.size
      when Curses::KEY_DOWN then @focus = (@focus + 1) % FIELDS.size
      when 27 then router.back
      when 10, 13, Curses::KEY_ENTER then submit
      else
        @inputs[FIELDS[@focus]].handle_key(key)
      end
    end

    private

    def draw_field(window, y, x, label, field)
      window.setpos(y, x)
      window.addstr(label)
      focused = FIELDS[@focus] == field
      window.attron(Curses::A_UNDERLINE) if focused
      @inputs[field].draw(window, y: y + 1, x: x, width: 36, focused: focused)
      window.attroff(Curses::A_UNDERLINE) if focused
    end

    def submit
      @submitting = true
      auth_service.login(
        username: @inputs[:username].value,
        password: @inputs[:password].value
      )
      router.replace_with(HomeScreen)
    rescue Services::AuthService::ValidationError, Network::ApiError => e
      @popup = Popup.new(e.message, kind: :error)
    rescue Network::ConnectionError, Network::TimeoutError => e
      @popup = Popup.new(e.message, kind: :error)
    ensure
      @submitting = false
    end

    def auth_service
      Services::AuthService.new(app.client, app.session)
    end
  end
end
