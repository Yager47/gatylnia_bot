require "rails_helper"

RSpec.describe YearRecap do
  describe ".capture!" do
    let(:chat) { create(:chat, camerton_enabled: true) }
    let(:now) { Time.zone.local(2026, 12, 31, 11) }

    it "builds and stores the chat's recap of the year" do
      recap = described_class.capture!(chat, 2026, now: now)

      expect(recap).to be_persisted
      expect(recap.data).to include("year" => 2026, "built_at" => now.iso8601)
    end

    it "keeps the stored recap rather than building it again" do
      first = described_class.capture!(chat, 2026, now: now)

      expect(Camerton::YearRecapBuilder).not_to receive(:new)
      expect(described_class.capture!(chat, 2026, now: now + 1.day)).to eq(first)
    end

    it "keeps one recap per chat and year" do
      described_class.capture!(chat, 2026, now: now)

      expect { described_class.create!(chat: chat, year: 2026, data: { "year" => 2026 }) }
        .to raise_error(ActiveRecord::RecordNotUnique)
    end
  end
end
