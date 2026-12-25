require "rails_helper"

RSpec.describe Gatylnia::YearRecapBuilder do
  subject(:data) { described_class.new(chat: chat, year: 2026, points_chats: [ chat, band ], now: now).call }

  let(:now) { Time.zone.local(2026, 12, 31, 11) }
  let(:chat) { create(:chat) }
  let!(:band) { create(:chat, mode: :accountant) }
  let(:olya) { create(:user) }
  let(:petro) { create(:user) }

  def gato(user, *time, in_chat: chat)
    create(:entry, chat: in_chat, user: user, created_at: Time.zone.local(2026, *time))
  end

  def activity(kind, user, *time)
    create(:activity, kind, chat: chat, user: user, occurred_at: Time.zone.local(2026, *time))
  end

  # giver replies with a number to the receiver's message.
  def gift(giver, message, amount, at:, in_chat: chat)
    create(:message, chat: in_chat, user: giver, content: format("%+d", amount), reply_to: message, created_at: at)
    create(:point, chat: in_chat, user: message.user, amount: amount, created_at: at + 0.1)
  end

  def title(code)
    data.fetch("titles").find { |row| row["code"] == code }
  end

  def member(user)
    data.fetch("members").find { |row| row["user_id"] == user.id }
  end

  it "is plain JSON, so it can be stored as built" do
    gato(olya, 5, 1, 9)
    activity(:coffee, olya, 11, 1, 9)

    expect(JSON.parse(data.to_json)).to eq(data)
    expect(data).to include("year" => 2026, "built_at" => now.iso8601)
  end

  it "adds the insults and маткор since the saved ones, in both chats" do
    YearRecap.record!(chat, 2026, { "mathcore" => { "until" => "2026-12-24T12:00:00+02:00", "bot" => 5, "prayer" => { "date" => "2026-09-28" } } })
    [ "маткор", "@mathcorenko", "ти тварь", "Ну гнида", "на прибутки для тварин", "до скота" ].each do |text|
      create(:message, chat: band, user: olya, content: text, created_at: Time.zone.local(2026, 12, 25))
    end
    create(:message, chat: chat, user: olya, content: "маткор", created_at: Time.zone.local(2026, 12, 1))
    create(:message, chat: chat, user: nil, role: :assistant, content: "Маткорне гатіння", created_at: Time.zone.local(2026, 12, 25))

    expect(data["mathcore"]).to include("days" => { "2026-12-25" => 1 }, "bot" => 6, "prayer" => { "date" => "2026-09-28" })
    expect(data["insults"]["stems"]).to eq("твар" => 1, "гнид" => 1)
  end

  it "is built for a chat with nothing in it" do
    expect(data).to include("titles" => [], "members" => [])
    expect(data["gatos"]).to include("total" => 0, "record_day" => nil)
  end

  describe "gatos" do
    it "counts the chat's own, in the Kyiv year up to now" do
      gato(olya, 1, 1, 0, 30)
      create(:entry, chat: chat, user: olya, created_at: Time.zone.local(2025, 12, 31, 23, 30))
      gato(olya, 12, 31, 12)
      gato(olya, 5, 1, 9, in_chat: band)

      expect(data.dig("gatos", "total")).to eq(1)
    end

    it "counts catch-ups, but not towards the busiest day or the record" do
      gato(olya, 5, 1, 9, 0)
      gato(olya, 5, 1, 9, 1)
      gato(olya, 5, 1, 9, 2)
      gato(olya, 5, 2, 9)
      gato(petro, 5, 2, 9)
      stub_const("Gatylnia::YearRecapBuilder::MIN_FOR_CARD", 1)

      expect(data.dig("gatos", "total")).to eq(5)
      expect(data.dig("gatos", "top_days").first).to eq("date" => "2026-05-02", "total" => 2, "people" => 2)
      expect(member(olya)).to include("gatos" => 4, "gato_record" => { "date" => "2026-05-01", "total" => 1 })
    end

    it "takes a gato 10 minutes after the last one as a new one" do
      gato(olya, 5, 1, 9, 0)
      gato(olya, 5, 1, 9, 10)

      expect(data.dig("gatos", "record_day", "total")).to eq(2)
    end
  end

  it "counts the words the chat's gatos of the year were logged with" do
    gato(olya, 5, 1, 9).update!(message: "Сру")
    gato(petro, 5, 2, 9).update!(message: "сру")
    gato(petro, 5, 2, 9, in_chat: band).update!(message: "гатю")

    expect(data["gato_words"]).to eq("different" => 1, "top" => [ { "word" => "сру", "total" => 2 } ], "members" => [])
  end

  it "keeps coffee and push-ups apart" do
    activity(:coffee, olya, 11, 1, 9)
    activity(:coffee, olya, 11, 1, 12)
    activity(:push_ups, petro, 11, 2, 9)

    expect(data["coffee"]).to include("total" => 2, "since" => "2026-11-01", "record_day" => include("total" => 2))
    expect(data["push_ups"]).to include("total" => 1, "ranking" => [ { "user_id" => petro.id, "total" => 1 } ])
  end

  describe "points" do
    let(:at) { Time.zone.local(2026, 11, 1, 12) }

    it "adds up both chats" do
      gift(olya, create(:message, chat: chat, user: petro), 100, at: at)
      gift(olya, create(:message, chat: band, user: petro), 300, at: at, in_chat: band)

      expect(data.dig("points", "changes")).to eq([ { "user_id" => petro.id, "total" => 400 } ])
      expect(data.dig("points", "given")).to include("total" => 400, "ranking" => [ { "user_id" => olya.id, "total" => 400 } ])
    end

    it "lists the messages that got and lost the most, from either chat" do
      ivan = create(:user)
      agreed = create(:message, chat: band, user: petro, content: "геніально")
      alone = create(:message, chat: chat, user: petro, content: "норм")
      bad = create(:message, chat: chat, user: petro, content: "фу")
      gift(olya, alone, 200, at: at)
      gift(olya, agreed, 100, at: at + 1.minute, in_chat: band)
      gift(ivan, agreed, 100, at: at + 2.minutes, in_chat: band)
      gift(olya, bad, -100, at: at + 3.minutes)

      expect(data.dig("points", "top_messages")).to eq([
        { "chat_id" => band.id, "telegram_message_id" => agreed.telegram_message_id, "user_id" => petro.id,
          "total" => 200, "givers" => 2, "text" => "геніально" },
        { "chat_id" => chat.id, "telegram_message_id" => alone.telegram_message_id, "user_id" => petro.id,
          "total" => 200, "givers" => 1, "text" => "норм" }
      ])
      expect(data.dig("points", "bottom_messages")).to contain_exactly(include("total" => -100, "text" => "фу"))
    end

    it "counts purchases as spent, without RPS, coffee and minuses from others" do
      create(:point, chat: chat, user: olya, amount: -150, reason: "образь когось", created_at: at)
      create(:point, chat: chat, user: olya, amount: -10, reason: "RPS: камінь < папір", created_at: at)
      create(:point, chat: chat, user: olya, amount: 10, reason: "RPS: камінь > ножиці", created_at: at)
      create(:point, chat: chat, user: olya, amount: -25, created_at: at, activity: create(:activity, :coffee, chat: chat, user: olya))
      gift(petro, create(:message, chat: chat, user: olya), -100, at: at)

      expect(data.dig("points", "spent")).to eq([ { "user_id" => olya.id, "total" => 150 } ])
      expect(data.dig("points", "rps")).to eq([ { "user_id" => olya.id, "wins" => 1, "losses" => 1 } ])
    end
  end

  describe "titles" do
    it "finds the night gatos, the longest streak and the longest break" do
      gato(olya, 5, 1, 3)
      gato(olya, 5, 2, 9)
      gato(olya, 5, 3, 9)
      gato(petro, 5, 1, 9)
      gato(petro, 5, 11, 9)

      expect(title("night_gato")).to include("user_ids" => [ olya.id ], "value" => 1)
      expect(title("gato_streak")).to include("user_ids" => [ olya.id ], "value" => 3)
      expect(title("gato_break")).to include("user_ids" => [ petro.id ], "value" => 10, "periods" => [ %w[2026-05-01 2026-05-11] ])
    end

    it "counts messages and reactions of members, not the bot, and shares a tie" do
      liked = { "users" => {}, "totals" => { "👍" => 2, "🔥" => 1 } }
      create(:message, chat: chat, user: olya, reactions: liked, created_at: now - 1.day)
      create(:message, chat: chat, user: petro, created_at: now - 1.day)
      create(:message, chat: chat, user: nil, role: :assistant, reactions: liked, created_at: now - 1.day)

      expect(data["messages_since"]).to eq("2026-12-30")
      expect(title("talker")).to include("user_ids" => [ olya.id, petro.id ].sort, "value" => 1)
      expect(title("most_reactions")).to include("user_ids" => [ olya.id ], "value" => 3)
    end
  end

  describe "Гатун року" do
    it "is whoever has the most gatos" do
      gato(olya, 5, 1, 9)
      gato(petro, 5, 1, 9)
      gato(petro, 5, 2, 9)

      expect(data["winner_ids"]).to eq([ petro.id ])
    end

    it "is shared on a tie, and nobody without gatos" do
      activity(:coffee, olya, 11, 1, 9)
      expect(data["winner_ids"]).to eq([])

      gato(olya, 5, 1, 9)
      gato(petro, 5, 1, 9)
      again = described_class.new(chat: chat, year: 2026, now: now).call
      expect(again["winner_ids"]).to eq([ olya.id, petro.id ].sort)
    end
  end

  it "has no row for a member with fewer than 10 gatos, coffees and sets" do
    9.times { |day| gato(olya, 5, day + 1, 9) }
    9.times { |day| gato(petro, 5, day + 1, 9) }
    activity(:coffee, petro, 11, 1, 9)

    expect(data["members"].pluck("user_id")).to eq([ petro.id ])
  end

  it "has a row per member with their own numbers" do
    stub_const("Gatylnia::YearRecapBuilder::MIN_FOR_CARD", 1)
    gato(olya, 5, 1, 9)
    gato(olya, 5, 2, 9)
    activity(:coffee, petro, 11, 1, 9)
    activity(:push_ups, olya, 11, 1, 9)
    create(:point, chat: band, user: olya, amount: 70, created_at: now - 1.day)

    expect(data["members"]).to eq([
      { "user_id" => olya.id, "gatos" => 2, "gato_months" => [ 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0 ], "gato_record" => { "date" => "2026-05-01", "total" => 1 }, "gato_streak" => 2,
        "coffee" => 0, "push_ups" => 1, "points" => 70 },
      { "user_id" => petro.id, "gatos" => 0, "gato_months" => [ 0 ] * 12, "gato_record" => nil, "gato_streak" => 0,
        "coffee" => 1, "push_ups" => 0, "points" => 0 }
    ])
  end

  it "finds the funniest messages in both chats" do
    [ chat, band ].each do |place|
      joke = create(:message, chat: place, user: petro, created_at: now - 1.day)
      create(:message, chat: place, user: olya, content: "ахахах", reply_to: joke, created_at: now - 1.day)
    end

    expect(data["funniest"].map { |row| row["chat_id"] }).to contain_exactly(chat.id, band.id)
    expect(data["funniest_since"]).to eq((now - 1.day).to_date.iso8601)
  end

  it "runs the same number of queries however much there is" do
    count = lambda do
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
        described_class.new(chat: chat, year: 2026, points_chats: [ chat, band ], now: now).call
      end
      queries
    end
    gato(olya, 5, 1, 9)
    joke = create(:message, chat: band, user: petro, telegram_message_id: 500, created_at: now - 1.day)
    gift(olya, create(:message, chat: chat, user: petro), 100, at: now - 1.day)
    create(:message, chat: band, user: olya, telegram_message_id: 501, content: "ахахах", created_at: now - 1.day)
    create(:message, chat: band, user: olya, telegram_message_id: 502, content: "хахаха", reply_to: joke, created_at: now - 1.day)
    before = count.call

    3.times do |index|
      another = create(:message, chat: band, user: petro, telegram_message_id: 600 + (index * 10), created_at: now - 1.day)
      create(:message, chat: band, user: olya, telegram_message_id: 601 + (index * 10), content: "ахахах", created_at: now - 1.day)
      create(:message, chat: band, user: olya, telegram_message_id: 602 + (index * 10), content: "ахахах", reply_to: another, created_at: now - 1.day)
    end

    create_list(:user, 3).each_with_index do |user, index|
      gato(user, 6, index + 1, 9)
      gift(user, create(:message, chat: chat, user: petro), 50, at: now - index.hours - 1.hour)
    end

    expect(count.call).to eq(before)
  end
end
