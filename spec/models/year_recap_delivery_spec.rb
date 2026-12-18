require "rails_helper"

RSpec.describe YearRecapDelivery do
  let(:chat) { create(:chat) }
  let(:parts) { [ { "text" => "a" }, { "text" => "b" } ] }

  describe ".sending_in?" do
    it "is true while a run in the chat has messages left" do
      create_delivery(sent_count: 1)

      expect(described_class.sending_in?(chat)).to be(true)
    end

    it "is false once every message is sent" do
      create_delivery(sent_count: 2)

      expect(described_class.sending_in?(chat)).to be(false)
    end

    it "is false for a run stuck for a while" do
      create_delivery(sent_count: 0, updated_at: 16.minutes.ago)

      expect(described_class.sending_in?(chat)).to be(false)
    end

    it "is false for a run in another chat" do
      create_delivery(sent_count: 0, chat: create(:chat))

      expect(described_class.sending_in?(chat)).to be(false)
    end
  end

  def create_delivery(chat: self.chat, **attributes)
    described_class.create!(chat: chat, year: 2026, parts: parts, **attributes)
  end
end
