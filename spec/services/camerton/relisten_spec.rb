require "rails_helper"

RSpec.describe Camerton::Relisten do
  let(:chat) { create(:chat, telegram_id: "-1001234567890", camerton_enabled: true) }
  let(:me) { create(:user) }

  def scored(title, score, kind: :album, user: me, chat: self.chat, year: nil, message_id: nil)
    release = create(:release, kind, status: :resolved, artist: "Idles", title: title, year: year)
    create(:release_share, chat: chat, release: release, telegram_message_id: message_id) if message_id
    create(:review, chat: chat, release: release, user: user, score: score)
    release
  end

  def text(kind: nil, random: Random.new(1))
    described_class.new(chat: chat, user: me, kind: kind, random: random).text
  end

  def listed_titles(reply)
    reply.scan(%r{Idles — ([^<]+)</a>}).flatten
  end

  it "lists all of the member's releases scored 8 to 10 when there are 10 or fewer, best first" do
    scored("Brutalism", 8, year: 2017, message_id: 10)
    scored("Joy as an Act of Resistance", 10, year: 2018, message_id: 11)
    scored("Crawler", 9, message_id: 12)

    expect(text).to eq(<<~TEXT.strip)
      🔁 Що переслухати: 3 релізи з оцінкою 8–10

      1. <a href="https://t.me/c/1234567890/11">💿 Idles — Joy as an Act of Resistance</a>, 2018 · 10
      2. <a href="https://t.me/c/1234567890/12">💿 Idles — Crawler</a> · 9
      3. <a href="https://t.me/c/1234567890/10">💿 Idles — Brutalism</a>, 2017 · 8
    TEXT
  end

  it "picks 10 at random when there are more, still best first" do
    15.times { |n| scored("Album #{n}", 8 + (n % 3)) }

    first = text(random: Random.new(1))
    second = text(random: Random.new(2))

    expect(first).to start_with("🔁 Що переслухати: 10 випадкових релізів із 15 з оцінкою 8–10\n\n")
    expect(text(kind: "album")).to start_with("🔁 Що переслухати (альбоми): 10 випадкових альбомів із 15 з оцінкою 8–10\n\n")
    expect(listed_titles(first).size).to eq(10)
    expect(listed_titles(first).uniq.size).to eq(10)
    expect(listed_titles(first).to_set).not_to eq(listed_titles(second).to_set)
    expect(first.scan(/ · (\d+)$/).flatten.map(&:to_i)).to eq(first.scan(/ · (\d+)$/).flatten.map(&:to_i).sort.reverse)
  end

  it "leaves out lower scores, replies that weren't reviews, other members and other chats" do
    scored("Kept", 8)
    scored("Seven", 7)
    scored("Not a review", nil)
    scored("Someone else's", 10, user: create(:user))
    scored("Another chat", 10, chat: create(:chat))

    expect(listed_titles(text)).to eq([ "Kept" ])
  end

  it "links a release never shared here to its platform" do
    release = scored("Imported", 8)

    expect(text).to include(%(<a href="#{release.url}">💿 Idles — Imported</a>))
  end

  it "keeps only albums or only songs" do
    scored("An Album", 9)
    scored("A Song", 9, kind: :song)

    albums = text(kind: "album")

    expect(albums).to start_with("🔁 Що переслухати (альбоми): 1 альбом з оцінкою 8–10").and include("An Album")
    expect(albums).not_to include("A Song")
    expect(text(kind: "song")).to start_with("🔁 Що переслухати (пісні): 1 пісня з оцінкою 8–10")
  end

  it "says so when there is nothing to list" do
    scored("Seven", 7)

    expect(text).to eq("🔁 Ще нема релізів з оцінкою 8–10.")
    expect(text(kind: "song")).to eq("🔁 Ще нема пісень з оцінкою 8–10.")
  end
end
