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

  it "links the release and has a button per action, two to a row, carrying the share" do
    message = described_class.message(share)

    expect(message).to be_a(Response::Html)
    expect(message.text).to eq(%(<a href="https://t.me/c/1234567890/42">🎵 Queen — Bohemian Rhapsody</a> — що показати?))
    expect(buttons(message)).to eq([
      [ [ "📊 Оцінки", "rel:#{share.id}:card" ], [ "⏭ Пропусти", "rel:#{share.id}:skip" ] ],
      [ [ "🎤 Оцінки артиста", "rel:#{share.id}:artist" ], [ "🙋 Мої оцінки артиста", "rel:#{share.id}:my_artist" ] ]
    ])
  end

  it "leaves out the artist buttons while the release has no artist" do
    release.update!(artist: nil)

    expect(buttons(described_class.message(share)).flatten(1).map(&:first)).to eq([ "📊 Оцінки", "⏭ Пропусти" ])
  end

  it "fits the callback data in Telegram's 64 bytes for any share id" do
    share.id = 2**63 - 1

    data = described_class.message(share).markup.inline_keyboard.flatten.map(&:callback_data)

    expect(data.map(&:bytesize).max).to be <= 64
  end

  it "reads its own callback data only" do
    expect(described_class.press("rel:12:card")).to eq(described_class::Press.new(share_id: 12, action: "card"))
    expect(described_class.press("rel:12:my_artist").action).to eq("my_artist")
    [ "rel:12:nope", "rel:x:card", "rel:12", "menu:top", "pl:1:2", nil ].each do |data|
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

  it "lists the artist's rated releases, everyone's or the presser's own" do
    create(:review, chat: chat, release: release, user: olya, score: 9)
    create(:review, chat: chat, release: release, user: sharer, score: 5)

    expect(answer("artist").text).to start_with("🎤 Оцінки «Queen»: 1 реліз, середня 7")
    expect(answer("my_artist").text).to start_with("🎤 Твої оцінки «Queen»: 1 реліз, середня 9")
  end

  it "explains a press on an artist button for a release that lost its artist" do
    release.update!(artist: nil)

    expect(answer("artist")).to eq("У 🎵 Bohemian Rhapsody нема артиста.")
  end
end
