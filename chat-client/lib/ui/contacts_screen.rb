# frozen_string_literal: true

require_relative 'screen'
require_relative 'widgets/list'
require_relative 'widgets/status_bar'
require_relative 'popup'

module UI
  # Lists the user's contacts; Enter opens a ChatScreen conversation.
  class ContactsScreen < Screen
    def on_enter(**)
      @status = Widgets::StatusBar.new('↑↓ Navigate  Enter Open Chat  Esc Back')
      @popup = nil
      @loading = true
      @list = nil
      load_contacts
    end

    def render(window)
      height, width = window.maxy, window.maxx

      window.setpos(1, 2)
      window.attron(Curses::A_BOLD) { window.addstr('Contacts') }

      if @loading
        window.setpos(3, 2)
        window.addstr('Loading contacts...')
      elsif @contacts.empty?
        window.setpos(3, 2)
        window.addstr('No contacts yet. Add some from Search Users.')
      else
        @list.draw(window, y: 3, x: 2, width: width - 4, height: height - 5)
      end

      @status.draw(window, row: height - 1, width: width)
      @popup&.draw(window, screen_width: width, screen_height: height)
    end

    def handle_key(key)
      if @popup
        @popup = nil
        return
      end

      case key
      when Curses::KEY_UP then @list&.move_up
      when Curses::KEY_DOWN then @list&.move_down
      when 10, 13, Curses::KEY_ENTER then open_selected
      when 27 then router.back
      end
    end

    private

    def load_contacts
      @contacts = message_service.contacts
      @list = Widgets::List.new(items: @contacts) { |c| contact_label(c) }
    rescue Network::ApiError, Network::ConnectionError, Network::TimeoutError => e
      @contacts = []
      @popup = Popup.new(e.message, kind: :error)
    ensure
      @loading = false
    end

    def contact_label(contact)
      status = contact.online? ? '●' : '○'
      unread = contact.unread? ? " (#{contact.unread_count})" : ''
      "#{status} #{contact.username}#{unread}"
    end

    def open_selected
      contact = @list&.selected
      return unless contact

      router.navigate_to(ChatScreen, contact: contact)
    end

    def message_service
      Services::MessageService.new(app.client, app.session)
    end
  end
end
