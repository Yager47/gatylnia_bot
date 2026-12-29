require "rails_helper"

RSpec.describe Camerton::GuessRelease do
  let(:chat) { create(:chat, camerton_enabled: true) }
  let(:player) { create(:user, first_name: "Сергій", last_name: nil, chats: [ chat ]) }
  let(:petro) { create(:user, first_name: "Петро", last_name: nil, chats: [ chat ]) }
  let(:long_text) { "Artist 0 це космос, гітари як скло, вокал з іншої кімнати" }
  # Hides the artist's name, like the AI would.
  let(:masker) { double("Camerton::ReviewMasker") }
  let!(:albums) do
    Array.new(7) do |index|
      create(:release, :resolved, :album, artist: "Artist #{index}", title: "Album #{index}").tap do |release|
        create(:release_share, chat: chat, release: release, user: petro)
      end
    end
  end

  before do
    allow(masker).to receive(:call) { |release:, messages:| messages.map(&:text).join("\n").gsub(release.artist, "▒▒▒") }
  end

  def review(release, by: petro, text: long_text, score: 9, summary: "каже, що космос")
    create(:review, chat: chat, release: release, user: by, score: score, summary: summary).tap do |review|
      create(:review_message, review: review, text: text)
    end
  end

  def share_songs(count)
    Array.new(count) do |index|
      create(:release, :resolved, artist: "Singer #{index}", title: "Song #{index}").tap do |release|
        create(:release_share, chat: chat, release: release, user: petro)
      end
    end
  end

  def start(user = player)
    described_class.start(chat: chat, user: user, masker: masker)
  end

  def press(data, user = player)
    described_class.press(chat: chat, user: user, data: data, masker: masker)
  end

  def buttons(html)
    html.markup.inline_keyboard.map { |row| row.map { |button| [ button.text, button.callback_data ] } }
  end

  describe ".start" do
    it "shows a masked review of another member and six albums from the chat, the answer among them" do
      chosen = review(albums.first)

      html = start

      game = GuessGame.sole
      expect(html.text).to eq(
        "🎯 <b>Вгадай альбом</b> · грає Сергій\n\n" \
          "<blockquote>▒▒▒ це космос, гітари як скло, вокал з іншої кімнати</blockquote>\n\n" \
          "Який це альбом?"
      )
      expect(buttons(html).map(&:size)).to eq([ 2, 2, 2 ])
      expect(buttons(html).flatten(1).map(&:last)).to eq((0..5).map { |index| "gg:#{game.id}:#{index}" })
      expect(buttons(html).flatten(1).map(&:first)).to include("Artist 0 — Album 0")
      expect(game).to have_attributes(chat: chat, user: player, review: chosen, release: albums.first, answered_at: nil)
      expect(Release.where(id: game.option_release_ids).pluck(:kind).uniq).to eq([ "album" ])
    end

    it "sends the masker every reply of the review, oldest first" do
      chosen = review(albums.first, text: "а після другого разу зайшло")
      create(:review_message, review: chosen, text: "спочатку здалось нудним і затягнутим", sent_at: 1.day.ago)
      allow(masker).to receive(:call).and_return(long_text)

      start

      expect(masker).to have_received(:call).with(release: albums.first, messages: chosen.messages.order(:sent_at).to_a)
    end

    it "leaves out the player's own reviews, short reviews, non-reviews and reviews they already had" do
      review(albums[0], by: player)
      review(albums[1], text: "топ")
      review(albums[2], score: nil, summary: nil)
      shown = review(albums[3])
      create(:guess_game, chat: chat, user: player, review: shown, release: albums[3], option_release_ids: albums.first(6).map(&:id))

      expect(start).to eq(described_class::NO_REVIEWS)
      expect(GuessGame.count).to eq(1)
    end

    it "takes a two-word review" do
      review(albums.first, text: "топ альбом")

      expect(start.text).to include("топ альбом")
    end

    it "takes a reply that isn't about the music when it's guessable" do
      review(albums.first, text: "обкладинка просто жах", score: nil, summary: nil).update!(guessable: true)

      expect(start.text).to include("обкладинка просто жах")
    end

    it "leaves out a reply the AI found not guessable" do
      review(albums.first, text: "скоро послухаю", score: nil, summary: nil).update!(guessable: false)

      expect(start).to eq(described_class::NO_REVIEWS)
    end

    it "uses the reviews and releases of the chat's hidden archive, but not of other chats" do
      archive = create(:chat, guess_archive_for: chat)
      hidden = create(:release, :resolved, :album, artist: "Hidden", title: "Archived")
      [ archive, create(:chat) ].zip([ hidden, albums.first ]).each do |other_chat, release|
        other = create(:review, chat: other_chat, release: release, user: petro, guessable: true)
        create(:review_message, review: other, text: "#{release.artist} мов з підвалу")
      end

      expect(start.text).to include("▒▒▒ мов з підвалу")
      expect(GuessGame.sole).to have_attributes(chat: chat, release: hidden)
      expect(start).to eq(described_class::NO_REVIEWS)
    end

    it "keeps an archive out of every other chat's game, as reviews and as options" do
      archive = create(:chat, guess_archive_for: create(:chat, camerton_enabled: true))
      hidden = Array.new(6) { |index| create(:release, :resolved, :album, artist: "Hidden #{index}", title: "Archived #{index}") }
      hidden.each { |release| create(:release_share, chat: archive, release: release, user: petro) }
      other = create(:review, chat: archive, release: hidden.first, user: petro, guessable: true)
      create(:review_message, review: other, text: "мов з підвалу")

      expect(start).to eq(described_class::NO_REVIEWS)

      review(albums.first)
      start
      expect(GuessGame.sole.option_release_ids & hidden.map(&:id)).to be_empty
    end

    it "gives other players the review someone else already had" do
      shown = review(albums[3])
      create(:guess_game, chat: chat, user: player, review: shown, release: albums[3], option_release_ids: albums.first(6).map(&:id))

      expect(start(create(:user, chats: [ chat ]))).to be_a(Response::Html)
    end

    it "skips a review that masking leaves too short" do
      review(albums.first, text: "Artist 0 Artist 0 Artist 0 Artist 0 Artist 0 Artist 0 Artist 0 Artist 0 9/10")

      expect(start).to eq(described_class::NO_REVIEWS)
      expect(GuessGame.count).to eq(0)
    end

    it "says the AI is down when masking fails, and saves nothing" do
      review(albums.first)
      allow(masker).to receive(:call).and_return(nil)

      expect(start).to eq(described_class::UNAVAILABLE)
      expect(GuessGame.count).to eq(0)
    end

    it "shows a song's review with six songs from the chat, the answer among them" do
      songs = share_songs(6)
      review(songs.first, text: "Singer 0 це космос")

      html = start

      expect(html.text).to eq(
        "🎯 <b>Вгадай пісню</b> · грає Сергій\n\n<blockquote>▒▒▒ це космос</blockquote>\n\nЯка це пісня?"
      )
      expect(buttons(html).flatten(1).map(&:first)).to match_array((0..5).map { |index| "Singer #{index} — Song #{index}" })
      expect(GuessGame.sole.option_release_ids).to match_array(songs.map(&:id))
    end

    it "picks from songs and albums together" do
      review(share_songs(6).first)
      review(albums.first)

      2.times { start }

      expect(GuessGame.all.map { |game| game.release.kind }).to contain_exactly("song", "album")
    end

    it "leaves out a kind the chat has fewer than six of" do
      review(share_songs(5).first)

      expect(start).to eq(described_class::NO_REVIEWS)
      expect(masker).not_to have_received(:call)
    end

    it "needs six songs or six albums in the chat" do
      review(albums.first)
      ReleaseShare.where(release: albums.last(2)).delete_all

      expect(start).to eq(described_class::NOT_ENOUGH_RELEASES)
      expect(masker).not_to have_received(:call)
    end
  end

  describe ".press" do
    let!(:chosen) { review(albums.first) }
    let!(:game) { start && GuessGame.sole }

    def index_of(release)
      game.option_release_ids.index(release.id)
    end

    def wrong
      game.options.find { |release| release != albums.first }
    end

    it "edits the message to the answer, the reviewer, the tally and only a Ще раз button" do
      result = press("gg:#{game.id}:#{index_of(albums.first)}")

      expect(result.post).to be_nil
      expect(result.edit.text).to end_with(
        "</blockquote>\n\n✅ Вгадав! Це <b>Artist 0 — Album 0</b>.\nВідгук: Петро, 9/10\nРахунок: 1 з 1"
      )
      expect(buttons(result.edit)).to eq([ [ [ "🎯 Ще раз", "gg:#{game.id}:n" ] ] ])
      expect(game.reload).to have_attributes(correct: true, chosen_release: albums.first, answered_at: be_present)
    end

    it "names a wrong pick and the right album" do
      result = press("gg:#{game.id}:#{index_of(wrong)}")

      expect(result.edit.text).to include("❌ Мимо: ти обрав #{wrong.artist} — #{wrong.title}. Це <b>Artist 0 — Album 0</b>.", "Рахунок: 0 з 1")
      expect(buttons(result.edit)).to eq([ [ [ "🎯 Ще раз", "gg:#{game.id}:n" ] ] ])
      expect(game.reload.correct).to be(false)
    end

    it "asks about a song in a song's round and names it in the answer" do
      songs = share_songs(6)
      review(songs.first)
      start
      song_game = GuessGame.last

      result = press("gg:#{song_game.id}:#{song_game.option_release_ids.index(songs.first.id)}")

      expect(result.edit.text).to start_with("🎯 <b>Вгадай пісню</b>").and include("✅ Вгадав! Це <b>Singer 0 — Song 0</b>.")
    end

    it "keeps the first answer; a later press shows the same result" do
      first = press("gg:#{game.id}:#{index_of(wrong)}")

      expect(press("gg:#{game.id}:#{index_of(albums.first)}")).to eq(first)
      expect(game.reload.correct).to be(false)
    end

    it "ignores everyone but the player, unknown presses and data that isn't ours" do
      expect(press("gg:#{game.id}:0", petro)).to be_nil
      expect(press("gg:#{game.id}:0", nil)).to be_nil
      expect(press("gg:#{game.id + 1}:0")).to be_nil
      expect(press("gg:#{game.id}:7")).to be_nil
      expect(press("pl:#{game.id}:0")).to be_nil
      expect(game.reload.answered_at).to be_nil
    end

    it "shows the result without the reviewer once the review is deleted" do
      chosen.destroy!

      result = press("gg:#{game.id}:#{index_of(albums.first)}")

      expect(result.edit.text).not_to include("Відгук:")
      expect(game.reload.review).to be_nil
    end

    it "starts the next round from Ще раз once answered, only once" do
      review(albums[1], text: "Artist 1 теж нічого, але друга половина альбому трохи провисає")
      expect(press("gg:#{game.id}:n")).to be_nil

      press("gg:#{game.id}:0")
      result = press("gg:#{game.id}:n")

      expect(result.edit).to be_nil
      expect(result.post.text).to include("▒▒▒ теж нічого")
      expect(GuessGame.count).to eq(2)
      expect(press("gg:#{game.id}:n")).to be_nil
      expect(GuessGame.count).to eq(2)
    end

    it "says so when Ще раз has no review left" do
      press("gg:#{game.id}:0")

      expect(press("gg:#{game.id}:n")).to eq(described_class::Press.new(edit: nil, post: described_class::NO_REVIEWS))
    end
  end
end
