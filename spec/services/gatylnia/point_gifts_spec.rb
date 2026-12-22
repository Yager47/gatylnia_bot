require "rails_helper"

RSpec.describe Gatylnia::PointGifts do
  subject(:gifts) { described_class.new(chats: [ chat ], range: Time.zone.local(2026).all_year).all }

  let(:chat) { create(:chat) }
  let(:olya) { create(:user) }
  let(:petro) { create(:user) }
  let(:ivan) { create(:user) }
  let(:at) { Time.zone.local(2026, 6, 1, 12) }

  def said(user, text, at: self.at - 1.hour, **attributes)
    create(:message, chat: chat, user: user, content: text, created_at: at, **attributes)
  end

  def point(user, amount, at: self.at + 0.1, **attributes)
    create(:point, chat: chat, user: user, amount: amount, created_at: at, **attributes)
  end

  it "finds the giver and the message of a point that stores neither" do
    joke = said(petro, "жарт")
    said(olya, "+200", at: at, reply_to: joke)
    given = point(petro, 200)

    expect(gifts).to contain_exactly(have_attributes(
      point_id: given.id, chat_id: chat.id, giver_id: olya.id, receiver_id: petro.id,
      amount: 200, message_id: joke.telegram_message_id, text: "жарт"
    ))
  end

  it "reads the message from the snapshot when it wasn't recorded" do
    said(olya, "100", at: at, reply_snapshot: { telegram_message_id: 77, content: "підпис" })
    point(petro, 100)

    expect(gifts).to contain_exactly(have_attributes(message_id: 77, text: "підпис"))
  end

  it "keeps a gift whose message is unknown" do
    said(olya, "50", at: at)
    point(petro, 50, reason: "за діло")

    expect(gifts).to contain_exactly(have_attributes(giver_id: olya.id, message_id: nil, text: "за діло"))
  end

  it "matches a gift cut down to what was left of the budget" do
    said(olya, "-300", at: at, reply_to: said(petro, "фу"))
    point(petro, -100, giver: olya)

    expect(gifts.sole.amount).to eq(-100)
  end

  it "tells apart two gifts sent at the same moment" do
    first = said(petro, "перше")
    second = said(ivan, "друге")
    said(olya, "+50", at: at, reply_to: first)
    said(olya, "+50", at: at + 0.05, reply_to: second)
    point(petro, 50, giver: olya)
    point(ivan, 50, giver: olya)

    expect(gifts.map { |gift| [ gift.receiver_id, gift.message_id ] })
      .to contain_exactly([ petro.id, first.telegram_message_id ], [ ivan.id, second.telegram_message_id ])
  end

  it "leaves out points that weren't given by a reply" do
    said(petro, "+10", at: at, reply_to: said(olya, "гра"))
    point(petro, 10, reason: "RPS: камінь > ножиці")
    point(olya, 25, activity: create(:activity, chat: chat, user: olya))
    point(ivan, -150, reason: "образь когось")

    expect(gifts).to be_empty
  end

  it "ignores a number sent long before, or in another chat" do
    said(olya, "+50", at: at - 1.minute)
    create(:message, chat: create(:chat), user: olya, content: "+50", created_at: at)
    point(petro, 50)

    expect(gifts).to be_empty
  end
end
