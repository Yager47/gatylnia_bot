require "rails_helper"

RSpec.describe Camerton::Artists do
  let(:chat) { create(:chat, camerton_enabled: true) }

  def scored(artist, *scores, chat: self.chat)
    release = create(:release, :resolved, artist: artist, title: "Title")
    scores.each { |score| create(:review, chat: chat, release: release, score: score) }
    release
  end

  def artists
    described_class.new(chat: chat).text
  end

  it "ranks artists with two or more scored releases by the mean of their releases' averages" do
    scored("John Coltrane", 10, 10, 10, 10)
    scored("John Coltrane", 6)
    scored("Miles Davis", 9)
    scored("Miles Davis", 8, 8)
    scored("Lonely Star", 10)

    expect(artists).to eq(<<~TEXT.strip)
      🎤 Топ артистів (від 2 оцінених релізів):

      1. Miles Davis · 8.5 (2 релізи, 3 оцінки)
      2. John Coltrane · 8 (2 релізи, 5 оцінок)
    TEXT
  end

  it "treats spellings that differ only in case as one artist, ties going to more releases" do
    scored("Nirvana", 7)
    scored("NIRVANA", 7)
    3.times { scored("Pixies", 7) }

    expect(artists.lines.drop(2).map(&:strip)).to eq(
      [ "1. Pixies · 7 (3 релізи, 3 оцінки)", "2. NIRVANA · 7 (2 релізи, 2 оцінки)" ]
    )
  end

  it "shows the spelling most of the artist's releases use, whatever the collation" do
    scored("nirvana", 7)
    2.times { scored("Nirvana", 7) }
    scored("NIRVANA", 7)

    expect(artists).to include("1. Nirvana · 7 (4 релізи, 4 оцінки)")
  end

  it "ignores replies that weren't reviews, releases with no artist and other chats" do
    scored("Solo", 8)
    create(:review, chat: chat, release: create(:release, :resolved, artist: "Solo"), score: nil)
    2.times { create(:review, chat: chat, release: create(:release), score: 9) }
    other_chat = create(:chat)
    2.times { scored("Elsewhere", 9, chat: other_chat) }

    expect(artists).to eq("🎤 Артисти:\n\nПоки нема артистів з 2 і більше оціненими релізами.")
  end

  it "shows fifteen artists at most in one query" do
    16.times { |index| 2.times { scored("Artist #{index}", 7) } }

    queries = 0
    counter = ->(*, payload) { queries += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
    text = ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { artists }

    expect(text.lines.count { |line| line.match?(/\A\d+\. /) }).to eq(15)
    expect(queries).to eq(1)
  end
end
