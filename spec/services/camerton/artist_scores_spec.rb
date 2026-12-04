require "rails_helper"

RSpec.describe Camerton::ArtistScores do
  let(:chat) { create(:chat, telegram_id: "-1001234567890", camerton_enabled: true) }

  def scored(title, *scores, artist: "John Coltrane", kind: :song, year: nil, chat: self.chat, message_id: nil)
    release = create(:release, kind, status: :resolved, artist: artist, title: title, year: year)
    create(:release_share, chat: chat, release: release, telegram_message_id: message_id) if message_id
    scores.each { |score| create(:review, chat: chat, release: release, score: score) }
    release
  end

  def messages(artist = "coltrane", kind: nil, user: nil)
    described_class.new(chat: chat, artist: artist, kind: kind, user: user).messages
  end

  # The reply when it fits in one message.
  def artist_scores(artist = "coltrane", kind: nil, user: nil)
    messages(artist, kind: kind, user: user).sole
  end

  def numbers(message)
    message.lines.filter_map { |line| line[/\A(\d+)\. /, 1]&.to_i }
  end

  it "lists every scored release by the artist, best average first, linking only the name and adding the year" do
    scored("Blue Train", 8, 9, kind: :album, year: 1957, message_id: 10)
    scored("A Love Supreme", 10, 9, 9, kind: :album, year: 1965, message_id: 11)
    scored("My One and Only Love", 7, artist: "John Coltrane & Johnny Hartman", message_id: 12)

    expect(artist_scores).to eq(<<~TEXT.strip)
      🎤 Оцінки «coltrane»: 3 релізи, середня 8.3

      1. <a href="https://t.me/c/1234567890/11">💿 John Coltrane — A Love Supreme</a>, 1965 · 9.3 (3 оцінки)
      2. <a href="https://t.me/c/1234567890/10">💿 John Coltrane — Blue Train</a>, 1957 · 8.5 (2 оцінки)
      3. <a href="https://t.me/c/1234567890/12">🎵 John Coltrane &amp; Johnny Hartman — My One and Only Love</a> · 7 (1 оцінка)
    TEXT
  end

  it "matches any part of the name in any case" do
    scored("Giant Steps", 9, message_id: 1)

    expect(artist_scores("JOHN coltr")).to include("Giant Steps")
  end

  it "limits to albums or songs, counting them by that name" do
    scored("Blue Train", 8, kind: :album, message_id: 1)
    scored("Giant Steps", 9, message_id: 2)
    scored("Naima", 7, message_id: 3)

    expect(artist_scores(kind: "album")).to start_with("🎤 Оцінки «coltrane»: 1 альбом, середня 8\n\n1. ").and include("Blue Train")
    expect(artist_scores(kind: "song")).to start_with("🎤 Оцінки «coltrane»: 2 пісні, середня 8\n\n")
    expect(artist_scores(kind: "song")).not_to include("Blue Train")
    expect(artist_scores("naima", kind: "album")).to eq("🎤 Не знайшов оцінених альбомів артиста «naima».")
    expect(artist_scores("nobody", kind: "song")).to eq("🎤 Не знайшов оцінених пісень артиста «nobody».")
  end

  describe "for one member" do
    let(:olya) { create(:user) }

    def mine(release, score)
      create(:review, chat: chat, release: release, user: olya, score: score)
    end

    it "lists only their scores, best first, with their average and no counts" do
      mine(scored("Blue Train", 2, 2, kind: :album, year: 1957, message_id: 10), 9)
      mine(scored("Naima", 10, message_id: 11), 6)
      scored("Not theirs", 10, message_id: 12)
      create(:review, chat: chat, release: scored("Just a reply", message_id: 13), user: olya, score: nil)

      expect(artist_scores(user: olya)).to eq(<<~TEXT.strip)
        🎤 Твої оцінки «coltrane»: 2 релізи, середня 7.5

        1. <a href="https://t.me/c/1234567890/10">💿 John Coltrane — Blue Train</a>, 1957 · 9
        2. <a href="https://t.me/c/1234567890/11">🎵 John Coltrane — Naima</a> · 6
      TEXT
    end

    it "limits to albums or songs and says when they scored nothing by the artist" do
      mine(scored("Blue Train", kind: :album, message_id: 1), 9)
      mine(scored("Naima", message_id: 2), 6)
      scored("Theirs only", 8, message_id: 3)

      expect(artist_scores(kind: "song", user: olya)).to start_with("🎤 Твої оцінки «coltrane»: 1 пісня, середня 6\n")
      expect(artist_scores("miles", user: olya)).to eq("🎤 У тебе нема оцінених релізів артиста «miles».")
      expect(artist_scores(user: create(:user))).to eq("🎤 У тебе нема оцінених релізів артиста «coltrane».")
    end
  end

  it "links to the latest share, or the platform for a release only in a ratings import" do
    release = scored("Re-shared", 8, message_id: 1)
    create(:release_share, chat: chat, release: release, telegram_message_id: 2, shared_at: 1.minute.from_now)
    imported = scored("Imported", 6)

    expect(artist_scores).to include(%(<a href="https://t.me/c/1234567890/2">🎵 John Coltrane — Re-shared</a>))
    expect(artist_scores).to include(%(<a href="#{imported.url}">🎵 John Coltrane — Imported</a>))
  end

  it "leaves out unscored releases, replies that weren't reviews, other artists and other chats" do
    scored("Scored", 7, message_id: 1)
    create(:review, chat: chat, release: scored("Not a review", message_id: 2), score: nil)
    scored("Theirs", 9, chat: create(:chat), message_id: 3)
    scored("Alice's", 9, artist: "Alice Smith", message_id: 4)

    expect(artist_scores).to eq(<<~TEXT.strip)
      🎤 Оцінки «coltrane»: 1 реліз, середня 7

      1. <a href="https://t.me/c/1234567890/1">🎵 John Coltrane — Scored</a> · 7 (1 оцінка)
    TEXT
  end

  it "says so when nothing matches, escaping the text and treating % and _ literally" do
    scored("Song", 8, artist: "100% Band")

    expect(artist_scores("<b>")).to eq("🎤 Не знайшов оцінених релізів артиста «&lt;b&gt;».")
    expect(artist_scores("1_0")).to start_with("🎤 Не знайшов")
    expect(artist_scores("0%")).to start_with("🎤 Оцінки «0%»: 1 реліз")
  end

  it "puts thirty releases in a message, the header only in the first, numbering on" do
    31.times { |index| scored("Song #{index}", 7) }

    first, second = messages
    expect(messages.size).to eq(2)
    expect(first).to start_with("🎤 Оцінки «coltrane»: 31 реліз, середня 7\n\n1. ")
    expect(numbers(first)).to eq((1..30).to_a)
    expect(second).to start_with("31. ")
    expect(numbers(second)).to eq([ 31 ])
  end

  it "shows ninety releases at most in three messages, counting the rest, with the average over all of them" do
    91.times { |index| scored("Song #{index}", 7) }
    scored("Worst", 1)

    expect(messages.size).to eq(3)
    expect(messages.first).to start_with("🎤 Оцінки «coltrane»: 92 релізи, середня 6.9")
    expect(messages.map { |message| numbers(message).size }).to eq([ 30, 30, 30 ])
    expect(messages.last.lines.last(2)).to match([ start_with("90. "), "…і ще 2" ])
    expect(messages.join).not_to include("Worst")
  end

  it "runs four queries however many releases match" do
    scored("One", 7, 8, message_id: 1)
    queries_for_one = count_queries { artist_scores }

    5.times { |index| scored("More #{index}", 6, 9, message_id: 10 + index) }

    expect(count_queries { artist_scores }).to eq(queries_for_one).and eq(4)
    expect(count_queries { messages("nobody") }).to eq(1)
  end

  def count_queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end
end
