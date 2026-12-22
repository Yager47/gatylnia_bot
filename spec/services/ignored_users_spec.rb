require "rails_helper"

RSpec.describe "IGNORED_USER_IDS" do
  let!(:chat) { create(:chat) }
  let!(:petro) { create(:user, first_name: "Петро", last_name: nil, chats: [ chat ]) }
  let!(:guest) { create(:user, first_name: "Гість", last_name: nil, chats: [ chat ]) }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("IGNORED_USER_IDS").and_return("1, #{guest.telegram_id}")
    [ petro, guest ].each { |user| create(:entry, user: user, chat: chat) }
  end

  def ask(text)
    Response::BotCommand.new(user: petro, chat: chat, text: "@test_bot #{text}").call
  end

  it "leaves the account out of the members, balances and gato stats" do
    expect(chat.users).to eq([ petro ])
    expect(ask("баланс")).to include("Петро")
    expect(ask("гатуни за день")).to include("Петро: 1")
    expect(ask("баланс") + ask("гатуни за день")).not_to include("Гість")
  end

  it "gives it no opening жмихкоїни" do
    travel_to Time.zone.local(2027, 1, 1)

    expect(Zhmykhcoins::Bank.new(chat).balances.keys).to eq([ petro.id ])
  end

  it "still counts its gatos in the year recap" do
    data = Gatylnia::YearRecapBuilder.new(chat: chat, year: Time.current.year).call

    expect(data.to_json).to include("\"user_id\":#{guest.id}")
  end
end
