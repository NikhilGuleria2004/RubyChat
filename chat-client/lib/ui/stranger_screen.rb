# frozen_string_literal: true

require_relative 'screen'
require_relative 'widgets/chat_window'
require_relative 'widgets/input'
require_relative 'widgets/status_bar'
require_relative '../models/conversation'

module UI
  # Random-stranger matchmaking chat. Supports /next (skip to a new
  # stranger) and /leave (return home) commands typed into the composer.
  class StrangerScreen < Screen
    STATES = %i[connecting connected disconnected].freeze

    def on_enter(**)
      @state = :connecting
      @conversation = Models::Conversation.new(peer_id: nil, peer_username: 'Stranger')
      @chat_window = Widgets::ChatWindow.new
      @composer = Widgets::Input.new(placeholder: 'Type a message... (/next /leave)', max_length: 2000)
      @status = Widgets::StatusBar.new('/next New Stranger  /leave Home  Enter Send  Esc Back')
      stranger_service.find_stranger
      mark_dirty
    end

    def on_exit
      stranger_service.leave
    end

    def tick
      return unless app.client.socket

      app.client.socket.poll.each { |event| handle_socket_event(event) }
    end

    def render(window)
      height, width = window.maxy, window.maxx

      window.setpos(0, 2)
      window.attron(Curses::A_BOLD) { window.addstr('Stranger Chat') }
      window.setpos(1, 2)
      window.addstr(status_line)
      window.setpos(2, 2)
      window.addstr('─' * (width - 4))

      @chat_window.update(@conversation, app.session.username, width - 4)
      @chat_window.draw(window, y: 3, x: 2, width: width - 4, height: height - 7)

      window.setpos(height - 4, 2)
      window.addstr('─' * (width - 4))
      window.setpos(height - 3, 2)
      window.addstr('> ')
      @composer.draw(window, y: height - 3, x: 4, width: width - 8, focused: true)

      @status.draw(window, row: height - 1, width: width)
    end

    def handle_key(key)
      case key
      when 27 then router.back
      when Curses::KEY_PPAGE then @chat_window.scroll_up(3)
      when Curses::KEY_NPAGE then @chat_window.scroll_down(3)
      when 10, 13, Curses::KEY_ENTER then submit
      else
        @composer.handle_key(key)
      end
    end

    private

    def status_line
      case @state
      when :connecting then 'Finding stranger...'
      when :connected then 'Connected.'
      when :disconnected then 'Stranger disconnected. Press /next to find another.'
      end
    end

    def submit
      value = @composer.value.strip
      @composer.clear
      return if value.empty?

      case value
      when '/next' then next_stranger
      when '/leave' then router.back
      else
        send_chat_message(value)
      end
    end

    def next_stranger
      @conversation = Models::Conversation.new(peer_id: nil, peer_username: 'Stranger')
      @state = :connecting
      stranger_service.next_stranger
      mark_dirty
    end

    def send_chat_message(body)
      return unless @state == :connected

      stranger_service.send_message(body)
      @conversation.add(Models::Message.new(sender: app.session.username, body: body))
      mark_dirty
    end

    def handle_socket_event(event)
      case event[:type]
      when :message
        route_payload(event[:payload])
      end
    end

    def route_payload(payload)
      case payload['type']
      when 'stranger.matched'
        @state = :connected
      when 'stranger.message'
        @conversation.add(Models::Message.from_json(payload))
      when 'stranger.disconnected'
        @state = :disconnected
      end
      mark_dirty
    end

    def stranger_service
      Services::StrangerService.new(app.client)
    end
  end
end
