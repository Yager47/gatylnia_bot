require "rails_helper"

RSpec.describe YearRecap do
  describe ".record!" do
    let(:chat) { create(:chat, camerton_enabled: true) }

    it "stores the chat's recap of the year" do
      described_class.record!(chat, 2026, { "year" => 2026, "totals" => { "scores" => 1 } })

      expect(described_class.sole).to have_attributes(chat: chat, year: 2026, data: { "year" => 2026, "totals" => { "scores" => 1 } })
    end

    it "replaces the year's earlier recap" do
      described_class.record!(chat, 2026, { "year" => 2026, "totals" => { "scores" => 1 } })
      described_class.record!(chat, 2026, { "year" => 2026, "totals" => { "scores" => 5 } })

      expect(described_class.sole.data.dig("totals", "scores")).to eq(5)
    end

    it "keeps other years and chats apart" do
      described_class.record!(chat, 2026, { "year" => 2026 })
      described_class.record!(chat, 2025, { "year" => 2025 })
      described_class.record!(create(:chat), 2026, { "year" => 2026 })

      expect(described_class.count).to eq(3)
    end
  end
end
