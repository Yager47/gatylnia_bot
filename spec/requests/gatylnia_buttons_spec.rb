require "rails_helper"

RSpec.describe "Гатильня menu buttons", type: :request do
  let!(:chat) { create(:chat, telegram_id: "-1001234567890", mode: :default) }
  let!(:petro) { create(:user, telegram_id: "555", first_name: "Петро", last_name: nil, username: "petro", chats: [ chat ]) }
  let!(:olga) { create(:user, telegram_id: "777", first_name: "Ольга", last_name: nil, username: "olga", chats: [ chat ]) }

  before { travel_to Time.zone.local(2026, 12, 23, 18) }

  def press(data, from: petro, message_id: 1001)
    @update_id = @update_id.to_i + 1
    payload = {
      update_id: @update_id,
      callback_query: {
        id: "cq", from: telegram_from(id: from.telegram_id.to_i, first_name: from.first_name, last_name: nil, username: from.username), data: data, chat_instance: "1",
        message: { message_id: message_id, date: Time.current.to_i, chat: telegram_chat, text: "…" }
      }
    }
    perform_enqueued_jobs do
      post "/telegram/webhook", params: payload, headers: { "X-Telegram-Bot-Api-Secret-Token" => ENV.fetch("TELEGRAM_WEBHOOK_SECRET") }, as: :json
    end
  end

  def sent = fake_telegram.sent_messages.last

  def edited = fake_telegram.edited_messages.last

  def toast = fake_telegram.calls.reverse.find { |name, _| name == :answer_callback_query }.last[:text]

  it "plays rock-paper-scissors for whoever pressed, naming them, and stays open for another go" do
    press("gm:rps")
    expect(edited[:text]).to start_with("✂️ Камінь-ножиці-папір на 10")

    press("gm:rps:rock", from: olga)
    expect(sent[:text]).to start_with("Ольга: ")
    expect(fake_telegram.edited_messages.size).to eq(1)
    expect(Point.where.not(user: olga)).to be_empty
  end

  it "answers the stats picked and returns to the main menu" do
    create(:entry, chat: chat, user: olga)
    press("gm:gato:day")

    expect(sent[:text]).to eq("Сьогоднішні гатуни:\n\nОльга: 1")
    expect(edited[:text]).to eq("🚽 Гатильня — що робимо?")
  end

  describe "removing a gato" do
    let!(:entry) { create(:entry, chat: chat, user: petro, created_at: Time.zone.local(2026, 12, 23, 14, 20)) }

    before { press("gm:remove:gato") }

    it "asks first, naming the time, and removes that very one on Так" do
      expect(sent[:text]).to eq("Петро, видалити твоє гатіння (сьогодні о 14:20)?")
      newer = create(:entry, chat: chat, user: petro)
      yes = sent[:reply_markup].inline_keyboard.first.first

      2.times { press(yes.callback_data, message_id: 1002) }

      expect(chat.entries).to eq([ newer ])
      expect(fake_telegram.edited_messages[-2][:text]).to start_with("Петро: Твоє останнє гатіння видалено.")
      expect(edited[:text]).to eq("Цього запису вже нема.")
      expect(edited).not_to have_key(:reply_markup)
    end

    it "keeps it on Ні, and on anyone else's press" do
      press("drop:gato:#{entry.id}:yes", from: olga)
      expect(toast).to eq("Це не твій запис")
      press("drop:gato:#{entry.id}:no")
      expect(edited[:text]).to eq("Петро: Ок, лишаю.")

      expect(chat.entries).to eq([ entry ])
    end

    it "can't reach another chat's record" do
      other = create(:entry, user: petro)
      press("drop:gato:#{other.id}:yes")

      expect(Entry.exists?(other.id)).to be(true)
    end
  end

  it "removes a coffee with its reward" do
    coffee = create(:activity, :coffee, chat: chat, user: petro, occurred_at: 1.day.ago)
    Activities::Reward.new(coffee).grant
    press("gm:remove:coffee")
    expect(sent[:text]).to eq("Петро, видалити твою каву (22.12 о 18:00)?")

    press("drop:coffee:#{coffee.id}:yes")
    expect([ Activity.count, Point.count ]).to eq([ 0, 0 ])
  end

  it "says so when there's nothing to remove" do
    press("gm:remove:coffee")

    expect(sent[:text]).to eq("Петро: Ти ще тут не пив каву")
  end
end
