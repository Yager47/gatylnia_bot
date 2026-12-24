require "rails_helper"

RSpec.describe Camerton::YearRecapBuilder do
  subject(:data) { described_class.new(chat: chat, year: 2026, now: now).call }

  let(:now) { Time.zone.local(2026, 12, 31, 11) }
  let(:chat) { create(:chat, camerton_enabled: true) }
  let(:olya) { create(:user, username: "olya") }
  let(:petro) { create(:user, username: "petro") }
  let(:ivan) { create(:user, username: "ivan") }

  def release(artist: "Queen", title: "Song #{SecureRandom.hex(2)}", kind: :song, styles: nil)
    create(:release, :resolved, kind: kind, artist: artist, title: title, styles: styles)
  end

  # A live share: announced, as every share since Camerton went live is.
  def share(release, by:, at: Time.zone.local(2026, 11, 1, 12), live: true)
    create(:release_share, chat: chat, release: release, user: by, shared_at: at, announced_at: (at if live))
  end

  # A scored review from Telegram, dated by its first message.
  def review(release, by:, score:, at: Time.zone.local(2026, 11, 2, 12), summary: nil, share: nil)
    share ||= chat.release_shares.find_by(release: release) || share(release, by: by, at: at - 1.hour)
    create(:review, chat: chat, release: release, user: by, score: score, summary: summary, scored_at: at).tap do |review|
      create(:review_message, review: review, release_share: share, sent_at: at)
    end
  end

  def member(user)
    data.fetch("members").find { |row| row["user_id"] == user.id }
  end

  def award(code)
    data.fetch("awards").find { |row| row["code"] == code }
  end

  it "is plain JSON, so it can be stored as built" do
    review(release, by: olya, score: 8)

    expect(JSON.parse(data.to_json)).to eq(data)
    expect(data).to include("year" => 2026, "built_at" => now.iso8601)
  end

  describe "what's prepared ahead" do
    let(:discussions) { [ { "place" => 1, "topic" => "Матриця" } ] }
    let(:earlier) do
      { "funniest" => [ { "chat_id" => chat.id, "at" => "2026-03-08T12:00:00+02:00", "user_id" => olya.id, "author_name" => nil,
                          "messages" => [ { "text" => "жарт" } ], "letters" => 6, "laughs" => [ { "user_id" => petro.id, "text" => "ахахах" } ] } ] }
    end

    it "takes the saved discussions and earlier laughs, and keeps them for the next run" do
      YearRecap.record!(chat, 2026, { "discussions" => discussions, "earlier" => earlier, "totals" => "old" })

      expect(data).to include("discussions" => discussions, "earlier" => earlier, "funniest" => earlier["funniest"], "clips" => [])
      expect(data["totals"]).to include("shares" => 0)
    end

    it "adds the підор messages since the saved ones" do
      YearRecap.record!(chat, 2026, { "name_calling" => { "until" => "2026-12-24T12:00:00+02:00", "days" => { "2026-05-01" => 3 } } })
      create(:message, chat: chat, user: olya, content: "підор", created_at: Time.zone.local(2026, 12, 24, 11))
      create(:message, chat: chat, user: olya, content: "ну підори", created_at: Time.zone.local(2026, 12, 25))
      create(:message, chat: chat, user: olya, content: "підорожник", created_at: Time.zone.local(2026, 12, 25))

      expect(data["name_calling"]).to include("days" => { "2026-05-01" => 3, "2026-12-25" => 1 }, "everyone" => 1, "pairs" => [])
    end

    it "takes nothing from another year or chat" do
      YearRecap.record!(chat, 2025, { "discussions" => discussions })
      YearRecap.record!(create(:chat), 2026, { "discussions" => discussions })

      expect(data).not_to include("discussions", "earlier")
    end
  end

  describe "the year" do
    it "counts only reviews first sent in the year, in Kyiv time, up to now" do
      review(release, by: olya, score: 8, at: Time.zone.local(2026, 1, 1, 0, 30))
      review(release, by: olya, score: 2, at: Time.zone.local(2025, 12, 31, 23, 30))
      review(release, by: olya, score: 2, at: now + 1.hour)

      expect(data.dig("totals", "scores")).to eq(1)
      expect(member(olya)).to include("scores" => 1, "average" => 8.0)
    end

    it "leaves out scores from a ratings file: they have no messages, so no date" do
      review(release, by: olya, score: 8)
      create(:review, chat: chat, release: release, user: petro, score: 1, source: :spreadsheet, scored_at: now - 1.day)

      expect(data.dig("totals", "scores")).to eq(1)
      expect(member(petro)).to be_nil
    end

    it "leaves out other chats" do
      other = create(:chat)
      shared = create(:release_share, chat: other, release: release, user: olya, shared_at: now - 1.day)
      reviewed = create(:review, chat: other, release: shared.release, user: olya, score: 5)
      create(:review_message, review: reviewed, release_share: shared, sent_at: now - 1.day)

      expect(data.dig("totals", "scores")).to eq(0)
      expect(data.fetch("members")).to be_empty
    end
  end

  describe "totals" do
    it "counts the year's shares, history imports included, and their releases by kind" do
      album = release(kind: :album)
      song = release
      share(album, by: olya, at: Time.zone.local(2026, 3, 1), live: false)
      share(song, by: olya, at: Time.zone.local(2026, 10, 20))
      share(song, by: petro, at: Time.zone.local(2026, 10, 21))
      share(release, by: petro, at: Time.zone.local(2025, 12, 1))

      expect(data.fetch("totals")).to include("shares" => 3, "releases" => 2, "albums" => 1, "songs" => 1)
      expect(data.dig("totals", "busiest_month")).to eq("month" => 10, "shares" => 2)
    end

    it "counts scores, people and the chat average" do
      review(release, by: olya, score: 8)
      review(release, by: petro, score: 5)

      expect(data.fetch("totals")).to include("scores" => 2, "people" => 2, "average" => 6.5)
    end

    it "has no busiest month without shares" do
      expect(data.dig("totals", "busiest_month")).to be_nil
    end
  end

  describe "top and bottom" do
    def scored(score_a, score_b, live: true, kind: :song)
      release(kind: kind).tap do |shared|
        first = share(shared, by: ivan, live: live)
        review(shared, by: olya, score: score_a, share: first)
        review(shared, by: petro, score: score_b, share: first)
      end
    end

    it "ranks live shares with at least two scores, best and worst first" do
      great = scored(10, 9)
      fine = scored(7, 6)
      awful = scored(2, 1)

      expect(data.fetch("top_songs").pluck("release_id")).to eq([ great.id, fine.id, awful.id ])
      expect(data.fetch("top_songs").first).to eq("release_id" => great.id, "average" => 9.5, "scores" => 2)
      expect(data.fetch("bottom_songs")).to be_empty
    end

    it "ranks songs and albums apart" do
      song = scored(9, 9)
      album = scored(3, 3, kind: :album)
      other_album = scored(5, 4, kind: :album)

      expect(data.fetch("top_songs").pluck("release_id")).to eq([ song.id ])
      expect(data.fetch("top_albums").pluck("release_id")).to eq([ other_album.id, album.id ])
      expect(data.fetch("bottom_albums")).to be_empty
    end

    it "leaves out releases from a member's ratings file, in the year's new music too" do
      from_file, best, awful = [ scored(10, 10), scored(9, 9), scored(1, 2) ]
      [ from_file, best ].each { |release| release.update!(year: 2026) }
      create(:review, chat: chat, release: from_file, user: ivan, score: 3, source: :spreadsheet, scored_at: now - 1.day)
      create(:review, chat: chat, release: awful, user: ivan, score: 3, source: :spreadsheet, scored_at: now - 1.day)
      create(:review, chat: create(:chat), release: best, user: ivan, score: 3, source: :spreadsheet, scored_at: now - 1.day)

      expect(data.fetch("top_songs").pluck("release_id")).to eq([ best.id ])
      expect(data.fetch("top_new").pluck("release_id")).to eq([ best.id ])
      expect(data.fetch("bottom_songs")).to be_empty
    end

    it "keeps the bottom apart from the top" do
      releases = Array.new(12) { |index| scored(10 - (index % 10), 1) }

      top = data.fetch("top_songs").pluck("release_id")
      bottom = data.fetch("bottom_songs").pluck("release_id")
      expect(top.size).to eq(10)
      expect(bottom).to eq([ releases[9].id, releases[8].id ])
      expect(top & bottom).to be_empty
    end

    it "keeps the bottom to mid and bad releases, under 6" do
      scored(10, 10)
      scored(10, 9)
      scored(8, 8)
      scored(6, 6)
      mid = scored(6, 5)
      awful = scored(2, 1)
      stub_const("Camerton::YearRecapBuilder::LIMIT", 3)

      expect(data.fetch("bottom_songs").pluck("release_id")).to eq([ awful.id, mid.id ])
    end

    it "leaves out releases only shared in a history import" do
      scored(10, 10, live: false)

      expect(data.fetch("top_songs")).to be_empty
    end

    it "leaves out releases with one score, and ratings-file scores" do
      shared = release
      share(shared, by: ivan)
      review(shared, by: olya, score: 9)
      create(:review, chat: chat, release: shared, user: petro, score: 9, source: :spreadsheet)

      expect(data.fetch("top_songs")).to be_empty
    end
  end

  describe "awards" do
    it "names the year's best sharer by the average their releases got" do
      2.times { review(share(release, by: olya).release, by: petro, score: 9) }
      2.times { review(share(release, by: petro).release, by: olya, score: 4) }

      expect(award("sharer")).to eq("code" => "sharer", "user_ids" => [ olya.id ], "value" => 9.0)
    end

    it "names the critic with the most scores, ties shared" do
      2.times { review(release, by: olya, score: 7) }
      2.times { review(release, by: petro, score: 7) }
      review(release, by: ivan, score: 7)

      expect(award("critic")).to eq("code" => "critic", "user_ids" => [ olya.id, petro.id ], "value" => 2)
    end

    it "names the grumbler with the most 1–3 scores" do
      2.times { review(release, by: olya, score: 2) }
      review(release, by: petro, score: 3)

      expect(award("grumbler")).to include("user_ids" => [ olya.id ], "value" => 2)
    end

    it "names the turncoat with the most score changes in the year" do
      changes = review(release, by: olya, score: 7).score_changes
      changes.create!(from_score: 3, to_score: 7, changed_at: now - 1.day)
      changes.create!(from_score: 9, to_score: 3, changed_at: Time.zone.local(2025, 6, 1))

      expect(award("turncoat")).to include("user_ids" => [ olya.id ], "value" => 1)
    end

    it "names the archaeologist with the most late reviews of others' live shares" do
      old = share(release, by: petro, at: Time.zone.local(2026, 5, 1))
      review(old.release, by: olya, score: 6, share: old, at: Time.zone.local(2026, 6, 1))

      expect(award("archaeologist")).to include("user_ids" => [ olya.id ], "value" => 1)
    end

    it "leaves out awards nobody qualifies for" do
      review(release, by: olya, score: 8)

      expect(data.fetch("awards").pluck("code")).to eq(%w[critic])
    end
  end

  describe "members" do
    it "lists everyone who scored something, most scores first" do
      review(release, by: petro, score: 5)
      2.times { review(release, by: olya, score: 5) }

      expect(data.fetch("members").pluck("user_id")).to eq([ olya.id, petro.id ])
    end

    it "counts each score from 1 to 10" do
      [ 10, 10, 1, 7 ].each { |score| review(release, by: olya, score: score) }

      expect(member(olya)["score_counts"]).to eq([ 1, 0, 0, 0, 0, 0, 1, 0, 0, 2 ])
    end

    it "picks the favourite and the most hated, earlier first on a tie" do
      loved = release
      review(loved, by: olya, score: 10, summary: "шедевр", at: Time.zone.local(2026, 3, 1))
      review(release, by: olya, score: 10, at: Time.zone.local(2026, 4, 1))
      hated = release
      review(hated, by: olya, score: 1, summary: "жах", at: Time.zone.local(2026, 5, 1))

      expect(member(olya)["favourite"]).to eq("release_id" => loved.id, "score" => 10, "summary" => "шедевр")
      expect(member(olya)["hated"]).to eq("release_id" => hated.id, "score" => 1, "summary" => "жах")
    end

    it "has no most hated when everything got the same score" do
      2.times { review(release, by: olya, score: 7) }

      expect(member(olya)["hated"]).to be_nil
    end

    it "finds the top artist, in any case, from two reviews" do
      review(release(artist: "Burial"), by: olya, score: 9)
      review(release(artist: "burial"), by: olya, score: 7)
      review(release(artist: "Queen"), by: olya, score: 10)

      expect(member(olya)["top_artist"]).to eq("name" => "Burial", "scores" => 2, "average" => 8.0)
    end

    it "finds the top three Discogs styles from two reviews each, alphabetical on a tie" do
      review(release(styles: %w[Techno Jazz Dubstep Ambient]), by: olya, score: 9)
      review(release(styles: %w[Techno Jazz Dubstep Ambient]), by: olya, score: 7)
      review(release(styles: %w[Jazz Dubstep Noise]), by: olya, score: 7)

      expect(member(olya)["top_styles"]).to eq([
        { "name" => "Dubstep", "scores" => 3 }, { "name" => "Jazz", "scores" => 3 }, { "name" => "Ambient", "scores" => 2 }
      ])
    end

    it "has no top artist or styles without two reviews of one" do
      review(release(artist: "Burial", styles: %w[Dubstep]), by: olya, score: 9)

      expect(member(olya)).to include("top_artist" => nil, "top_styles" => [])
    end

    it "finds the longest run of Kyiv days with a review, from three days" do
      [ 1, 2, 3, 4, 10, 11 ].each { |day| review(release, by: olya, score: 7, at: Time.zone.local(2026, 7, day, 23, 30)) }
      review(release, by: petro, score: 7, at: Time.zone.local(2026, 7, 1, 12))

      expect(member(olya)["longest_streak"]).to eq("days" => 4, "from" => "2026-07-01", "to" => "2026-07-04")
      expect(member(petro)["longest_streak"]).to be_nil
    end

    it "counts the year's active achievements and names the rarest" do
      review(release, by: olya, score: 7)
      review(release, by: petro, score: 7)
      create(:achievement, chat: chat, user: olya, code: "song_marathon", period: "2026-10", awarded_at: now - 1.month)
      create(:achievement, chat: chat, user: petro, code: "song_marathon", period: "2026-10", awarded_at: now - 1.month)
      create(:achievement, chat: chat, user: olya, code: "grumbler", period: "2026-11", awarded_at: now - 1.day)
      create(:achievement, chat: chat, user: olya, code: "lightning", period: "2026-W40", awarded_at: now - 1.day, revoked_at: now)
      create(:achievement, chat: chat, user: olya, code: "rescuer", period: "2025-W40", awarded_at: Time.zone.local(2025, 10, 1))

      expect(member(olya)["achievements"]).to eq("count" => 2, "rarest_code" => "grumbler")
      expect(member(petro)["achievements"]).to eq("count" => 1, "rarest_code" => "song_marathon")
    end

    it "finds the biggest change of mind in the year" do
      flipped = release
      changes = review(flipped, by: olya, score: 9).score_changes
      changes.create!(from_score: 6, to_score: 7, changed_at: now - 2.days)
      changes.create!(from_score: 7, to_score: 3, changed_at: now - 1.day)
      changes.create!(from_score: 1, to_score: 10, changed_at: Time.zone.local(2025, 6, 1))

      expect(member(olya)["change_of_mind"]).to eq("release_id" => flipped.id, "from" => 7, "to" => 3)
    end

    it "has no change of mind under two points" do
      review(release, by: olya, score: 8).score_changes.create!(from_score: 9, to_score: 8, changed_at: now - 1.day)

      expect(member(olya)["change_of_mind"]).to be_nil
    end

    it "finds the member's best-loved share by the others' scores" do
      loved = share(release, by: olya)
      meh = share(release, by: olya)
      review(loved.release, by: olya, score: 1, share: loved)
      review(loved.release, by: petro, score: 9, share: loved)
      review(meh.release, by: petro, score: 6, share: meh)
      review(meh.release, by: ivan, score: 6, share: meh)

      expect(member(olya)["best_share"]).to eq("release_id" => loved.release_id, "average" => 9.0, "scores" => 1)
      expect(member(petro)["best_share"]).to be_nil
    end
  end
end
