require "rails_helper"

RSpec.describe SendYearRecapPartJob do
  let(:chat) { create(:chat, telegram_id: "-1001234567890") }
  let(:delivery) do
    YearRecapDelivery.create!(chat: chat, year: 2026, parts: [ { "text" => "<b>перше</b>" }, { "text" => "друге" } ])
  end

  it "sends the next message as HTML without a preview, then queues the one after it" do
    described_class.perform_now(delivery, 0)

    sent = fake_telegram.sent_messages.sole
    expect(sent).to include(chat_id: "-1001234567890", text: "<b>перше</b>", parse_mode: "HTML")
    expect(sent[:link_preview_options].is_disabled).to be(true)
    expect(delivery.reload.sent_count).to eq(1)
    expect(chat.messages.assistant.sole.content).to eq("<b>перше</b>")
    expect(described_class).to have_been_enqueued.with(delivery, 1).at(a_value_within(1.second).of(SendYearRecapPartJob::GAP.from_now))
  end

  it "queues nothing after the last message" do
    delivery.update!(sent_count: 1)

    described_class.perform_now(delivery, 1)

    expect(fake_telegram.sent_messages.sole[:text]).to eq("друге")
    expect(delivery.reload).to be_finished
    expect(described_class).not_to have_been_enqueued
  end

  it "sends nothing when run again for a message already sent" do
    described_class.perform_now(delivery, 0)
    described_class.perform_now(delivery, 0)

    expect(fake_telegram.sent_messages.size).to eq(1)
    expect(delivery.reload.sent_count).to eq(1)
  end

  it "keeps the count when sending fails, so a retry sends the message" do
    allow(fake_telegram).to receive(:send_message).and_raise(Faraday::TimeoutError)

    expect { described_class.perform_now(delivery, 0) }.not_to change { delivery.reload.sent_count }
    expect(chat.messages.count).to eq(0)
  end
end
