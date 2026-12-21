require "rails_helper"

RSpec.describe Camerton::ReleaseSkipper do
  let(:chat) { create(:chat, camerton_enabled: true) }
  let(:olya) { create(:user, chats: [ chat ]) }
  let(:sharer) { create(:user, chats: [ chat ]) }
  let(:now) { Time.zone.parse("2026-12-15 12:00") }

  def shared(title = "Song", by: sharer, message_id: rand(1_000..9_999))
    release = create(:release, :resolved, artist: "Artist", title: title)
    create(:release_share, chat: chat, release: release, user: by, shared_at: now - 1.day, telegram_message_id: message_id)
    release
  end

  def skip(message_id, user: olya, at: now)
    described_class.new(chat: chat, user: user, reply_to_message: { message_id: message_id }, now: at).call
  end

  it "skips the release replied to and says how many skips are left" do
    release = shared(message_id: 42)

    expect(skip(42)).to eq("⏭ Пропустив 🎵 Artist — Song. Лишилось пропусків цього місяця: 4/5.")
    expect(ReleaseSkip.sole).to have_attributes(chat: chat, user: olya, release: release, created_at: now)
  end

  it "finds the release through the bot's announcement too" do
    release = shared
    release.shares.sole.update!(announcement_telegram_message_id: 43)

    expect(skip(43)).to start_with("⏭ Пропустив")
  end

  it "skips a share passed in, as the release menu's button does" do
    release = shared(message_id: 42)

    result = described_class.new(chat: chat, user: olya, share: release.shares.sole, now: now).call

    expect(result).to start_with("⏭ Пропустив 🎵 Artist — Song.")
    expect(ReleaseSkip.sole).to have_attributes(user: olya, release: release)
  end

  it "explains how to use it when it isn't a reply to a release" do
    expect(described_class.new(chat: chat, user: olya, reply_to_message: nil, now: now).call).to eq(described_class::NOT_A_REPLY)
    expect(skip(999)).to eq(described_class::NOT_A_REPLY)
    expect(ReleaseSkip.count).to eq(0)
  end

  it "allows five a month and starts over on the 1st, without carrying unused ones over" do
    5.times { |index| shared("S#{index}", message_id: index) }
    shared("Sixth", message_id: 5)

    expect(4.times.map { |index| skip(index) }.last).to end_with("1/5.")
    expect(skip(4)).to end_with("0/5.")
    expect(skip(5)).to eq("Пропуски на цей місяць закінчились (5 з 5), нові будуть 1 числа.")
    expect(ReleaseSkip.count).to eq(5)

    expect(skip(5, at: Time.zone.parse("2027-01-01 00:00"))).to end_with("4/5.")
  end

  it "refuses, for free, a release the member owns, scored or already skipped" do
    shared("Mine", by: olya, message_id: 1)
    scored = shared("Scored", message_id: 2)
    create(:review, chat: chat, release: scored, user: olya, score: 6)
    shared("Twice", message_id: 3)
    skip(3)

    expect(skip(1)).to eq("🎵 Artist — Mine — твій реліз, його нема в твоєму списку.")
    expect(skip(2)).to eq("🎵 Artist — Scored уже має твою оцінку, його нема в твоєму списку.")
    expect(skip(3)).to eq("🎵 Artist — Twice уже пропущено.")
    expect(described_class.left(chat: chat, user: olya, now: now)).to eq(4)
  end

  it "skips a release the member only re-shared, or replied to without a score" do
    theirs = shared("Theirs", message_id: 1)
    create(:release_share, chat: chat, release: theirs, user: olya, shared_at: now - 1.hour, telegram_message_id: 2)
    replied = shared("Replied", message_id: 3)
    create(:review, chat: chat, release: replied, user: olya, score: nil)

    expect(skip(2)).to start_with("⏭ Пропустив 🎵 Artist — Theirs")
    expect(skip(3)).to start_with("⏭ Пропустив 🎵 Artist — Replied")
  end

  it "counts skips per member and per chat" do
    shared(message_id: 1)
    other_chat = create(:chat)
    5.times { create(:release_skip, chat: other_chat, user: olya, created_at: now) }
    5.times { create(:release_skip, chat: chat, user: sharer, created_at: now) }

    expect(skip(1)).to end_with("4/5.")
  end
end
