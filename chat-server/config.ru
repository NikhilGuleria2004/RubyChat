# frozen_string_literal: true

require_relative 'lib/db'
require_relative 'lib/errors'

require_relative 'lib/models/user_record'
require_relative 'lib/models/session_record'
require_relative 'lib/models/contact_record'
require_relative 'lib/models/message_record'

require_relative 'lib/realtime/connection_registry'
require_relative 'lib/realtime/matchmaker'

require_relative 'lib/services/auth_service'
require_relative 'lib/services/contacts_service'
require_relative 'lib/services/messaging_service'
require_relative 'lib/services/search_service'

require_relative 'lib/app_state'

require_relative 'lib/realtime/websocket_handler'
require_relative 'lib/api'
require_relative 'lib/server_app'

run ServerApp.new
