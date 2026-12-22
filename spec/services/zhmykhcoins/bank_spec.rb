require "rails_helper"

RSpec.describe Zhmykhcoins::Bank do
  let!(:gatylnia) { create(:chat, title: "Гатильня") }
  let!(:rozpach) { create(:chat, title: "ROZPACH", mode: :accountant) }
  let!(:petro) { create(:user, chats: [ gatylnia, rozpach ]) }
  let!(:olga) { create(:user, chats: [ gatylnia, rozpach ]) }
  let(:new_year) { Time.zone.local(2027, 1, 1) }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("ZHMYKHCOINS_BANK_CHAT_IDS").and_return("#{rozpach.telegram_id}, #{gatylnia.telegram_id}")
  end

  def bank(chat = gatylnia)
    described_class.new(chat)
  end

  def openings
    Point.where(reason: described_class::OPENING_REASON)
  end

  it "keeps each chat apart, with everything ever given, until the new year" do
    travel_to(new_year - 1.second)
    create(:point, user: petro, chat: gatylnia, amount: -70, created_at: 1.year.ago)
    create(:point, user: petro, chat: rozpach, amount: 500)

    expect(bank.balance(petro)).to eq(-70)
    expect(bank(rozpach).balances).to eq(petro.id => 500)
    expect(openings).to be_empty
  end

  describe "from the new year" do
    before { travel_to(new_year) }

    it "starts everyone over with 1000, once, leaving the old points in place" do
      old = create(:point, user: petro, chat: rozpach, amount: 37_000, created_at: new_year - 1.second)

      2.times { expect(bank.balances).to eq(petro.id => 1000, olga.id => 1000) }
      expect(bank(rozpach).balance(petro)).to eq(1000)
      expect(openings.count).to eq(2)
      expect(Point.exists?(old.id)).to be(true)
    end

    it "opens Гатун року, as the recap announced it, with 2000" do
      YearRecap.record!(gatylnia, 2026, { "winner_ids" => [ olga.id ] })
      YearRecap.record!(rozpach, 2026, { "releases" => 3 })
      create(:entry, user: petro, chat: gatylnia, created_at: new_year - 1.hour)

      expect(bank.balances).to eq(petro.id => 1000, olga.id => 2000)
    end

    it "goes by the year's entries when no recap was posted, a tie sharing the prize" do
      create(:entry, user: petro, chat: gatylnia, created_at: new_year - 1.hour)
      create(:entry, user: olga, chat: gatylnia, created_at: new_year - 2.hours)
      create(:entry, user: olga, chat: gatylnia, created_at: new_year - 2.years)

      expect(bank.balances).to eq(petro.id => 2000, olga.id => 2000)
    end

    it "shares one balance between the listed chats and no others" do
      other = create(:chat)
      petro.chat_users.create!(chat: other)
      bank.open
      create(:point, user: petro, chat: rozpach, amount: 200)
      create(:point, user: petro, chat: gatylnia, amount: -50)
      create(:point, user: petro, chat: other, amount: 5)

      expect(bank.balance(petro)).to eq(1150)
      expect(bank(rozpach).balance(petro)).to eq(1150)
      expect(bank(other).balance(petro)).to eq(1005)
    end

    it "opens for a member who joins later" do
      bank.open
      ivan = create(:user, chats: [ rozpach ])

      expect(bank.balance(ivan)).to eq(1000)
      expect(openings.count).to eq(3)
    end

    it "spends from the shared balance, never below zero" do
      expect(bank.spend(petro, 700, reason: "a")).to have_attributes(chat: gatylnia, amount: -700)
      expect(bank(rozpach).spend(petro, 301, reason: "b")).to be_nil
      expect(bank.balance(petro)).to eq(300)
    end

    it "covers a debt back up to zero and leaves other balances alone" do
      bank.open
      create(:point, user: petro, chat: rozpach, amount: -1025)

      [ petro, olga ].each { |user| bank.cover_debt(user) }

      expect(bank.balances).to eq(petro.id => 0, olga.id => 1000)
    end
  end
end
