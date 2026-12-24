require "rails_helper"

RSpec.describe Gatylnia::Laughter do
  let(:chat) { create(:chat) }
  let(:petro) { create(:user, first_name: "Петро", last_name: nil, chats: [ chat ]) }
  let(:olya) { create(:user, first_name: "Оля", last_name: nil, chats: [ chat ]) }
  let(:ivan) { create(:user, first_name: "Іван", last_name: nil, chats: [ chat ]) }
  let(:start) { Time.zone.local(2026, 11, 1, 12) }

  # A message in the chat; id is its Telegram number, a second apart.
  def said(user, content, id:, **attributes)
    create(:message, chat: chat, user: user, content: content, telegram_message_id: id, created_at: start + id.seconds, **attributes)
  end

  def top(limit = 5)
    described_class.new(chats: [ chat ], range: start.all_year).top(limit)
  end

  def laughed_at
    top.to_h { |row| [ row["messages"].map { |message| message["telegram_message_id"] }, row["laughs"].map { |laugh| laugh["text"] } ] }
  end

  it "tells laughs from other words" do
    {
      "ахахах" => "ахахах", "АХАХА ну ти дав хаха)))" => "ахахахаха", "пхахаха" => "пхахаха", "haha" => "haha", "ахаххаах" => "ахаххаах",
      "ах" => nil, "ха" => nil, "ах, яка краса" => nil, "вихід" => nil, "махах" => nil, "" => nil, nil => nil
    }.each { |text, laugh| expect(described_class.in(text)).to eq(laugh), text.inspect }
  end

  it "puts what more people laughed at first, then the longest laughs, one per person" do
    long, both, short = [ 1, 2, 3 ].map { |id| said(petro, "жарт #{id}", id: id, created_at: start - id.hours) }
    said(olya, "ахахахахахахахахахах", id: 10, reply_to: long)
    said(olya, "ахах", id: 11, reply_to: both)
    said(ivan, "хахаха", id: 12, reply_to: both)
    said(olya, "ахаха", id: 13, reply_to: both)
    said(ivan, "ахах", id: 14, reply_to: short)

    expect(top(2)).to eq([
      { "chat_id" => chat.id, "user_id" => petro.id, "author_name" => nil, "messages" => [ { "telegram_message_id" => 2, "text" => "жарт 2" } ], "letters" => 11,
        "laughs" => [ { "user_id" => ivan.id, "text" => "хахаха" }, { "user_id" => olya.id, "text" => "ахаха" } ] },
      { "chat_id" => chat.id, "user_id" => petro.id, "author_name" => nil, "messages" => [ { "telegram_message_id" => 1, "text" => "жарт 1" } ], "letters" => 20,
        "laughs" => [ { "user_id" => olya.id, "text" => "ахахахахахахахахахах" } ] }
    ])
  end

  it "keeps only the funniest message of a conversation, in each chat" do
    first, best = [ 1, 2 ].map { |id| said(petro, "жарт #{id}", id: id) }
    later = said(petro, "жарт 3", id: 3, created_at: start + 16.minutes)
    said(olya, "ахахах", id: 10, reply_to: first)
    said(olya, "ахахахахах", id: 11, reply_to: best)
    said(olya, "ахах", id: 12, reply_to: later)

    expect(laughed_at.keys).to eq([ [ 2 ], [ 3 ] ])
  end

  it "counts a laugh right after a message, and laughs after or at that laugh" do
    said(petro, "жарт", id: 1)
    first = said(olya, "ахахах", id: 2)
    said(ivan, "хаха", id: 3)
    said(create(:user), "ахахахах", id: 9, reply_to: first)

    expect(laughed_at).to eq([ 1 ] => %w[ахахахах ахахах хаха])
  end

  describe "a laugh after several messages of one author in a row" do
    let!(:run) { [ "я лох", "яка там погода у вас, до речі?" ].each.with_index(2) { |text, id| said(petro, text, id: id) } }

    it "counts for all of them, up to three" do
      said(petro, "привіт", id: 1)
      said(petro, "агов", id: 0)
      said(olya, "ахахах", id: 4)

      expect(laughed_at).to eq([ 1, 2, 3 ] => [ "ахахах" ])
    end

    it "counts for the one someone else's laugh replies to" do
      said(olya, "ахахах", id: 4)
      said(ivan, "хаха", id: 5, reply_to: chat.messages.find_by!(telegram_message_id: 2))

      expect(laughed_at).to eq([ 2 ] => %w[ахахах хаха])
    end

    it "leaves out what they wrote long before, someone else's, or a laugh" do
      said(petro, "давнє", id: 1, created_at: start - 5.minutes)
      said(olya, "ахахах", id: 4)
      said(petro, "ахах", id: 5)
      said(petro, "ще жарт", id: 6, created_at: start + 1.hour)
      said(ivan, "хаха", id: 7, created_at: start + 1.hour)

      expect(laughed_at).to eq([ 2, 3 ] => [ "ахахах" ], [ 6 ] => [ "хаха" ])
    end
  end

  it "leaves out a laugh when a message in between wasn't recorded, or much later" do
    said(petro, "жарт", id: 1)
    said(olya, "ахахах", id: 3)
    said(petro, "ще", id: 5)
    said(olya, "ахахах", id: 6, created_at: start + 1.hour)

    expect(top).to be_empty
  end

  it "leaves out the author's own laughs and the bot's jokes" do
    joke = said(petro, "жарт", id: 1)
    said(petro, "ахахах", id: 2)
    said(petro, "ахахах", id: 3, reply_to: joke)
    said(olya, "ахахах", id: 5, reply_to: said(nil, "жарт бота", id: 4, role: :assistant))

    expect(top).to be_empty
  end

  describe "laughs at a photo or video, which isn't recorded" do
    def author(**snapshot)
      said(olya, "ахахах", id: 8, reply_snapshot: { telegram_message_id: 7, **snapshot })
      [ top.sole["messages"].sole["telegram_message_id"], *top.sole.values_at("user_id", "author_name") ]
    end

    it "knows the author by their id" do
      expect(author(user_telegram_id: petro.telegram_id, user_name: "Петро Новий")).to eq([ 7, petro.id, "Петро Новий" ])
    end

    it "knows them by the name alone, unless two share it" do
      petro
      expect(author(user_name: "Петро")).to eq([ 7, petro.id, "Петро" ])
      create(:user, first_name: "Петро", last_name: nil, chats: [ chat ])
      expect(top.sole["user_id"]).to be_nil
    end
  end

  it "tells what kind of media a message the bot didn't record was, if it's known" do
    said(olya, "ахахах", id: 10, reply_snapshot: { telegram_message_id: 7, user_name: "Гість", media: "video_note" })

    expect(top.sole["messages"]).to eq([ { "telegram_message_id" => 7, "text" => nil, "media" => "video_note" } ])
  end

  it "counts a laugh right after another bot's answer for the message answered, only if it's one it answers" do
    said(petro, "https://reel", id: 1)
    said(olya, "ахахах", id: 3)
    said(petro, "привіт", id: 10)
    said(olya, "ахахах", id: 12)
    rows = described_class.new(chats: [ chat ], range: start.all_year, reposted: /reel/).rows

    expect(rows.map { |row| row["messages"].sole["telegram_message_id"] }).to eq([ 1 ])
    expect(top).to eq([])
  end
end
