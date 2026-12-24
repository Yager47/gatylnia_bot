require "rails_helper"

RSpec.describe Camerton::YearRecapLaughs do
  let(:chat) { create(:chat) }
  let(:petro) { create(:user, first_name: "Петро", last_name: nil, chats: [ chat ]) }
  let(:olya) { create(:user, first_name: "Оля", last_name: nil, chats: [ chat ]) }
  let(:ivan) { create(:user, first_name: "Іван", last_name: nil, chats: [ chat ]) }
  let(:start) { Time.zone.local(2026, 11, 1, 12) }
  let(:reel) { "https://www.instagram.com/reel/AbC123/?igsh=1" }

  # id is the message's Telegram number, a second apart.
  def said(user, content, id:, **attributes)
    create(:message, chat: chat, user: user, content: content, telegram_message_id: id, created_at: start + id.seconds, **attributes)
  end

  # What a reply keeps of a message the bot never got.
  def snapshot(id, name: "TikArchive | TikTok Downloader", **rest)
    { telegram_message_id: id, user_name: name, **rest }
  end

  def laughs(earlier: nil) = described_class.new(chat: chat, range: start.all_year, earlier: earlier).to_h

  def ids(key, **options)
    laughs(**options)[key].map { |row| row["messages"].map { |message| message["telegram_message_id"] } }
  end

  def earlier_row(user, text, at:, laughs: 1, letters: 5, **message)
    { "chat_id" => chat.id, "at" => at.iso8601, "user_id" => user.id, "author_name" => nil, "messages" => [ { "text" => text, **message.stringify_keys } ],
      "letters" => letters, "laughs" => [ { "user_id" => ivan.id, "text" => "ахаха" } ] * laughs }
  end

  describe "funniest" do
    it "has text and video messages, but no photos, voice messages, stickers or what the bot can't tell" do
      joke = said(petro, "жарт", id: 1)
      said(olya, "ахахахахах", id: 2, reply_to: joke)
      { "video_note" => 1000, "photo" => 2000, "voice" => 3000, "sticker" => 4000, nil => 5000 }.each do |media, id|
        said(olya, "ахахах", id: id + 1, reply_snapshot: snapshot(id, name: "Петро", media: media, content: ("підпис" if media == "photo")).compact)
      end

      expect(ids("funniest")).to eq([ [ 1 ], [ 1000 ] ])
    end

    it "leaves out social links and the other bot's copies, but not music links" do
      link = said(petro, "https://www.tiktok.com/@a/video/1", id: 1)
      said(olya, "ахахах", id: 2, reply_to: link)
      said(olya, "ахахах", id: 1001, reply_snapshot: snapshot(1000))
      music = said(petro, "https://music.youtube.com/watch?v=1", id: 2000)
      said(olya, "ахахах", id: 2001, reply_to: music)

      expect(ids("funniest")).to eq([ [ 2000 ] ])
    end
  end

  describe "clips" do
    it "adds up the laughs at a link and at its copy, for the link's sender, and points at the copy" do
      link = said(petro, reel, id: 1)
      said(olya, "ахахах", id: 3, reply_to: link)
      said(ivan, "хахаха", id: 4, reply_snapshot: snapshot(2))
      said(ivan, "хахахахаха", id: 5, reply_to: link)
      said(petro, "ахахахахахах", id: 6, reply_snapshot: snapshot(2))

      expect(laughs["clips"]).to eq([
        { "chat_id" => chat.id, "at" => link.created_at.iso8601, "user_id" => petro.id, "author_name" => nil,
          "messages" => [ { "telegram_message_id" => 2, "text" => nil } ], "letters" => 16,
          "laughs" => [ { "user_id" => ivan.id, "text" => "хахахахаха" }, { "user_id" => olya.id, "text" => "ахахах" } ] }
      ])
    end

    it "finds the copy when nobody replied to it, and counts a laugh right after it" do
      said(petro, "https://youtube.com/shorts/xyz", id: 1)
      said(olya, "ахахах", id: 3)

      expect(ids("clips")).to eq([ [ 2 ] ])
    end

    it "finds the link behind a copy that came after another message" do
      said(petro, reel, id: 1)
      said(ivan, "о", id: 2)
      said(olya, "ахахах", id: 9, reply_snapshot: snapshot(3))

      expect(laughs["clips"].sole).to include("user_id" => petro.id, "messages" => [ { "telegram_message_id" => 3, "text" => nil } ])
    end

    it "takes only Instagram Reels and YouTube Shorts, and only ones with a copy" do
      [ "https://www.instagram.com/p/AbC/", "https://www.tiktok.com/@a/video/1", "https://youtu.be/xyz" ].each.with_index(1) do |url, number|
        said(olya, "ахахах", id: number * 1000 + 5, reply_to: said(petro, url, id: number * 1000))
      end
      uncopied = said(petro, reel, id: 10_000)
      (1..3).each { |after| said(ivan, "ні", id: 10_000 + after) }
      said(olya, "ахахах", id: 10_004, reply_to: uncopied)

      expect(laughs["clips"]).to eq([])
    end
  end

  it "ranks what a chat export had together with what the bot recorded" do
    joke = said(petro, "жарт", id: 1)
    said(olya, "ахахах", id: 2, reply_to: joke)
    earlier = {
      "funniest" => [ earlier_row(olya, "старий жарт", at: start - 2.months, laughs: 2), earlier_row(olya, "слабший", at: start - 3.months) ],
      "clips" => [ earlier_row(olya, nil, at: start - 2.months, telegram_message_id: 77, telegram_chat_id: "-100") ]
    }

    result = laughs(earlier: earlier)

    expect(result["funniest"].map { |row| row["messages"].sole["text"] }).to eq([ "старий жарт", "жарт", "слабший" ])
    expect(result["clips"]).to eq(earlier["clips"])
  end

  it "skips messages from before the chat became a supergroup: they can't be forwarded" do
    chat.update!(supergroup_since: start + 1.hour)
    said(olya, "ахахах", id: 2, reply_to: said(petro, "жарт", id: 1))

    expect(laughs).to eq("funniest" => [], "clips" => [])
  end

  it "runs a fixed number of queries" do
    count = lambda do
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { laughs }
      queries
    end
    share = lambda do |id|
      said(olya, "ахахах", id: id + 5, reply_to: said(petro, reel, id: id))
      said(ivan, "ахахах", id: id + 10)
    end
    share.call(1000)
    one = count.call
    [ 2000, 3000, 4000 ].each { |id| share.call(id) }

    expect(count.call).to eq(one)
  end
end
