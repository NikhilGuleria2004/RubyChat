# frozen_string_literal: true

require_relative 'screen'
require_relative 'widgets/chat_window'
require_relative 'widgets/input'
require_relative 'widgets/status_bar'
require_relative 'popup'
require_relative '../models/conversation'

module UI
  # Conversation view for a single contact. Loads history over REST,
  # then receives new messages live over the websocket without blocking
  # the input field.
  class ChatScreen < Screen
    def on_enter(contact:)
      @contact = contact
      @conversation = Models::Conversation.new(peer_id: contact.id, peer_username: contact.username)
      @chat_window = Widgets::ChatWindow.new
      @composer = Widgets::Input.new(placeholder: 'Type a message...', max_length: 2000)
      @status = Widgets::StatusBar.new('Enter Send  ↑ Edit Last  Esc Back  Ctrl+C Quit')
      @popup = nil
      load_history
      mark_dirty
    end

    def tick
      return unless app.client.socket

      app.client.socket.poll.each { |event| handle_socket_event(event) }
    end

    def render(window)
      height, width = window.maxy, window.maxx

      window.setpos(0, 2)
      window.attron(Curses::A_BOLD) { window.addstr(@contact.username) }
      window.setpos(1, 2)
      window.addstr('─' * (width - 4))

      @chat_window.update(@conversation, app.session.username, width - 4)
      @chat_window.draw(window, y: 2, x: 2, width: width - 4, height: height - 6)

      window.setpos(height - 4, 2)
      window.addstr('─' * (width - 4))
      window.setpos(height - 3, 2)
      window.addstr('> ')
      @composer.draw(window, y: height - 3, x: 4, width: width - 8, focused: true)

      @status.draw(window, row: height - 1, width: width)
      @popup&.draw(window, screen_width: width, screen_height: height)
    end

    def handle_key(key)
      if @popup
        @popup = nil
        return
      end

      case key
      when 27 then router.back
      when Curses::KEY_PPAGE then @chat_window.scroll_up(3)
      when Curses::KEY_NPAGE then @chat_window.scroll_down(3)
      when 10, 13, Curses::KEY_ENTER then send_message
      when Curses::KEY_UP then edit_last_message
      else
        @composer.handle_key(key)
      end
    end

    private

    def load_history
      message_service.history(@contact.id).each { |m| @conversation.add(m) }
      mark_dirty
    rescue Network::ApiError, Network::ConnectionError, Network::TimeoutError => e
      @popup = Popup.new(e.message, kind: :error)
      mark_dirty
    end

    def send_message
      body = @composer.value.strip
      return if body.empty?

      message = message_service.send_message(@contact.id, body)
      @conversation.add(message)
      @composer.clear
      mark_dirty
    end

    def edit_last_message
      return unless @composer.value.empty?

      last = @conversation.last_from(app.session.username)
      return unless last

      last.body.each_char { |c| @composer.handle_key(c) }
    end

    def handle_socket_event(event)
      return unless event[:type] == :message

      payload = event[:payload]
      return unless payload['conversation_id'] == @contact.id || payload['sender_id'] == @contact.id

      message = Models::Message.from_json(payload)
      if message.sender == app.session.username
        @conversation.replace_pending(message.id, message)
      else
        @conversation.add(message)
      end
      mark_dirty
    end

    def message_service
      Services::MessageService.new(app.client, app.session)
    end
  end
end
