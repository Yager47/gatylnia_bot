require "rails_helper"

# What members see once Zhmykhcoins::NEW_RULES_FROM has come.
RSpec.describe "Жмихкоїни from January 1, 2027" do
  let!(:gatylnia) { create(:chat, title: "Гатильня") }
  let!(:rozpach) { create(:chat, title: "ROZPACH", mode: :accountant) }
  let!(:petro) { create(:user, first_name: "Петро", last_name: nil, chats: [ gatylnia, rozpach ]) }
  let!(:olga) { create(:user, first_name: "Ольга", last_name: nil, chats: [ gatylnia, rozpach ]) }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("ZHMYKHCOINS_BANK_CHAT_IDS").and_return("#{rozpach.telegram_id},#{gatylnia.telegram_id}")
    travel_to Time.zone.local(2027, 1, 1, 12)
  end

  def reply_with(text, from: petro, to: olga, chat: gatylnia)
    message = { from: { id: to.telegram_id.to_i }, text: "жарт" }.with_indifferent_access
    Response::Reply.new(user: from, chat: chat, text: text, reply_to_message: message).call
  end

  def ask(text, user: petro, chat: gatylnia)
    Response::BotCommand.new(user: user, chat: chat, text: "@test_bot #{text}").call
  end

  def balance(user)
    Zhmykhcoins.balance(user, gatylnia)
  end

  def set_balance(user, amount)
    create(:point, user: user, chat: rozpach, amount: amount - balance(user))
  end

  describe "giving" do
    it "is free for the first 100 a day over both chats, then comes from the giver's balance" do
      expect(reply_with("+60")).to eq("Ольга отримує +60 жмихкоїнів по причині: \n\"жарт\"")
      expect(reply_with("+300", chat: rozpach)).to eq(
        "Ольга отримує +300 жмихкоїнів по причині: \n\"жарт\"\n\nЗ твоєї кишені: 260, лишилось 740 жмихкоїнів"
      )
      expect([ balance(petro), balance(olga) ]).to eq([ 740, 1360 ])
    end

    it "has no daily limit and is cut to what the giver has" do
      expect(reply_with("+5000")).to include("отримує +1100 ", "Дав 1100 з 5000, на більше не вистачає", "лишилось 0 жмихкоїнів")
      expect(reply_with("+1")).to eq("Безкоштовна сотня на сьогодні вже роздана, а своїх у тебе нуль. Приходь завтра")
      expect([ balance(petro), balance(olga) ]).to eq([ 0, 2100 ])
    end

    it "is free again after Kyiv midnight" do
      reply_with("+100")
      travel_to Time.zone.local(2027, 1, 2)

      expect(reply_with("+100")).not_to include("кишені")
    end
  end

  describe "taking" do
    it "costs the taker half, rounded up, and doesn't use the free 100" do
      expect(reply_with("-101")).to end_with("З твоєї кишені: 51, лишилось 949 жмихкоїнів")
      expect([ balance(petro), balance(olga) ]).to eq([ 949, 899 ])
      expect(ask("ліміт")).to eq("Сьогодні можеш дати ще 100 жмихкоїнів безкоштовно, далі зі своєї кишені, там 949")
    end

    it "takes no more than there is" do
      set_balance(olga, 30)

      expect(reply_with("-100")).to include("отримує -30 ", "Забрав 30 з 100", "З твоєї кишені: 15")
      expect(reply_with("-100")).to eq("Ольга вже на нулі, забирати нема шо")
      expect([ balance(petro), balance(olga) ]).to eq([ 985, 0 ])
    end

    it "takes no more than the taker can pay for" do
      set_balance(petro, 5)

      expect(reply_with("-100")).to include("отримує -10 ", "лишилось 0 жмихкоїнів")
      expect(reply_with("-100")).to eq("Забрати коштує половину, а в тебе нуль")
    end
  end

  describe "never below zero" do
    before { set_balance(petro, 9) }

    it "refuses rock-paper-scissors without the stake" do
      expect(Response::RpsGame.new(user: petro, user_weapon: "камінь", chat: gatylnia).call).to eq(Zhmykhcoins.not_enough(petro, gatylnia, 10))
      expect(balance(petro)).to eq(9)
    end

    it "refuses an anecdote without asking the AI" do
      allow(Ai).to receive(:compose)

      expect(Response::AiOrder.new(user: petro, command: "анекдот", chat: gatylnia).call).to eq(Zhmykhcoins.not_enough(petro, gatylnia, 50))
      expect(Ai).not_to have_received(:compose)
    end

    it "takes only what's left for a 4th coffee, then nothing" do
      create(:activity, :coffee, user: petro, chat: gatylnia, amount: 3, occurred_at: 1.hour.ago)
      fourth, fifth = [ 2, 1 ].map { |n| create(:activity, :coffee, user: petro, chat: gatylnia, occurred_at: n.minutes.ago) }

      expect(Activities::Reward.new(fourth).grant.amount).to eq(-9)
      expect(Activities::Reward.new(fifth).grant).to be_nil
      expect(balance(petro)).to eq(0)
    end

    it "stops at zero when a removed coffee's reward is already spent" do
      coffee = create(:activity, :coffee, user: petro, chat: gatylnia, occurred_at: 1.minute.ago)
      Activities::Reward.new(coffee).grant
      set_balance(petro, 0)

      Removals::Remover.new(user: petro, chat: gatylnia).coffee

      expect(balance(petro)).to eq(0)
    end
  end

  it "charges for an anecdote that was delivered" do
    allow(Ai).to receive(:compose).and_return("жарт")

    expect(Response::AiOrder.new(user: petro, command: "анекдот", chat: gatylnia).call).to include("жарт")
    expect(balance(petro)).to eq(950)
  end

  it "shows the shared balance in both chats, naming the other one" do
    set_balance(olga, 1250)

    expect(ask("баланс")).to eq("Баланс жмихкоїнів, спільний із чатом «ROZPACH»: \n\nОльга: 1250\nПетро: 1000")
    expect(ask("баланс", chat: rozpach)).to start_with("Баланс жмихкоїнів, спільний із чатом «Гатильня»:")
  end

  it "explains the new giving in the help" do
    expect(Response::Help.new(chat: gatylnia).text).to include("перші 100 на день даєш безкоштовно", "скільки ще можеш дати безкоштовно")
  end

  it "posts one weekly summary for both chats, in the first one, without the opening жмихкоїни" do
    reply_with("+100")
    monday = Time.zone.local(2027, 1, 4, 10)
    travel_to monday

    expect(Zhmykhcoins::WeeklySummary.new(rozpach, now: monday).text).to eq(
      "💰 Жмихкоїни за минулий тиждень:\n\n👑 Жмихкоїн тижня: Ольга, +100 жмихкоїнів\n\n" \
      "Ольга: +100 (разом 1100)\n\n🎁 Найщедріший: Петро, роздав 100"
    )
    expect(Zhmykhcoins::WeeklySummary.new(gatylnia, now: monday).text).to be_nil
  end
end
