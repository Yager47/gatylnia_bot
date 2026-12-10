FactoryBot.define do
  factory :release do
    platform { "youtube_music" }
    sequence(:external_id) { |n| format("vid%08d", n) }
    kind { :song }
    url { "https://music.youtube.com/watch?v=#{external_id}" }

    trait :resolved do
      status { :resolved }
      artist { "Queen" }
      title { "Bohemian Rhapsody" }
    end

    trait :album do
      kind { :album }
      sequence(:external_id) { |n| format("OLAK5uy_album%08d", n) }
      url { "https://music.youtube.com/playlist?list=#{external_id}" }
    end

    # After :album when combined (:album, :apple_music): the later trait wins
    # the id and URL.
    trait :apple_music do
      platform { "apple_music" }
      sequence(:external_id) { |n| (1_500_000_000 + n).to_s }
      url { "https://music.apple.com/ua/#{kind.to_s == 'album' ? 'album' : 'song'}/#{external_id}" }
    end
  end
end
