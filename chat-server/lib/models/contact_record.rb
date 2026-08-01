# frozen_string_literal: true

require 'sequel'

# A directed "user_id considers contact_id a contact" link. Friend
# requests are auto-accepted (see Services::ContactsService#add_mutual),
# so a successful request always creates the link in both directions.
class ContactRecord < Sequel::Model(:contacts)
  many_to_one :user, class: 'UserRecord', key: :user_id
  many_to_one :contact, class: 'UserRecord', key: :contact_id
end
