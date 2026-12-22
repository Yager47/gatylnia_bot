FactoryBot.define do
  factory :duel do
    chat
    challenger { association :user, chats: [ chat ] }
    opponent { association :user, chats: [ chat ] }
    stake { 300 }
    status { :offered }
    round { 1 }
    expires_at { 1.hour.from_now }
  end
end
