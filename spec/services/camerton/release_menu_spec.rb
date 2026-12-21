require "rails_helper"

RSpec.describe Camerton::ReleaseMenu do
  let(:chat) { create(:chat, telegram_id: "-1001234567890", camerton_enabled: true) }
  let(:olya) { create(:user, first_name: "Оля", last_name: nil, chats: [ chat ]) }
  let(:sharer) { create(:user, chats: [ chat ]) }
  let(:release) { create(:release, :resolved, artist: "Queen", title: "Bohemian Rhapsody") }
  let(:share) { create(:release_share, chat: chat, release: release, user: sharer, telegram_message_id: 42) }

  def buttons(html)
    html.markup.inline_keyboard.map { |row| row.map { |button| [ button.text, button.callback_data ] } }
  end

  def answer(action, user: olya)
    described_class.answer(share: share, action: action, user: user)
  end

  it "links the release and has a button per action carrying the share, plus the artist's screen" do
    message = described_class.message(share)

    expect(message).to be_a(Response::Html)
    expect(message.text).to eq(%(<a href="https://t.me/c/1234567890/42">🎵 Queen — Bohemian Rhapsody</a> — що показати?))
    expect(buttons(message)).to eq([
      [ [ "📊 Оцінки", "rel:#{share.id}:card" ], [ "⏭ Пропусти", "rel:#{share.id}:skip" ] ],
      [ [ "🎤 Артист", "rel:#{share.id}:artist" ] ]
    ])
  end

  it "has an artist screen: everyone's or the presser's scores, all, songs or albums, and back" do
    release.update!(artist: "Queen & <David Bowie>")
    screen = described_class.screen(share, "artist")

    expect(screen.text).to eq(%(<a href="https://t.me/c/1234567890/42">🎵 Queen &amp; &lt;David Bowie&gt; — Bohemian Rhapsody</a>\n🎤 Queen &amp; &lt;David Bowie&gt; — чиї оцінки?))
    expect(buttons(screen)).to eq([
      [ [ "Усе", "rel:#{share.id}:a_all" ] ],
      [ [ "🎵 Пісні", "rel:#{share.id}:a_song" ], [ "💿 Альбоми", "rel:#{share.id}:a_album" ] ],
      [ [ "🙋 Мої: усе", "rel:#{share.id}:m_all" ] ],
      [ [ "🙋 Мої пісні", "rel:#{share.id}:m_song" ], [ "🙋 Мої альбоми", "rel:#{share.id}:m_album" ] ],
      [ [ "« Назад", "rel:#{share.id}:main" ] ]
    ])
  end

  it "leaves out the artist while the release has none, and shows the main screen for it" do
    release.update!(artist: nil)

    expect(buttons(described_class.message(share)).flatten(1).map(&:first)).to eq([ "📊 Оцінки", "⏭ Пропусти" ])
    expect(described_class.screen(share, "artist")).to eq(described_class.message(share))
  end

  it "fits the callback data in Telegram's 64 bytes for any share id" do
    share.id = 2**63 - 1

    data = [ "main", "artist" ].flat_map { |name| described_class.screen(share, name).markup.inline_keyboard.flatten.map(&:callback_data) }

    expect(data.map(&:bytesize).max).to be <= 64
  end

  it "answers the main actions in place, runs an artist pick and turns back, and switches screens" do
    press = described_class::Press
    expect(described_class.press("rel:12:card")).to eq(press.new(share_id: 12, action: "card", screen: nil))
    expect(described_class.press("rel:12:skip")).to eq(press.new(share_id: 12, action: "skip", screen: nil))
    expect(described_class.press("rel:12:m_album")).to eq(press.new(share_id: 12, action: "m_album", screen: "main"))
    expect(described_class.press("rel:12:artist")).to eq(press.new(share_id: 12, action: nil, screen: "artist"))
    expect(described_class.press("rel:12:main")).to eq(press.new(share_id: 12, action: nil, screen: "main"))
  end

  it "reads its own callback data only" do
    [ "rel:12:nope", "rel:12:my_artist", "rel:x:card", "rel:12", "menu:top", "pl:1:2", nil ].each do |data|
      expect(described_class.press(data)).to be_nil, data.inspect
    end
  end

  it "answers Оцінки with the release card" do
    expect(answer("card")).to eq(Camerton::ReleaseCard.new(share).text)
  end

  it "skips the release for the presser" do
    expect(answer("skip")).to start_with("⏭ Пропустив 🎵 Queen — Bohemian Rhapsody.")
    expect(ReleaseSkip.sole).to have_attributes(chat: chat, user: olya, release: release)
  end

  it "lists the artist's rated releases, everyone's or the presser's own, all, songs or albums" do
    album = create(:release, :resolved, :album, artist: "Queen", title: "A Night at the Opera")
    create(:review, chat: chat, release: release, user: olya, score: 9)
    create(:review, chat: chat, release: release, user: sharer, score: 5)
    create(:review, chat: chat, release: album, user: sharer, score: 8)

    expect(answer("a_all").text).to start_with("🎤 Оцінки «Queen»: 2 релізи, середня 7.5")
    expect(answer("a_song").text).to start_with("🎤 Оцінки «Queen»: 1 пісня, середня 7")
    expect(answer("a_album").text).to start_with("🎤 Оцінки «Queen»: 1 альбом, середня 8")
    expect(answer("m_all").text).to start_with("🎤 Твої оцінки «Queen»: 1 реліз, середня 9")
    expect(answer("m_song").text).to start_with("🎤 Твої оцінки «Queen»: 1 пісня, середня 9")
    expect(answer("m_album")).to eq(Response::Html.new(text: "🎤 У тебе нема оцінених альбомів артиста «Queen»."))
  end

  it "explains a press on an artist button for a release that lost its artist" do
    release.update!(artist: nil)

    expect(answer("a_all")).to eq("У 🎵 Bohemian Rhapsody нема артиста.")
  end
end
