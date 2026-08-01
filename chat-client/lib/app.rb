# frozen_string_literal: true

require_relative 'termkit/curses_compat'

require_relative 'router'
require_relative 'storage/config'
require_relative 'storage/session'
require_relative 'network/client'

require_relative 'ui/screen'
require_relative 'ui/popup'
require_relative 'ui/welcome_screen'
require_relative 'ui/login_screen'
require_relative 'ui/register_screen'
require_relative 'ui/home_screen'
require_relative 'ui/contacts_screen'
require_relative 'ui/search_screen'
require_relative 'ui/stranger_screen'
require_relative 'ui/chat_screen'

require_relative 'services/auth_service'
require_relative 'services/message_service'
require_relative 'services/search_service'
require_relative 'services/stranger_service'

# Top-level application object: owns the curses screen lifecycle, global
# dependencies (config, session, network client) and the main input loop.
# Individual UI screens reach these through `router.app`.
class App
  attr_reader :config, :session, :client, :router

  # How often we poll for input / socket events. The old 100ms value
  # capped the whole UI at 10 FPS -- every draw, every websocket
  # message, and every keypress had at least 100ms baked-in latency.
  # 40ms keeps the loop cheap while making interaction feel instant.
  TICK_MS = 40

  def initialize
    @config = Storage::Config.load
    @session = Storage::Session.load
    @client = Network::Client.new(@config, @session)
    @router = Router.new(self)
    @running = false
  end

  def run
    setup_curses
    boot_initial_screen
    @running = true
    main_loop
  ensure
    teardown_curses
  end

  def stop!
    @running = false
  end

  private

  def setup_curses
    Curses.init_screen
    Curses.start_color if Curses.has_colors?
    Curses.curs_set(1)
    Curses.noecho
    Curses.raw
    Curses.stdscr.keypad(true)
    Curses.timeout = TICK_MS
    Curses.stdscr.nodelay = true
  end

  def teardown_curses
    Curses.close_screen
  rescue StandardError
    nil
  end

  def boot_initial_screen
    @last_rows, @last_cols = Curses.rows, Curses.cols
    if @session.authenticated?
      @router.navigate_to(UI::HomeScreen)
    else
      @router.navigate_to(UI::WelcomeScreen)
    end
  end

  def main_loop
    while @running
      key = normalize_key(Curses.getch)
      handle_global_key(key) if key

      screen = @router.current_screen
      screen&.tick
      dispatch_key(screen, key) if key

      # dispatch_key may have navigated (router.back / navigate_to /
      # replace_with), so re-read the active screen before rendering.
      screen = @router.current_screen

      redraw(screen) if key || repaint_required?(screen)
    end
  end

  # Steady-state frames (no keypress, no screen activity, no resize)
  # skip the render pass entirely instead of redrawing ~25x/sec. Screens
  # that mutate state asynchronously (e.g. ChatScreen polling websocket
  # events) call #mark_dirty to opt back in on the next frame.
  def repaint_required?(screen)
    size_changed? || (screen.respond_to?(:dirty?) && screen.dirty?)
  end

  def size_changed?
    prev_rows, prev_cols = @last_rows, @last_cols
    @last_rows, @last_cols = Curses.rows, Curses.cols
    !prev_rows.nil? && (prev_rows != @last_rows || prev_cols != @last_cols)
  end

  # The curses gem returns printable characters as a single-char String
  # and special keys (arrows, function keys...) as an Integer keycode.
  # Normalizing to Integer everywhere removes that ambiguity from every
  # screen and widget.
  def normalize_key(key)
    return key if key.nil? || key.is_a?(Integer)
    return key.ord if key.is_a?(String) && key.length == 1

    key
  end

  def handle_global_key(key)
    case key
    when 3 # Ctrl+C
      stop!
    when 12 # Ctrl+L
      Curses.clear
    end
  end

  def dispatch_key(screen, key)
    return unless screen
    return if [3, 12].include?(key)

    screen.handle_key(key)
  rescue StandardError => e
    # Never let a screen-level error crash the whole terminal session.
    log_error(e)
  end

  def redraw(screen)
    Curses.clear
    screen&.render(Curses.stdscr)
    screen&.mark_clean
    Curses.refresh
  end

  def log_error(error)
    File.open(File.join(Storage::Config::DIR, 'error.log'), 'a') do |f|
      f.puts("[#{Time.now}] #{error.class}: #{error.message}")
      f.puts(error.backtrace&.first(5))
    end
  rescue StandardError
    nil
  end
end
