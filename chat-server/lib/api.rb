# frozen_string_literal: true

require 'sinatra/base'
require 'json'

# REST surface consumed by the client's Network::Api. Every route lives
# under /api/v1 to match config/default.json's api_base_url. All
# responses are JSON; errors are raised as Errors::ApiError subclasses
# and rendered uniformly by the `error Errors::ApiError` handler below.
class Api < Sinatra::Base
  set :show_exceptions, false
  set :raise_errors, false
  set :dump_errors, false

  before do
    content_type :json
  end

  post '/api/v1/auth/register' do
    body = parsed_body
    render_json Services::AuthService.register(username: body['username'], password: body['password'])
  end

  post '/api/v1/auth/login' do
    body = parsed_body
    render_json Services::AuthService.login(username: body['username'], password: body['password'])
  end

  post '/api/v1/auth/logout' do
    Services::AuthService.logout(bearer_token)
    render_json({})
  end

  get '/api/v1/contacts' do
    render_json({ 'contacts' => AppState.contacts.list(current_user!) })
  end

  get '/api/v1/contacts/:id/messages' do
    user = current_user!
    peer_id = Integer(params[:id], exception: false)
    raise Errors::NotFound, 'User not found.' unless peer_id

    AppState.contacts.mark_read(user.id, peer_id)
    render_json({ 'messages' => AppState.messaging.history(user, peer_id) })
  end

  get '/api/v1/users/search' do
    user = current_user!
    render_json({ 'users' => AppState.search.search(params[:q], excluding: user.id) })
  end

  post '/api/v1/friend_requests' do
    user = current_user!
    target_id = Integer(parsed_body['user_id'], exception: false)
    raise Errors::BadRequest, 'user_id is required.' unless target_id
    raise Errors::NotFound, 'User not found.' unless UserRecord[target_id]

    AppState.contacts.add_mutual(user.id, target_id)
    render_json({ 'status' => 'sent' })
  end

  error Errors::ApiError do
    error_response(env['sinatra.error'])
  end

  error 404 do
    render_json({ 'error' => 'Not found.' })
  end

  error do
    error = env['sinatra.error']
    warn "[api] #{error.class}: #{error&.message}"
    status 500
    render_json({ 'error' => 'Internal server error.' })
  end

  private

  def parsed_body
    request.body.rewind
    raw = request.body.read
    return {} if raw.to_s.strip.empty?

    JSON.parse(raw)
  rescue JSON::ParserError
    raise Errors::BadRequest, 'Invalid JSON body.'
  end

  def bearer_token
    header = request.env['HTTP_AUTHORIZATION'].to_s
    header.start_with?('Bearer ') ? header.sub('Bearer ', '') : nil
  end

  def current_user!
    user = Services::AuthService.authenticate(bearer_token)
    raise Errors::Unauthorized, 'Authentication required.' unless user

    user
  end

  def error_response(error)
    status error.status
    render_json({ 'error' => error.message })
  end

  def render_json(data)
    JSON.generate(data)
  end
end
