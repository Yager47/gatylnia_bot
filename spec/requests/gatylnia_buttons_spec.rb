require "rails_helper"

RSpec.describe "Гатильня menu buttons", type: :request do
  let!(:chat) { create(:chat, telegram_id: "-1001234567890", mode: :default) }
  let!(:petro) { create(:user, telegram_id: "555", first_name: "Петро", last_name: nil, username: "petro", chats: [ chat ]) }
  let!(:olga) { create(:user, telegram_id: "777", first_name: "Ольга", last_name: nil, username: "olga", chats: [ chat ]) }

  before { travel_to Time.zone.local(2026, 12, 23, 18) }

  # The menu's message id; the fake client numbers what the bot sends from 1001.
  def press(data, from: petro, message_id: 500)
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

  def deleted_ids = fake_telegram.calls.filter_map { |name, params| params[:message_id] if name == :delete_message }

  def toast = fake_telegram.calls.reverse.find { |name, _| name == :answer_callback_query }.last[:text]

  it "plays rock-paper-scissors for whoever pressed, naming them, and stays open for another go" do
    press("gm:rps")
    expect(edited[:text]).to start_with("✂️ Камінь-ножиці-папір на 10")

    press("gm:rps:rock", from: olga)
    expect(sent[:text]).to start_with("Ольга: ")
    expect(fake_telegram.edited_messages.size).to eq(1)
    expect(Point.where.not(user: olga)).to be_empty
    expect(deleted_ids).to be_empty
  end

  it "answers the stats picked and deletes the menu" do
    create(:entry, chat: chat, user: olga)
    press("gm:gato:day")

    expect(sent[:text]).to eq("Сьогоднішні гатуни:\n\nОльга: 1")
    expect(fake_telegram.edited_messages).to be_empty
    expect(deleted_ids).to eq([ 500 ])
  end

  describe "removing a gato" do
    let!(:entry) { create(:entry, chat: chat, user: petro, created_at: Time.zone.local(2026, 12, 23, 14, 20)) }

    before { press("gm:remove:gato") }

    it "asks first, naming the time, and removes that very one on Так" do
      expect(sent[:text]).to eq("Петро, видалити твоє гатіння (сьогодні о 14:20)?")
      expect(deleted_ids).to eq([ 500 ])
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

  it "tells only the presser's own balance, naming them" do
    create(:point, chat: chat, user: olga, amount: 40)
    create(:point, chat: chat, user: petro, amount: 700)
    press("gm:balance", from: olga)

    expect(sent[:text]).to eq("Ольга: У тебе 40 жмихкоїнів.")
  end

  describe "a paid order" do
    let!(:savings) { create(:point, chat: chat, user: petro, amount: 200) }

    before { allow(Ai).to receive(:compose).and_return("Заходить басист у бар") }

    def balance = Zhmykhcoins.balance(petro, chat)

    it "asks first, then writes and charges once however often Так is pressed" do
      press("gm:anecdote")
      expect(sent[:text]).to eq("Петро, анекдот за 50 жмихкоїнів. Точно?")
      expect(deleted_ids).to eq([ 500 ])
      expect(balance).to eq(200)
      yes, no = sent[:reply_markup].inline_keyboard.first.map(&:callback_data)
      prompt_id = chat.messages.assistant.last.telegram_message_id

      press(yes, message_id: prompt_id)
      expect(sent[:text]).to eq("Петро замовив анекдот за 50 жмихкоїнів:\n\nЗаходить басист у бар")
      expect(edited).to include(message_id: prompt_id, text: "Петро: 😂 Анекдот")
      expect(edited).not_to have_key(:reply_markup)

      [ yes, no ].each do |data|
        press(data, message_id: prompt_id)
        expect(toast).to eq("Ця кнопка вже не діє")
      end
      expect(Ai).to have_received(:compose).once
      expect(balance).to eq(150)
    end

    it "roasts somebody else for 150" do
      press("gm:roast")
      expect(sent[:text]).to eq("Петро, образа для когось випадкового за 150 жмихкоїнів. Точно?")
      press("buy:roast:#{petro.id}:yes", message_id: chat.messages.assistant.last.telegram_message_id)

      expect(sent[:text]).to include("@olga Заходить басист")
      expect(balance).to eq(50)
    end

    it "costs nothing on Ні, or on anyone else's press" do
      press("gm:anecdote")
      prompt_id = chat.messages.assistant.last.telegram_message_id

      press("buy:anecdote:#{petro.id}:yes", from: olga, message_id: prompt_id)
      expect(toast).to eq("Це не твоє замовлення")
      press("buy:anecdote:#{petro.id}:no", message_id: prompt_id)
      expect(edited[:text]).to eq("Петро: Ок, не треба.")

      expect(Ai).not_to have_received(:compose)
      expect(balance).to eq(200)
    end

    it "takes no confirmation on another message, or after the mode changed" do
      press("buy:anecdote:#{petro.id}:yes", message_id: 9999)
      press("gm:anecdote")
      prompt_id = chat.messages.assistant.last.telegram_message_id
      chat.update!(mode: :accountant)
      press("buy:anecdote:#{petro.id}:yes", message_id: prompt_id)

      expect(toast).to eq("Ця кнопка вже не діє")
      expect(balance).to eq(200)
    end

    it "refuses at once when the balance doesn't cover it" do
      savings.update!(amount: 100)
      press("gm:roast")
      expect(sent[:text]).to eq("Петро: Це коштує 150 жмихкоїнів, а в тебе 100 жмихкоїнів. Спершу назбирай.")
      expect(sent).not_to have_key(:reply_markup)

      Point.delete_all
      press("gm:anecdote")
      expect(sent[:text]).to end_with("Точно?")
    end

    it "refuses an anecdote too under the new rules" do
      travel_to Time.zone.local(2027, 1, 2, 12)
      create(:point, chat: chat, user: petro, amount: -(balance - 10))
      press("gm:anecdote")

      expect(sent[:text]).to start_with("Петро: Це коштує 50 жмихкоїнів, а в тебе 10")
    end
  end
end
