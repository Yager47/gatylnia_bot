require "rails_helper"

RSpec.describe StartYearRecapJob do
  let(:chat) { create(:chat, camerton_enabled: true) }
  let(:test_chat) { create(:chat) }

  before do
    user = create(:user, chats: [ chat ])
    release = create(:release, :resolved)
    share = create(:release_share, chat: chat, release: release, user: user, shared_at: 1.day.ago, announced_at: 1.day.ago)
    review = create(:review, chat: chat, release: release, user: user, score: 8)
    create(:review_message, review: review, release_share: share, sent_at: 1.day.ago)
  end

  it "renders the recap, stores its numbers and starts sending it" do
    described_class.perform_now(chat, chat, Time.current.year)

    delivery = YearRecapDelivery.sole
    expect(delivery).to have_attributes(chat: chat, year: Time.current.year, sent_count: 0)
    expect(delivery.parts.first["text"]).to start_with("🎧 Камертон-#{Time.current.year}")
    expect(YearRecap.sole).to have_attributes(chat: chat, year: Time.current.year)
    expect(YearRecap.sole.data.dig("totals", "scores")).to eq(1)
    expect(SendYearRecapPartJob).to have_been_enqueued.with(delivery, 0)
  end

  it "sends a rehearsal to the target chat and stores nothing" do
    described_class.perform_now(test_chat, chat, Time.current.year)

    expect(YearRecapDelivery.sole.chat).to eq(test_chat)
    expect(YearRecap.count).to eq(0)
  end

  it "does nothing while a run is still sending in the chat" do
    described_class.perform_now(chat, chat, Time.current.year)
    described_class.perform_now(chat, chat, Time.current.year)

    expect(YearRecapDelivery.count).to eq(1)
    expect(SendYearRecapPartJob).to have_been_enqueued.once
  end
end
