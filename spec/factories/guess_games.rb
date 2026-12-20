FactoryBot.define do
  factory :guess_game do
    chat
    user
    release { association :release, :resolved, :album }
    review_text { "▒▒▒ звучить як космос, гітари як скло, а вокал десь з іншої кімнати" }
    option_release_ids { [ release.id, *create_list(:release, GuessGame::OPTIONS - 1, :resolved, :album).map(&:id) ] }
  end
end
