FactoryBot.define do
  factory :paged_list do
    chat
    user
    requested_by { user }
    list { "to_listen" }
  end
end
