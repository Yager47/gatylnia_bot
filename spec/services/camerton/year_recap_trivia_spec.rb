require "rails_helper"

RSpec.describe Camerton::YearRecapTrivia do
  let(:chat) { create(:chat, camerton_enabled: true) }
  let(:olya) { create(:user) }
  let(:petro) { create(:user) }
  let(:data) { Camerton::YearRecapBuilder.new(chat: chat, year: 2026, now: Time.zone.local(2026, 12, 31, 11)).call }

  def shared(by: olya, at: Time.zone.local(2026, 3, 2, 12), scores: {}, **attributes)
    create(:release, :resolved, **attributes).tap do |release|
      share = create(:release_share, chat: chat, release: release, user: by, shared_at: at)
      scores.each do |user, score|
        review = create(:review, chat: chat, release: release, user: user, score: score)
        create(:review_message, review: review, release_share: share, sent_at: at + 1.hour)
      end
    end
  end

  it "has nothing to say about an empty year" do
    expect(data).to include("hours" => [], "years" => [], "top_new" => [], "bottom_new" => [], "trivia" => {})
  end

  it "finds the Kyiv hour each member shares the most in, from three shares" do
    [ 23, 23, 9, 14 ].each { |hour| shared(by: petro, at: Time.zone.local(2026, 7, 1, hour, 30)) }
    [ 8, 7, 8 ].each { |hour| shared(by: olya, at: Time.zone.local(2026, 1, 9, hour)) }
    2.times { shared(by: create(:user)) }

    expect(data["hours"]).to eq([
      { "user_id" => petro.id, "hour" => 23, "shares" => 2, "total" => 4 },
      { "user_id" => olya.id, "hour" => 8, "shares" => 2, "total" => 3 }
    ])
  end

  it "ranks what came out this year from two scores, good apart from the rest, history imports included" do
    good = shared(year: 2026, scores: { olya => 9, petro => 8 })
    fine = shared(year: 2026, kind: :album, scores: { olya => 6, petro => 6 })
    bad = shared(year: 2026, scores: { olya => 1, petro => 2 })
    meh = shared(year: 2026, scores: { olya => 5, petro => 6 })
    shared(year: 2026, scores: { olya => 10 })
    shared(year: 2025, scores: { olya => 10, petro => 10 })

    expect(data["top_new"].map { |row| row.values_at("release_id", "average") }).to eq([ [ good.id, 8.5 ], [ fine.id, 6.0 ] ])
    expect(data["bottom_new"].map { |row| row.values_at("release_id", "average") }).to eq([ [ bad.id, 1.5 ], [ meh.id, 5.5 ] ])
  end

  it "finds the release year each member shares the most of, leaving out the recap year and counting a re-share once" do
    [ 1994, 1994, 1997 ].each { |year| shared(by: olya, year: year) }
    again = shared(by: petro, year: 1997)
    [ olya, petro ].each { |user| create(:release_share, chat: chat, release: again, user: user, shared_at: Time.zone.local(2026, 5, 1)) }
    shared(by: petro, year: nil)
    [ 2026, 2026, 2026, 1997 ].each { |year| shared(by: petro, year: year) }

    expect(data["years"]).to eq([
      { "user_id" => petro.id, "year" => 1997, "releases" => 2 },
      { "user_id" => olya.id, "year" => 1994, "releases" => 2 }
    ])
  end

  it "collects the curiosities" do
    friday = Time.zone.local(2026, 3, 6, 12)
    shared(by: petro, at: friday, artist: "Miles Davis", year: 1959, styles: %w[Modal])
    shared(by: petro, at: friday, artist: "Low", year: 1994, styles: %w[Slowcore Shoegaze], scores: { olya => 5, petro => 6 })
    divisive = shared(by: olya, at: friday, artist: "LOW", year: 1999, styles: %w[Slowcore], scores: { olya => 2, petro => 9 })
    shared(by: olya, artist: "Unmatched", year: nil, styles: nil)

    expect(data["trivia"]).to eq(
      "decade" => { "decade" => 1990, "releases" => 2 },
      "artist_of_the_chat" => { "name" => "Low", "releases" => 2 },
      "style" => { "name" => "Slowcore", "releases" => 2 },
      "weekday" => { "weekday" => 5, "shares" => 3 },
      "record_day" => { "user_id" => petro.id, "date" => "2026-03-06", "shares" => 2 },
      "divisive" => { "release_id" => divisive.id, "low" => 2, "high" => 9 }
    )
  end

  it "calls nothing divisive when the scores are close" do
    shared(scores: { olya => 5, petro => 7 })

    expect(data["trivia"]).not_to have_key("divisive")
  end
end
