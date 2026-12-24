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

  it "waits half as long before a quick one" do
    delivery.update!(parts: [ { "text" => "перше" }, { "text" => "друге", "quick" => true } ])

    described_class.perform_now(delivery, 0)

    expect(described_class).to have_been_enqueued.with(delivery, 1).at(a_value_within(1.second).of(12.5.seconds.from_now))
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

  describe "an image card" do
    let(:card) do
      { "name" => "@olya", "telegram_id" => "555", "year" => 2026, "title" => nil, "scores" => 3, "average" => 7.0, "streak_days" => nil,
        "achievements" => nil, "score_counts" => [ 0, 0, 0, 0, 0, 0, 3, 0, 0, 0 ], "artist" => nil, "styles" => [] }
    end
    let(:delivery) { YearRecapDelivery.create!(chat: chat, year: 2026, parts: [ { "card" => card }, { "text" => "далі" } ]) }

    before { allow(Camerton::MemberAvatar).to receive(:download).and_return(nil) }

    it "draws it with the member's avatar" do
      allow(Camerton::MemberAvatar).to receive(:download) { |_id, dir:| File.join(dir, "telegram.jpg") }
      allow(Camerton::YearRecapCard).to receive(:new).and_call_original
      allow_any_instance_of(Camerton::YearRecapCard).to receive(:write) { |_card, path| File.binwrite(path, "PNG") }

      described_class.perform_now(delivery, 0)

      expect(Camerton::MemberAvatar).to have_received(:download).with("555", dir: kind_of(String))
      expect(Camerton::YearRecapCard).to have_received(:new).with(card, avatar: end_with("/telegram.jpg"))
    end

    it "draws it and sends it as a photo, keeping a line about it in the history" do
      drawn = nil
      allow_any_instance_of(Camerton::YearRecapCard).to receive(:write) { |_card, path| drawn = path; File.binwrite(path, "PNG") }

      described_class.perform_now(delivery, 0)

      photo = fake_telegram.sent_photos.sole
      expect(photo[:chat_id]).to eq("-1001234567890")
      expect(photo[:photo].original_filename).to eq("card.png")
      expect(photo[:photo].content_type).to eq("image/png")
      expect(File.exist?(drawn)).to be(false)
      expect(chat.messages.assistant.sole).to have_attributes(content: "🖼 Картка року: @olya", telegram_message_id: 1001)
      expect(delivery.reload.sent_count).to eq(1)
    end

    it "draws a гатильня card with its own class" do
      delivery.update!(parts: [ { "card" => { "recap" => "gatylnia", "name" => "Оля · @olya", "telegram_id" => "555" } } ])
      allow_any_instance_of(Gatylnia::YearRecapCard).to receive(:write) { |_card, path| File.binwrite(path, "PNG") }

      described_class.perform_now(delivery, 0)

      expect(fake_telegram.sent_photos.size).to eq(1)
      expect(chat.messages.assistant.sole.content).to eq("🖼 Картка року: Оля · @olya")
    end

    it "skips a card ImageMagick can't draw and goes on" do
      allow_any_instance_of(Camerton::YearRecapCard).to receive(:write).and_raise(MiniMagick::Error, "no font")

      described_class.perform_now(delivery, 0)

      expect(fake_telegram.sent_photos).to be_empty
      expect(delivery.reload.sent_count).to eq(1)
      expect(described_class).to have_been_enqueued.with(delivery, 1)
    end
  end

  describe "a forwarded message" do
    let(:forward) { { "chat_id" => "-1009999999999", "message_id" => 55, "text" => "жарт <3", "gone" => "🕳 зникло" } }
    let(:delivery) do
      YearRecapDelivery.create!(chat: chat, year: 2026, parts: [ { "text" => "підпис" }, { "forward" => forward }, { "text" => "далі" } ])
    end

    def telegram_error(code)
      response = instance_double(Faraday::Response, status: code, body: { ok: false, error_code: code, description: "no" }.to_json)
      Telegram::Bot::Exceptions::ResponseError.new(response: response)
    end

    it "comes right after its caption" do
      described_class.perform_now(delivery, 0)

      expect(described_class).to have_been_enqueued.with(delivery, 1)
        .at(a_value_within(1.second).of(SendYearRecapPartJob::FORWARD_GAP.from_now))
    end

    it "is forwarded from its chat, keeping its text in the history" do
      delivery.update!(sent_count: 1)

      described_class.perform_now(delivery, 1)

      expect(fake_telegram.calls).to eq([ [ :forward_message, { chat_id: "-1001234567890", from_chat_id: "-1009999999999", message_id: 55 } ] ])
      expect(chat.messages.assistant.sole).to have_attributes(content: "↪️ жарт <3", telegram_message_id: 1001)
      expect(delivery.reload.sent_count).to eq(2)
    end

    it "is quoted as plain text when Telegram can't forward it" do
      delivery.update!(sent_count: 1)
      allow(fake_telegram).to receive(:forward_message).and_raise(telegram_error(400))

      described_class.perform_now(delivery, 1)

      expect(fake_telegram.sent_messages.sole).to include(text: "«жарт <3»")
      expect(fake_telegram.sent_messages.sole).not_to have_key(:parse_mode)
      expect(chat.messages.assistant.sole.content).to eq("«жарт <3»")
      expect(delivery.reload.sent_count).to eq(2)
    end

    it "says so when there's no text to quote" do
      forward["text"] = nil
      delivery.update!(sent_count: 1)
      allow(fake_telegram).to receive(:forward_message).and_raise(telegram_error(400))

      described_class.perform_now(delivery, 1)

      expect(fake_telegram.sent_messages.sole[:text]).to eq("🕳 зникло")
    end

    it "isn't replaced when Telegram is just refusing for now" do
      delivery.update!(sent_count: 1)
      allow(fake_telegram).to receive(:forward_message).and_raise(telegram_error(429))

      expect { described_class.perform_now(delivery, 1) }.to raise_error(Telegram::Bot::Exceptions::ResponseError)
      expect(delivery.reload.sent_count).to eq(1)
      expect(fake_telegram.sent_messages).to be_empty
    end
  end
end
