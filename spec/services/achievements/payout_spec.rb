require "rails_helper"

RSpec.describe Achievements::Payout do
  let(:chat) { create(:chat, camerton_enabled: true) }
  let!(:olya) { create(:user, username: "olya", chats: [ chat ]) }
  let(:now) { Time.zone.local(2027, 2, 10, 12) }

  before { travel_to now }

  def balance
    Zhmykhcoins.balance(olya, chat)
  end

  def last_text
    fake_telegram.sent_messages.last[:text]
  end

  def check(code, winners)
    rule = Achievements::RULES.find { |candidate| candidate.code == code }
    allow(rule).to receive(:levels).and_return(winners.index_with(nil))
    Achievements::Checker.new(chat, rules: [ rule ]).call
  end

  def review_on(day)
    review = create(:review, chat: chat, user: olya, release: create(:release, :resolved), score: 7)
    create(:review_message, review: review, sent_at: Time.zone.local(2027, 2, day, 10))
    review
  end

  def streaks(day)
    travel_to Time.zone.local(2027, 2, day, 12)
    Achievements::Streaks.new(chat).call
  end

  it "has an amount for every achievement but Серія, which pays by milestone" do
    expect(described_class::AMOUNTS.keys).to match_array(Achievements::RULES.map(&:code) - [ "streak" ])
  end

  it "pays once, says so, and takes it back with the achievement" do
    2.times { check("song_marathon", [ olya.id ]) }
    expect(balance).to eq(1150)
    expect(last_text).to end_with(" (+150 жмихкоїнів)")

    check("song_marathon", [])
    expect(balance).to eq(1000)
    expect(last_text).to end_with(" (-150 жмихкоїнів)")
  end

  it "says nothing about жмихкоїни when an achievement brings none" do
    check("turncoat", [ olya.id ])

    expect(last_text).not_to include("жмихкоїн")
    expect(balance).to eq(1000)
  end

  it "takes no more than there is for Найзневаженіший камертон" do
    Zhmykhcoins.spend(olya, chat, 990, reason: "x")
    check("worst_sharer", [ olya.id ])

    expect(balance).to eq(0)
    expect(last_text).to end_with(" (-10 жмихкоїнів)")
  end

  it "pays Серія at days 3, 7, 10 and 15, and takes milestones back when reviews go" do
    reviews = (1..15).map { |day| review_on(day).tap { streaks(day) } }
    expect(balance).to eq(1000 + 30 + 75 + 100 + 50)
    expect(last_text).to eq("🔥 Серія @olya: 15 днів поспіль (+50 жмихкоїнів)")

    reviews.last.destroy!
    streaks(15)
    expect(balance).to eq(1205)

    streaks(17)
    expect(last_text).to eq("💔 Серія @olya закінчилась: 14 днів поспіль")
  end

  it "pays nothing before the new year" do
    travel_to Time.zone.local(2026, 12, 31, 12)
    check("song_marathon", [ olya.id ])

    expect(Point.count).to eq(0)
    expect(last_text).not_to include("жмихкоїн")
  end
end
