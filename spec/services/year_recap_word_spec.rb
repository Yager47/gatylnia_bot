require "rails_helper"

RSpec.describe YearRecapWord do
  subject(:result) { count }

  let(:chat) { create(:chat) }
  let(:olya) { create(:user) }
  let(:petro) { create(:user) }
  let(:ivan) { create(:user) }
  let(:noon) { Time.zone.local(2026, 12, 25, 12) }
  let(:saved) { nil }

  def count(saved_before = saved, upto: noon + 1.day)
    described_class.new(saved: saved_before, chats: [ chat ], range: Time.zone.local(2026)..upto, stems: { "твар" => /твар/i }, plural: /тварі/i).to_h
  end

  def write(user, text, at: noon, **attributes)
    create(:message, chat: chat, user: user, content: text, created_at: at, **attributes)
  end

  def pairs(data = result)
    data["pairs"].map(&:values)
  end

  it "takes a short message to be about whoever wrote just before" do
    write(petro, "привіт")
    write(ivan, "давно", at: noon - 1.minute)
    write(olya, "ну тварь", at: noon + 1.minute)

    expect(pairs).to eq([ [ olya.id, petro.id, 1 ] ])
    expect(result).to include("days" => { "2026-12-25" => 1 }, "stems" => { "твар" => 1 }, "authors" => [ { "user_id" => olya.id, "total" => 1 } ])
  end

  it "takes a reply to be about its message's author, recorded or not" do
    write(petro, "привіт")
    write(olya, "тварь", reply_to: write(ivan, "давно", at: noon - 1.day))
    create(:chat_user, chat: chat, user: ivan)
    write(olya, "тварь", reply_snapshot: { "user_telegram_id" => ivan.telegram_id })
    write(olya, "тварь", reply_snapshot: { "user_name" => [ ivan.first_name, ivan.last_name ].compact.join(" ") })
    write(olya, "тварь", reply_snapshot: { "user_telegram_id" => "1" })

    expect(pairs).to eq([ [ olya.id, ivan.id, 3 ] ])
  end

  it "counts a longer message as about someone only with a «ти»" do
    write(petro, "привіт")
    write(olya, "якась тварь перейшла мені дорогу", at: noon + 1.second)
    write(olya, "яка ж ти все-таки тварь", at: noon + 2.seconds)

    expect(pairs).to eq([ [ olya.id, petro.id, 1 ] ])
    expect(result["days"]).to eq("2026-12-25" => 2)
  end

  it "is about nobody after a long silence, to the bot or to oneself" do
    write(petro, "привіт", at: noon - 6.minutes)
    write(olya, "тварь")
    write(olya, "тварь", reply_to: write(nil, "Гатіння", role: :assistant))
    write(olya, "тварь", reply_to: write(olya, "я"))

    expect(pairs).to be_empty
  end

  it "counts the plural as said to everyone" do
    write(petro, "привіт")
    write(olya, "тварі", at: noon + 1.second)
    write(olya, "ви тварь", at: noon + 1.second)

    expect(result).to include("everyone" => 2, "pairs" => [])
  end

  it "counts the bot's own messages apart" do
    write(nil, "сам ти тварь", role: :assistant)

    expect(result).to include("bot" => 1, "days" => {}, "authors" => [])
  end

  context "with an earlier result" do
    let(:saved) do
      { "until" => noon.iso8601(6), "days" => { "2026-05-01" => 7, "2026-12-25" => 1 }, "everyone" => 3, "nicknames" => { ivan.id.to_s => [ "ванька" ] },
        "pairs" => [ { "from" => olya.id, "to" => petro.id, "total" => 5 } ] }
    end

    it "adds only the messages after it" do
      write(petro, "тварь")
      write(olya, "тварь", at: noon + 1.minute)

      expect(result).to include("days" => { "2026-05-01" => 7, "2026-12-25" => 2 }, "everyone" => 3)
      expect(pairs).to eq([ [ olya.id, petro.id, 6 ] ])
    end

    it "prefers whoever is named, but not the author" do
      write(petro, "привіт")
      write(olya, "Ванька — тварь", at: noon + 1.second)
      write(ivan, "ванька не тварь", at: noon + 2.seconds)

      expect(pairs).to eq([ [ olya.id, petro.id, 5 ], [ olya.id, ivan.id, 1 ], [ ivan.id, olya.id, 1 ] ].sort_by { |from, to, total| [ -total, from, to ] })
    end

    it "can be counted on from again without counting anything twice" do
      write(petro, "привіт")
      write(olya, "тварь", at: noon + 1.minute)
      first = JSON.parse(count(upto: noon + 1.hour).to_json)

      expect(count(first)).to eq(first.merge("until" => (noon + 1.day).iso8601(6)))
    end
  end

  it "takes two queries more for any number of messages" do
    write(petro, "привіт")
    5.times { write(olya, "тварь", reply_snapshot: { "user_telegram_id" => petro.telegram_id }) }
    queries = 0
    counter = ->(*, payload) { queries += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { result }

    expect(queries).to be <= 3
  end
end
