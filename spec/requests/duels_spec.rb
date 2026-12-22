require "rails_helper"

RSpec.describe "Duels", type: :request do
  let!(:chat) { create(:chat, telegram_id: "-1001234567890", mode: :accountant, camerton_enabled: false) }
  let!(:olga) { create(:user, telegram_id: "1", username: "olga", first_name: "Ольга", last_name: nil, chats: [ chat ]) }
  let!(:petro) { create(:user, telegram_id: "2", username: "Petro_X", first_name: "Петро", last_name: nil, chats: [ chat ]) }
  let!(:ivan) { create(:user, telegram_id: "3", username: "ivan", first_name: "Іван", last_name: nil, chats: [ chat ]) }

  before { travel_to Time.zone.local(2027, 1, 5, 12) }

  def post_update(payload)
    @update_id = @update_id.to_i + 1
    perform_enqueued_jobs(only: ProcessTelegramUpdateJob) do
      post "/telegram/webhook", params: payload.merge(update_id: @update_id), headers: { "X-Telegram-Bot-Api-Secret-Token" => ENV.fetch("TELEGRAM_WEBHOOK_SECRET") }, as: :json
    end
  end

  def from(user)
    telegram_from(id: user.telegram_id.to_i, first_name: user.first_name, last_name: nil, username: user.username)
  end

  def say(user, text, reply_to: nil, **extra)
    extra[:reply_to_message] = telegram_message(text: "жарт", message_id: 7, from: from(reply_to)) if reply_to
    post_update(message_update(text: text, message_id: 100 + @update_id.to_i, from: from(user), **extra))
  end

  def press(user, action, round: Duel.last.round)
    post_update(callback_query: {
      id: "cq", from: from(user), data: "duel:#{Duel.last.id}:#{round}:#{action}", chat_instance: "1",
      message: { message_id: Duel.last.telegram_message_id, date: Time.current.to_i, chat: telegram_chat, text: "…" }
    })
  end

  def toast
    fake_telegram.calls.reverse.find { |name, _| name == :answer_callback_query }.last[:text]
  end

  def screen
    fake_telegram.edited_messages.last[:text]
  end

  def answer
    fake_telegram.sent_messages.last[:text]
  end

  def balances
    [ olga, petro ].map { |user| Zhmykhcoins.balance(user, chat) }
  end

  it "goes from the challenge to the prize, without Camerton" do
    say(olga, "дуель 300", reply_to: petro)

    offer = fake_telegram.sent_messages.sole
    expect(offer[:text]).to include("Дуель на 300 жмихкоїнів", "Ольга кидає виклик: @Petro_X", "Переможець забирає обидві ставки")
    expect(offer[:reply_markup].inline_keyboard.first.map(&:text)).to eq(%w[Прийняти Злякатись])
    expect(balances).to eq([ 1000, 1000 ])

    press(petro, "yes")
    expect(balances).to eq([ 700, 700 ])
    expect(fake_telegram.edited_messages.last[:reply_markup].inline_keyboard.first.size).to eq(3)

    press(olga, "rock")
    expect(toast).to eq("Твій вибір: 🪨 Камінь")
    expect(screen).to include("Ольга: вже з вибором ✅", "Петро: думає 🤔")
    expect(screen).not_to include("Камінь")

    press(petro, "scissors")
    expect(screen).to include("Ольга: 🪨 Камінь", "Петро: ✂️ Ножиці", "Перемагає Ольга: +300 жмихкоїнів", "Петро: -300 жмихкоїнів")
    expect(fake_telegram.edited_messages.last).not_to have_key(:reply_markup)
    expect(balances).to eq([ 1300, 700 ])
    expect(Duel.sole).to have_attributes(status: "finished", winner: olga)
    expect(chat.messages.find_by(telegram_message_id: Duel.sole.telegram_message_id).content).to eq(screen)
  end

  it "plays another round on a draw, where a late press of the old round doesn't count" do
    say(olga, "@test_bot дуель @petro_x 50")
    press(petro, "yes")
    press(olga, "paper")
    press(petro, "paper")
    expect(screen).to include("раунд 2", "Нічия, в обох 📄 Папір")

    press(petro, "rock", round: 1)
    expect(toast).to eq("Це кнопка з минулого раунду")
    expect(Duel.sole.opponent_pick).to be_nil

    press(olga, "paper")
    press(petro, "scissors")
    expect(balances).to eq([ 950, 1050 ])
  end

  it "keeps the first pick" do
    say(olga, "дуель 10", reply_to: petro)
    press(petro, "yes")
    press(petro, "rock")
    press(petro, "paper")

    expect(toast).to eq("Ти вже з вибором: 🪨 Камінь")
    expect(Duel.sole.opponent_pick).to eq("rock")
  end

  it "lets only the opponent answer and only the players pick" do
    say(olga, "дуель 10", reply_to: petro)

    press(olga, "yes")
    expect(toast).to eq("Чекаємо на відповідь суперника")
    press(ivan, "yes")
    expect(toast).to eq("Це не твоя дуель")
    expect(Duel.sole).to be_offered

    press(petro, "yes")
    press(ivan, "rock")
    expect(toast).to eq("Це не твоя дуель")
  end

  it "ends when the opponent runs, costing nothing, and stays ended" do
    say(olga, "дуель 10", reply_to: petro)
    press(petro, "no")
    expect(screen).to include("🐔 Петро тікає")

    press(petro, "yes")
    expect(toast).to eq("Ця дуель уже закінчилась")
    expect(balances).to eq([ 1000, 1000 ])
  end

  it "is off when a player can't cover the stake any more by the time it's accepted" do
    say(olga, "дуель 300", reply_to: petro)
    Zhmykhcoins.spend(olga, chat, 701, reason: "x")
    press(petro, "yes")

    expect(Duel.sole).to be_cancelled
    expect(balances).to eq([ 299, 1000 ])
  end

  it "refuses a stake one of them doesn't have, themselves, strangers and a missing opponent" do
    say(olga, "дуель 1001", reply_to: petro)
    expect(answer).to eq("Не вийде: Ольга має лише 1000 жмихкоїнів.")
    say(olga, "дуель 5", reply_to: olga)
    expect(answer).to start_with("Сам із собою?")
    say(olga, "@test_bot дуель @nobody 5")
    expect(answer).to start_with("Такої людини тут нема")
    [ "@test_bot дуель", "@test_bot дуель 5", "@test_bot дуель @petro_x 0" ].each do |text|
      say(olga, text)
      expect(answer).to eq(Duels::Challenge::USAGE)
    end
    expect(Duel.count).to eq(0)
  end

  it "ignores talk about duels, and everything before the new year" do
    say(olga, "дуель 300")
    say(olga, "дуель була топ", reply_to: petro)
    travel_to Time.zone.local(2026, 12, 31, 12)
    say(olga, "дуель 300", reply_to: petro)

    expect(Duel.count).to eq(0)
    expect(fake_telegram.sent_messages).to be_empty
  end

  it "works in default mode" do
    chat.update!(mode: :default)
    say(olga, "дуель 300", reply_to: petro)

    expect(Duel.sole).to be_offered
    expect(fake_telegram.sent_messages.size).to eq(1)
  end

  describe "when time runs out" do
    before do
      say(olga, "дуель 300", reply_to: petro)
      press(petro, "yes")
      press(olga, "rock")
    end

    it "returns both stakes, once" do
      travel 1.hour
      2.times { ExpireDuelJob.perform_now(Duel.sole) }

      expect(balances).to eq([ 1000, 1000 ])
      expect(screen).to include("⌛ Час вийшов")
      expect(fake_telegram.edited_messages.last).not_to have_key(:reply_markup)
    end

    it "doesn't close a duel that got more time" do
      travel 59.minutes
      ExpireDuelJob.perform_now(Duel.sole)

      expect(Duel.sole).to be_playing
      expect(ExpireDuelJob).to have_been_enqueued.with(Duel.sole).twice
    end

    it "counts a press that comes before the job as too late" do
      travel 1.hour
      press(petro, "paper")

      expect(toast).to eq("Ця дуель уже закінчилась")
      expect(Duel.sole).to be_expired
      expect(balances).to eq([ 1000, 1000 ])
    end

    it "returns the stakes even if Telegram refuses the edit" do
      travel 1.hour
      allow(fake_telegram).to receive(:edit_message_text).and_raise(Faraday::ConnectionFailed, "down")

      expect { ExpireDuelJob.perform_now(Duel.sole) }.to raise_error(Faraday::ConnectionFailed)
      expect(balances).to eq([ 1000, 1000 ])
    end
  end

  describe "on New Year's Eve, once the recap has announced them" do
    let(:band) { create(:chat) }

    before do
      travel_to Time.zone.local(2026, 12, 31, 23, 50)
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("ZHMYKHCOINS_BANK_CHAT_IDS").and_return("#{band.telegram_id},#{chat.telegram_id}")
      band.year_recap_deliveries.create!(year: 2026, parts: [ { "text" => "💰", "announcement" => true } ], sent_count: 1)
      [ olga, petro ].each { |user| create(:point, user: user, chat: chat, amount: 5000) }
      say(olga, "дуель 5000", reply_to: petro)
      press(petro, "yes")
      press(olga, "rock")
    end

    it "plays for the old жмихкоїни" do
      press(petro, "scissors")

      expect(balances).to eq([ 10_000, 0 ])
      expect(Response::Help.new(chat: chat).text).to include("дуель 300")
    end

    it "pays nothing new when it ends, or runs out, after midnight" do
      travel_to Time.zone.local(2027, 1, 1, 0, 5)
      press(petro, "scissors")
      expect(Duel.sole).to be_finished
      expect(balances).to eq([ 1000, 1000 ])

      Duel.sole.update!(status: :playing, winner: nil, expires_at: 1.minute.ago)
      ExpireDuelJob.perform_now(Duel.sole)
      expect(balances).to eq([ 1000, 1000 ])
    end
  end

  it "is in the help from the new year" do
    expect(Response::Help.new(chat: chat).text).to include("дуель 300")
    travel_to Time.zone.local(2026, 12, 31)
    expect(Response::Help.new(chat: chat).text).not_to include("дуель")
  end
end
